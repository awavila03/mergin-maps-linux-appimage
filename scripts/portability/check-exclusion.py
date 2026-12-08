#!/usr/bin/env python3
"""Static checks after excluding bundled libraries (stage 6B). Run on the target host.

X1  Inventory: ELF count of ROOT == ELF count of BASE minus the excluded
    ELF files; then S1 and S2 of check-elf.py (imported, unchanged).
X2  Every excluded SONAME resolves from the host system library directory
    for every ELF that loads it.
X3  ABI: every symbol (name and version) that a bundled consumer bound to
    the excluded bundled library is also defined by the host library; and a
    full-relocation load (LD_TRACE_LOADED_OBJECTS + LD_BIND_NOW, as ldd -r)
    of every ELF reports no undefined symbol or missing version that the
    same load of BASE does not report.
X4  Mixing: host libraries in the load sets whose NEEDED resolve to bundled
    libraries; for each pair, the host library's imports from that soname
    must be defined by the bundled copy. Pairs new against BASE are flagged.
X5  Highest GLIBC / GLIBCXX / CXXABI versions required by the bundled ELF
    files, and the host libraries the set needs (host requirements).
X6  ROOT differs from BASE's manifest only by the excluded entries, and is
    isolated from BASE and REFERENCE (no shared inodes, no escaping links).
X7  BASE and REFERENCE still match their manifests.

Compatibility of symbols with this host is not a guarantee for other hosts.

Usage:
  check-exclusion.py --root DIR --base DIR --base-manifest TSV
                     --reference DIR --reference-manifest TSV
                     --exclusion EXCLUSION.json --report OUT.json
"""

import argparse
import collections
import contextlib
import importlib.util
import io
import json
import os
import re
import subprocess
import sys

HERE = os.path.dirname(os.path.realpath(__file__))
LDSO = '/lib64/ld-linux-x86-64.so.2'
HOST_DIRS = ('/usr/lib/x86_64-linux-gnu/', '/lib/x86_64-linux-gnu/')


def load(name, filename):
    spec = importlib.util.spec_from_file_location(name, os.path.join(HERE, filename))
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


celf = load('check_elf', 'check-elf.py')
tman = load('tree_manifest', 'tree-manifest.py')


def inside(path, root):
    return path == root or path.startswith(root + os.sep)


def resolve(path):
    """soname -> resolved path, as the loader resolves it with an empty environment."""
    out = subprocess.run([LDSO, '--list', path], capture_output=True, text=True, env={}).stdout
    res = {}
    for line in out.splitlines():
        if '=>' in line:
            name, target = [x.strip() for x in line.split('=>', 1)]
            if not name.startswith('/'):
                res[name] = target.split(' (')[0]
    return res


def bind_now_errors(path, root):
    r = subprocess.run([LDSO, path], capture_output=True, text=True,
                       env={'LD_TRACE_LOADED_OBJECTS': '1', 'LD_BIND_NOW': '1', 'LD_WARN': '1'})
    lines = set()
    for line in (r.stdout + r.stderr).splitlines():
        if 'undefined symbol' in line or 'not found' in line:
            lines.add(line.strip().replace(root, '<ROOT>'))
    return lines


_syms = {}
def symbols(path):
    """(defined set of (name, version)), (undefined set of (name, version)) from objdump -T."""
    if path not in _syms:
        out = subprocess.run(['objdump', '-T', path], capture_output=True, text=True,
                             env={'LC_ALL': 'C', 'PATH': '/usr/bin:/bin'}).stdout
        d, u = set(), set()
        for line in out.splitlines():
            parts = line.split()
            if len(parts) < 6 or not re.match(r'^[0-9a-f]{16}$', parts[0]):
                continue
            name, ver = parts[-1], parts[-2].strip('()')
            (u if '*UND*' in line else d).add((name, ver))
        _syms[path] = (d, u)
    return _syms[path]


def covered(need, defined):
    """A versioned need is met by the same name+version; Base/unversioned by the name."""
    names = {n for n, _ in defined}
    return [(n, v) for n, v in sorted(need)
            if not ((n, v) in defined or (v in ('Base', '') and n in names))]


