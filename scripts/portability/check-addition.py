#!/usr/bin/env python3
"""Static checks after adding files to a copy of an install tree (stage 6C).
Run on the target host.

A1  Inventory: entries of ROOT == entries of BASE's manifest + added files;
    ELF (ET_EXEC/ET_DYN) of ROOT == ELF of BASE + added ELF.
A2  S1 and S2 of check-elf.py (imported, unchanged) on every ELF of ROOT:
    no "not found", no host libQt6*, RUNPATH rules; and nothing loaded from
    BASE or from any --other tree.
A3  Every --host-soname resolves from the host system library directory for
    every ELF that loads it.
A4  Each added ELF against its build artifact: exactly one DT_RUNPATH equal
    to the expected value, no DT_RPATH, same size, identical headers,
    sections, segments, other dynamic entries, dynamic symbols and versions,
    and every changed byte inside .dynstr. Its undefined versioned symbols
    are defined by the library its load set provides for that version.
A5  Full-relocation load (LD_TRACE_LOADED_OBJECTS + LD_BIND_NOW, as ldd -r)
    of every ELF reports no undefined symbol or missing version that the
    same load of BASE does not report.
A6  Load set of each added ELF: bundled and host libraries (Wayland, EGL...).
A7  Mixing: host libraries in the load sets whose NEEDED resolve to bundled
    libraries; the host library's imports must be defined by the bundled
    copy. Pairs new against BASE are flagged.
A8  Highest GLIBC / GLIBCXX / CXXABI required: not higher than in BASE.
A9  Absolute paths: no RUNPATH/RPATH entry outside $ORIGIN (A2/S2) and the
    build-tree strings of the added ELF are reported.
A10 ROOT differs from BASE's manifest only by the added entries; isolated
    from BASE and every --other tree (no shared inodes, no escaping links).
A11 BASE and every --other tree still match their manifests.

Compatibility of symbols with this host is not a guarantee for other hosts.

Usage:
  check-addition.py --root DIR --base DIR --base-manifest TSV
                    --addition ADDITION.json --expect-runpath REL=VALUE
                    [--other DIR=TSV ...] [--host-soname S ...] --report OUT.json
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
LC = {'LC_ALL': 'C', 'PATH': '/usr/bin:/bin'}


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
    return {l.strip().replace(root, '<ROOT>') for l in (r.stdout + r.stderr).splitlines()
            if 'undefined symbol' in l or 'not found' in l}


_syms = {}
def symbols(path):
    """(defined, undefined) sets of (name, version) from objdump -T; weak undefined excluded."""
    if path not in _syms:
        out = subprocess.run(['objdump', '-T', path], capture_output=True, text=True, env=LC).stdout
        d, u = set(), set()
        for line in out.splitlines():
            parts = line.split()
            if len(parts) < 6 or not re.match(r'^[0-9a-f]{16}$', parts[0]):
                continue
            name, ver = parts[-1], parts[-2].strip('()')
            if '*UND*' in line:
                if ' w ' not in line:
                    u.add((name, ver))
            else:
                d.add((name, ver))
        _syms[path] = (d, u)
    return _syms[path]


def covered(need, defined):
    names = {n for n, _ in defined}
    return [(n, v) for n, v in sorted(need)
            if not ((n, v) in defined or (v in ('Base', '') and n in names))]


def verkey(v):
    return tuple(int(x) for x in v.split('.'))


def maxima(elfs, root):
    top = {}
    for p in elfs:
        for name, ver in symbols(p)[1]:
            m = re.match(r'^(GLIBC|GLIBCXX|CXXABI)_([0-9.]+)$', ver)
            if m and (m.group(1) not in top or verkey(m.group(2)) > verkey(top[m.group(1)][0])):
                top[m.group(1)] = (m.group(2), os.path.relpath(p, root), name)
    return top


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


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    for k in ('root', 'base', 'base-manifest', 'addition', 'report'):
        ap.add_argument('--' + k, required=True)
    ap.add_argument('--expect-runpath', action='append', required=True)
    ap.add_argument('--other', action='append', default=[])
    ap.add_argument('--host-soname', action='append', default=[])
    a = ap.parse_args()
    root, base = os.path.realpath(a.root), os.path.realpath(a.base)
    others = [(os.path.realpath(d), m) for d, m in (o.split('=', 1) for o in a.other)]
    with open(a.addition, encoding='utf-8') as f:
        addition = json.load(f)
    added = {x['path']: x for x in addition['added']}
    expect_rp = dict(e.split('=', 1) for e in a.expect_runpath)
    report, fails = {}, collections.defaultdict(list)

    # A1 ---------------------------------------------------------------
    elfs, names, _ = celf.inventory(root)
    base_elfs, _, _ = celf.inventory(base)
    added_elf = [r for r, x in added.items() if x['elf_type'] in (2, 3)]
    base_manifest = tman.load(a.base_manifest)
    current = tman.build(root)
    if len(current) != len(base_manifest) + len(added):
        fails['A1'].append(f'entradas={len(current)}, esperado {len(base_manifest)} + {len(added)}')
    if len(elfs) != len(base_elfs) + len(added_elf):
        fails['A1'].append(f'ELF={len(elfs)}, esperado {len(base_elfs)} + {len(added_elf)}')
    report['A1'] = {'entries': len(current), 'entries_base': len(base_manifest), 'added': len(added),
                    'elf': len(elfs), 'elf_base': len(base_elfs), 'added_elf': len(added_elf)}

    # A2 ---------------------------------------------------------------
    f1, w1, host1 = celf.s1(root, base, elfs, names)
    for d, _ in others:
        f1 += [x for x in celf.s1(root, d, elfs, names)[0] if 'referencia' in x[1]]
    f2 = celf.s2(root, elfs, names)
    fails['A2'] += [f'S1 {r}: {m}' for r, m in f1] + [f'S2 {r}: {m}' for r, m in f2]
    report['A2'] = {'S1_fails': f1, 'S1_warnings': dict(w1), 'S2_fails': f2}

    res = {p: resolve(p) for p in elfs}
    base_res = {p: resolve(p) for p in base_elfs}

    # A3 ---------------------------------------------------------------
    a3 = collections.Counter()
    for p, r in res.items():
        for s in a.host_soname:
            if s in r:
                if any(r[s].startswith(h) for h in HOST_DIRS):
                    a3[f'{s} -> {os.path.realpath(r[s])}'] += 1
                else:
                    fails['A3'].append(f'{os.path.relpath(p, root)}: {s} -> {r[s]}')
    report['A3'] = dict(a3)

    # A4 ---------------------------------------------------------------
    a4 = {}
    for rel in added_elf:
        p, src = os.path.join(root, rel), added[rel]['source']
        needed, runpath, rpath = celf.dynamic(p)
        _, src_runpath, src_rpath = celf.dynamic(src)
        info = {'runpath_before': ':'.join(src_runpath or src_rpath), 'runpath_after': ':'.join(runpath),
                'needed': needed}
        if rpath or len(runpath) != 1 or runpath[0] != expect_rp.get(rel):
            fails['A4'].append(f'{rel}: RUNPATH={runpath} RPATH={rpath}, esperado {expect_rp.get(rel)}')
        if os.path.getsize(p) != os.path.getsize(src):
            fails['A4'].append(f'{rel}: tamaño distinto del artefacto')
        elif celf.structure(p) != celf.structure(src):
            fails['A4'].append(f'{rel}: estructura ELF distinta del artefacto')
        else:
            with open(src, 'rb') as fa, open(p, 'rb') as fb:
                da, db = fa.read(), fb.read()
            rng, bounds = celf.section_range(da, '.dynstr'), celf.diff_bounds(da, db)
            if not rng or (bounds and (bounds[0] < rng[0] or bounds[1] >= rng[0] + rng[1])):
                fails['A4'].append(f'{rel}: bytes modificados fuera de .dynstr')
            info['bytes_changed'] = 0 if not bounds else sum(
                1 for i in range(bounds[0], bounds[1] + 1) if da[i] != db[i])
        # Versioned imports: provided by the load set with the same version
        _, und = symbols(p)
        provided = collections.defaultdict(set)
        for lib in res[p].values():
            if not lib.startswith('not found'):
                for s, v in symbols(os.path.realpath(lib))[0]:
                    provided[(s, v)].add(os.path.realpath(lib))
        versioned = {(s, v) for s, v in und if v not in ('Base', '')}
        unmet = sorted(x for x in versioned if x not in provided)
        by_version = collections.Counter(v for _, v in versioned)
        from_root = collections.Counter(v for s, v in versioned if any(inside(l, root) for l in provided.get((s, v), ())))
        info.update({'undefined_versioned': len(versioned), 'by_version': dict(by_version),
                     'provided_by_root': dict(from_root), 'unmet': unmet})
        if unmet:
            fails['A4'].append(f'{rel}: {len(unmet)} símbolos versionados sin proveedor: {unmet[:5]}')
        a4[rel] = info
    report['A4'] = a4

    # A5 ---------------------------------------------------------------
    base_by_rel = {os.path.relpath(p, base): p for p in base_elfs}
    reloc_new = {}
    for p in elfs:
        rel = os.path.relpath(p, root)
        new = sorted(bind_now_errors(p, root) - (bind_now_errors(base_by_rel[rel], base) if rel in base_by_rel else set()))
        if new:
            reloc_new[rel] = new
    fails['A5'] += [f'{r}: {m[:3]}' for r, m in reloc_new.items()]
    report['A5'] = {'elf_with_new_errors': len(reloc_new), 'new': reloc_new}

    # A6 ---------------------------------------------------------------
    a6 = {}
    for rel in added_elf:
        r = res[os.path.join(root, rel)]
        a6[rel] = {'bundled': sorted(n for n, t in r.items() if inside(t, root)),
                   'host': {n: os.path.realpath(t) for n, t in sorted(r.items()) if not inside(t, root)}}
    report['A6'] = a6

    # A7 ---------------------------------------------------------------
    mix, base_mix = mixing(res, root), mixing(base_res, base)
    cache = subprocess.run(['/sbin/ldconfig', '-p'], capture_output=True, text=True).stdout
    a7 = []
    for (h, n), (hp, bp) in sorted(mix.items()):
        _, hund = symbols(hp)
        bdef, _ = symbols(bp)
        m = re.search(r'^\s*' + re.escape(n) + r' \(libc6,x86-64\) => (\S+)', cache, re.M)
        provider = symbols(os.path.realpath(m.group(1)))[0] if m else bdef
        pn = {s for s, _ in provider}
        need = {(s, v) for s, v in hund if (s, v) in provider or (v in ('Base', '') and s in pn)}
        missing = covered(need, bdef)
        a7.append({'host_library': h, 'binds_to_bundled': n, 'host_path': hp,
                   'bundled_path': os.path.relpath(bp, root), 'symbols': len(need),
                   'missing': missing, 'new_vs_base': (h, n) not in base_mix})
        if missing:
            fails['A7'].append(f'{h} -> {n} empaquetada: faltan {len(missing)} símbolos')
        if (h, n) not in base_mix:
            fails['A7'].append(f'mezcla nueva no prevista: {h} (anfitrión) -> {n} (empaquetada)')
    report['A7'] = a7

    # A8 ---------------------------------------------------------------
    top, base_top = maxima(elfs, root), maxima(base_elfs, base)
    for k, (v, rel, sym) in top.items():
        if k not in base_top or verkey(v) > verkey(base_top[k][0]):
            fails['A8'].append(f'{k} {v} ({rel}, {sym}) supera la base {base_top.get(k, ("-",))[0]}')
    host_req = collections.Counter(n for r in res.values() for n, t in r.items()
                                   if not inside(t, root) and not t.startswith('not found'))
    report['A8'] = {'max_required': top, 'max_required_base': base_top, 'host_requirements': dict(host_req)}

    # A9 ---------------------------------------------------------------
    a9 = {}
    for rel in added_elf:
        out = subprocess.run(['strings', '-a', '-n', '6', os.path.join(root, rel)],
                             capture_output=True, text=True, env=LC).stdout.splitlines()
        a9[rel] = sorted({s for s in out if re.search(r'/work/|vcpkg_installed|/home/|buildtrees', s)})
    report['A9'] = {'build_tree_strings': a9}

    # A10 / A11 --------------------------------------------------------
    with contextlib.redirect_stdout(io.StringIO()) as buf:
        missing = set(base_manifest) - set(current)
        new = set(current) - set(base_manifest)
        changed = {r for r in set(base_manifest) & set(current) if base_manifest[r] != current[r]}
        iso = {base: tman.isolation(root, base)}
        for d, _ in others:
            iso[d] = tman.isolation(root, d)
        integ = {base: tman.compare(base, a.base_manifest)}
        for d, m in others:
            integ[d] = tman.compare(d, m)
    if missing or changed or new != set(added):
        fails['A10'].append(f'faltan={sorted(missing)} nuevas={sorted(new)} cambiadas={sorted(changed)}')
    for k, v in current.items():
        if k in added and (v[0] != 'f' or v[3] != added[k]['sha256'] and k not in added_elf):
            fails['A10'].append(f'{k}: tipo o contenido inesperado')
    if any(iso.values()):
        fails['A10'].append('aislamiento: ' + buf.getvalue().strip().replace('\n', ' | '))
    if any(integ.values()):
        fails['A11'].append({os.path.relpath(d): ('OK' if not v else 'DIFIERE') for d, v in integ.items()})
    report['A10'] = {'missing': sorted(missing), 'new': sorted(new), 'changed': sorted(changed),
                     'isolation': {os.path.relpath(d): v == 0 for d, v in iso.items()}}
    report['A11'] = {os.path.relpath(d): v == 0 for d, v in integ.items()}
    report['fails'] = {k: v for k, v in fails.items() if v}

    with open(a.report, 'x', encoding='utf-8') as f:
        json.dump(report, f, indent=1, ensure_ascii=False, default=list)

    # Summary ----------------------------------------------------------
    r1 = report['A1']
    print(f'A1 entradas={r1["entries"]} (base {r1["entries_base"]} + {r1["added"]}); '
          f'ELF={r1["elf"]} (base {r1["elf_base"]} + {r1["added_elf"]})', 'OK' if not fails['A1'] else 'FALLO')
    print('A2 S1/S2', 'OK' if not fails['A2'] else 'FALLO')
    for w, n in sorted(w1.items()):
        print(f'   aviso S1: {w} [{n} ELF]')
    print('A3', 'OK' if not fails['A3'] else 'FALLO', dict(a3))
    for rel, v in a4.items():
        print(f'A4 {rel}: RUNPATH {v["runpath_before"]!r} -> {v["runpath_after"]!r}; bytes cambiados={v.get("bytes_changed")}; '
              f'imports versionados={v["undefined_versioned"]} {v["by_version"]}; sin proveedor={len(v["unmet"])}')
    print('A4', 'OK' if not fails['A4'] else 'FALLO')
    print(f'A5 reubicación completa: ELF con errores nuevos={len(reloc_new)}')
    for rel, v in a6.items():
        print(f'A6 {rel}: empaquetadas={len(v["bundled"])} anfitrión={", ".join(v["host"])}')
    for e in a7:
        print(f'A7 {e["host_library"]} (anfitrión) -> {e["binds_to_bundled"]} (empaquetada): '
              f'símbolos={e["symbols"]} ausentes={len(e["missing"])} {"NUEVA" if e["new_vs_base"] else "ya en base"}')
    print('A8 máximos:', {k: v[0] for k, v in top.items()}, '| base:', {k: v[0] for k, v in base_top.items()})
    print('A9 cadenas de rutas de compilación en ELF añadidos:', {k: len(v) for k, v in a9.items()})
    print('A10', 'OK' if not fails['A10'] else 'FALLO', f'faltan={len(missing)} nuevas={sorted(new)} cambiadas={len(changed)}',
          '| aislamiento', report['A10']['isolation'])
    print('A11', 'OK' if not fails['A11'] else 'FALLO', report['A11'])
    print('RESULTADO:', 'OK' if not report['fails'] else 'FALLO ' + json.dumps(report['fails'], ensure_ascii=False, default=list)[:3000])
    print('informe:', a.report)
    sys.exit(1 if report['fails'] else 0)


if __name__ == '__main__':
    main()