def verkey(v):
    return tuple(int(x) for x in v.split('.'))


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    for k in ('root', 'base', 'base-manifest', 'reference', 'reference-manifest', 'exclusion', 'report'):
        ap.add_argument('--' + k, required=True)
    a = ap.parse_args()
    root, base, ref = (os.path.realpath(x) for x in (a.root, a.base, a.reference))
    with open(a.exclusion, encoding='utf-8') as f:
        excl = json.load(f)
    excluded_sonames = set(excl['sonames'])
    excluded_files = [e['path'] for e in excl['excluded'] if e['kind'] == 'file']
    report, fails = {}, collections.defaultdict(list)

    # X1 ---------------------------------------------------------------
    elfs, names, _ = celf.inventory(root)
    base_elfs, base_names, _ = celf.inventory(base)
    expected = len(base_elfs) - len(excluded_files)
    if len(elfs) != expected:
        fails['X1'].append(f'ELF={len(elfs)}, esperado {len(base_elfs)} - {len(excluded_files)} = {expected}')
    f1, w1, host1 = celf.s1(root, base, elfs, names)
    f2 = celf.s2(root, elfs, names)
    f1 += [x for x in celf.s1(root, ref, elfs, names)[0] if 'referencia' in x[1]]
    fails['X1'] += [f'S1 {r}: {m}' for r, m in f1] + [f'S2 {r}: {m}' for r, m in f2]
    report['X1'] = {'elf': len(elfs), 'elf_base': len(base_elfs), 'excluded_elf': len(excluded_files),
                    'S1_warnings': dict(w1), 'S1_fails': f1, 'S2_fails': f2}

    # Resolutions of ROOT and BASE (used by X2-X5)
    res = {p: resolve(p) for p in elfs}
    base_res = {p: resolve(p) for p in base_elfs}

    # X2 ---------------------------------------------------------------
    x2 = collections.Counter()
    for p, r in res.items():
        for s in excluded_sonames:
            if s in r:
                t = r[s]
                if any(t.startswith(h) for h in HOST_DIRS):
                    x2[f'{s} -> {os.path.realpath(t)}'] += 1
                else:
                    fails['X2'].append(f'{os.path.relpath(p, root)}: {s} -> {t}')
    report['X2'] = dict(x2)

    # X3 ---------------------------------------------------------------
    x3 = {}
    for s in sorted(excluded_sonames):
        bundled = os.path.join(base, next(e['path'] for e in excl['excluded'] if e['soname'] == s and e['kind'] == 'file'))
        host = next((os.path.realpath(r[s]) for r in res.values() if s in r), None)
        bdef, _ = symbols(bundled)
        hdef, _ = symbols(host) if host else (set(), set())
        consumers = [p for p in base_elfs if s in celf.dynamic(p)[0] and os.path.realpath(p) != os.path.realpath(bundled)]
        bound = set()
        for c in consumers:
            bound |= symbols(c)[1] & bdef
        missing = covered(bound, hdef)
        x3[s] = {'host': host, 'consumers': [os.path.relpath(c, base) for c in consumers],
                 'symbols_bound': len(bound),
                 'versions': dict(collections.Counter(v for _, v in bound)),
                 'missing_in_host': missing}
        if not host:
            fails['X3'].append(f'{s}: no se resuelve en el anfitrión')
        if missing:
            fails['X3'].append(f'{s}: {len(missing)} símbolos ausentes en {host}')
    reloc_new = {}
    base_by_rel = {os.path.relpath(p, base): p for p in base_elfs}
    for p in elfs:
        rel = os.path.relpath(p, root)
        mine = bind_now_errors(p, root)
        theirs = bind_now_errors(base_by_rel[rel], base) if rel in base_by_rel else set()
        new = sorted(mine - theirs)
        if new:
            reloc_new[rel] = new
    x3['relocation'] = {'elf_with_new_errors': len(reloc_new), 'new': reloc_new}
    fails['X3'] += [f'reubicación {r}: {m[:3]}' for r, m in reloc_new.items()]
    report['X3'] = x3

    # X4 ---------------------------------------------------------------
    def mixing(resolutions, tree):
        pairs = {}
        for p, r in resolutions.items():
            for name, t in r.items():
                if inside(t, tree) or t.startswith('not found'):
                    continue
                for n in celf.dynamic(os.path.realpath(t))[0]:
                    if n in r and inside(r[n], tree):
                        pairs[(name, n)] = (os.path.realpath(t), os.path.realpath(r[n]))
        return pairs
    mix, base_mix = mixing(res, root), mixing(base_res, base)
    cache = subprocess.run(['/sbin/ldconfig', '-p'], capture_output=True, text=True).stdout
    x4 = []
    for (h, n), (hp, bp) in sorted(mix.items()):
        _, hund = symbols(hp)
        bdef, _ = symbols(bp)
        # What the host library imports from n: the imports that the host's own
        # copy of n defines (or, without a host copy, those the bundled copy defines).
        m = re.search(r'^\s*' + re.escape(n) + r' \(libc6,x86-64\) => (\S+)', cache, re.M)
        provider, _ = symbols(os.path.realpath(m.group(1))) if m else (bdef, None)
        provider_names = {s for s, _ in provider}
        need = {(s, v) for s, v in hund if (s, v) in provider or (v in ('Base', '') and s in provider_names)}
        missing = covered(need, bdef)
        entry = {'host_library': h, 'binds_to_bundled': n, 'host_path': hp,
                 'bundled_path': os.path.relpath(bp, root), 'symbols': len(need),
                 'missing': missing, 'new_vs_base': (h, n) not in base_mix}
        x4.append(entry)
        if missing:
            fails['X4'].append(f'{h} -> {n} empaquetada: faltan {len(missing)} símbolos')
    report['X4'] = x4

    # X5 ---------------------------------------------------------------
    top = {}
    for p in elfs:
        for name, ver in symbols(p)[1]:
            m = re.match(r'^(GLIBC|GLIBCXX|CXXABI)_([0-9.]+)$', ver)
            if m and (m.group(1) not in top or verkey(m.group(2)) > verkey(top[m.group(1)][0])):
                top[m.group(1)] = (m.group(2), os.path.relpath(p, root), name)
    host_req = collections.Counter()
    for r in res.values():
        for name, t in r.items():
            if not inside(t, root) and not t.startswith('not found'):
                host_req[name] += 1
    report['X5'] = {'max_required': top, 'host_requirements': dict(host_req)}

    # X6 / X7 ----------------------------------------------------------
    with contextlib.redirect_stdout(io.StringIO()) as buf:
        expected_missing = {e['path'] for e in excl['excluded']}
        manifest = tman.load(a.base_manifest)
        current = tman.build(root)
        missing = set(manifest) - set(current)
        added = set(current) - set(manifest)
        changed = {r for r in set(manifest) & set(current) if manifest[r] != current[r]}
        iso_base = tman.isolation(root, base)
        iso_ref = tman.isolation(root, ref)
        x7_ref = tman.compare(ref, a.reference_manifest)
        x7_base = tman.compare(base, a.base_manifest)
    if missing != expected_missing or added or changed:
        fails['X6'].append(f'faltan={sorted(missing)} nuevas={sorted(added)} cambiadas={sorted(changed)}')
    if iso_base or iso_ref:
        fails['X6'].append('aislamiento: ' + buf.getvalue().strip().replace('\n', ' | '))
    if x7_ref or x7_base:
        fails['X7'].append(f'referencia={"OK" if not x7_ref else "DIFIERE"} base={"OK" if not x7_base else "DIFIERE"}')
    report['X6'] = {'missing': sorted(missing), 'added': sorted(added), 'changed': sorted(changed),
                    'isolation_base': iso_base == 0, 'isolation_reference': iso_ref == 0}
    report['X7'] = {'reference_identical': x7_ref == 0, 'base_identical': x7_base == 0}
    report['fails'] = {k: v for k, v in fails.items() if v}

    with open(a.report, 'x', encoding='utf-8') as f:
        json.dump(report, f, indent=1, ensure_ascii=False, default=list)

    # Summary ----------------------------------------------------------
    print(f'X1 ELF: {len(elfs)} (base {len(base_elfs)} - excluidos {len(excluded_files)} = {expected}); '
          f'S1/S2 {"OK" if not (f1 or f2) else "FALLO"}')
    for w, n in sorted(w1.items()):
        print(f'   aviso S1: {w} [{n} ELF]')
    print('X2', 'OK' if not fails['X2'] else 'FALLO', dict(x2))
    for s in sorted(excluded_sonames):
        v = x3[s]
        print(f'X3 {s}: consumidores={len(v["consumers"])} símbolos enlazados={v["symbols_bound"]} '
              f'versiones={v["versions"]} ausentes en anfitrión={len(v["missing_in_host"])}')
    print(f'X3 reubicación completa: ELF con errores nuevos={len(reloc_new)}')
    for e in x4:
        print(f'X4 {e["host_library"]} (anfitrión) -> {e["binds_to_bundled"]} (empaquetada): '
              f'símbolos={e["symbols"]} ausentes={len(e["missing"])} {"NUEVA" if e["new_vs_base"] else "ya en base"}')
    print('X5 máximos:', {k: v[0] for k, v in top.items()}, '| origen:', {k: v[1] for k, v in top.items()})
    print('X5 requisitos del anfitrión:', ', '.join(sorted(host_req)))
    print('X6', 'OK' if not fails['X6'] else 'FALLO', f'faltan={len(missing)} nuevas={len(added)} cambiadas={len(changed)}')
    print('X7', 'OK' if not fails['X7'] else 'FALLO', report['X7'])
    print('RESULTADO:', 'OK' if not report['fails'] else 'FALLO ' + json.dumps(report['fails'], ensure_ascii=False)[:2000])
    print('informe:', a.report)
    sys.exit(1 if report['fails'] else 0)


if __name__ == '__main__':
    main()
