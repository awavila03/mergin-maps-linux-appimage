#!/usr/bin/env python3
"""Static portability checks of an install tree. Run it on the target host.

S1  Every ELF resolves with an empty environment (env -i, no LD_LIBRARY_PATH):
    nothing "not found", no loader error, nothing loaded from the reference
    tree, no host libQt6*, and no bundled library taken from the host when a
    bundled object asks for it. A bundled name requested only by host
    libraries (e.g. libffi for the host libwayland-client) is a warning.
S2  RUNPATH rules: DT_RUNPATH only, every entry $ORIGIN-based, inside the
    root and existing; every ELF with bundled dependencies reaches lib64.
S4  Change scope against the reference: only ELF files listed as changed in
    the fix-runpath manifest differ, each one only in its RUNPATH string
    (same size, same headers, sections, segments, other dynamic entries,
    symbols and versions, changed bytes inside .dynstr); the only extra
    files are the ones passed with --allow-new.

Usage:
  check-elf.py --root DIR --reference REF --applied APPLIED.json \
               [--allow-new bin/qt.conf] --report OUT.json
"""

import argparse
import collections
import hashlib
import json
import os
import re
import stat
import struct
import subprocess
import sys

LDSO = '/lib64/ld-linux-x86-64.so.2'
LC = {'LC_ALL': 'C', 'PATH': '/usr/bin:/bin'}


def run(cmd, env=LC):
    return subprocess.run(cmd, capture_output=True, text=True, env=env)


def elf_type(path):
    with open(path, 'rb') as f:
        head = f.read(18)
    if len(head) < 18 or head[:4] != b'\x7fELF':
        return None
    return struct.unpack_from('<H', head, 16)[0]


def inside(path, root):
    return path == root or path.startswith(root + os.sep)


_dyn = {}
def dynamic(path):
    if path not in _dyn:
        out = run(['readelf', '-dW', path]).stdout
        _dyn[path] = (re.findall(r'\(NEEDED\)\s.*\[(.*?)\]', out),
                      re.findall(r'\(RUNPATH\)\s.*\[(.*?)\]', out),
                      re.findall(r'\(RPATH\)\s.*\[(.*?)\]', out))
    return _dyn[path]


def structure(path):
    dyn = [l for l in run(['readelf', '-dW', path]).stdout.splitlines() if '(RUNPATH)' not in l]
    return [run(['readelf', o, '-W', path]).stdout for o in ('-h', '-l', '-S', '--dyn-syms', '-V')] + dyn


def section_range(data, wanted):
    shoff, = struct.unpack_from('<Q', data, 0x28)
    shentsize, shnum, shstrndx = struct.unpack_from('<HHH', data, 0x3A)
    sh = lambda i: struct.unpack_from('<IIQQQQIIQQ', data, shoff + i * shentsize)
    names = sh(shstrndx)[4]
    for i in range(shnum):
        name, _, _, _, off, size, *_ = sh(i)
        if data[names + name:data.index(b'\0', names + name)].decode() == wanted:
            return off, size
    return None


def diff_bounds(a, b, block=1 << 16):
    if a == b:
        return None
    n = len(a)
    first = next(i for i in range(0, n, block) if a[i:i + block] != b[i:i + block])
    first = next(i for i in range(first, min(first + block, n)) if a[i] != b[i])
    last = next(i for i in range(((n - 1) // block) * block, -1, -block) if a[i:i + block] != b[i:i + block])
    last = next(i for i in range(min(last + block, n) - 1, last - 1, -1) if a[i] != b[i])
    return first, last


def sha256(path):
    with open(path, 'rb') as f:
        return hashlib.sha256(f.read()).hexdigest()


def inventory(root):
    elfs, names, files = [], set(), {}
    for dirpath, dirnames, filenames in os.walk(root, followlinks=False):
        for n in filenames:
            p = os.path.join(dirpath, n)
            names.add(n)
            st = os.lstat(p)
            files[os.path.relpath(p, root)] = st
            if stat.S_ISREG(st.st_mode) and elf_type(p) in (2, 3):
                elfs.append(p)
    return sorted(elfs), names, files


def s1(root, ref, elfs, bundled_names):
    fails, warns, host_libs = [], collections.Counter(), collections.Counter()
    for path in elfs:
        rel = os.path.relpath(path, root)
        r = run([LDSO, '--list', path], env={})
        if r.returncode != 0 or r.stderr.strip():
            fails.append((rel, 'error del cargador: ' + (r.stderr.strip() or f'código {r.returncode}')))
        resolved = {}
        for line in r.stdout.splitlines():
            if '=>' not in line:
                continue
            name, target = [x.strip() for x in line.split('=>', 1)]
            if name.startswith('/'):
                continue                       # "<file> => <interpreter>" line, not a dependency
            resolved[name] = target.split(' (')[0]
        in_root = [t for t in resolved.values() if inside(t, root)]
        asked_by_bundle = set(dynamic(path)[0])
        for t in in_root:
            asked_by_bundle.update(dynamic(t)[0])
        for name, target in resolved.items():
            if target.startswith('not found'):
                fails.append((rel, f'{name} no encontrada'))
            elif inside(target, ref):
                fails.append((rel, f'{name} cargada desde la referencia'))
            elif inside(target, root):
                continue
            elif name.startswith('libQt6'):
                fails.append((rel, f'{name} de Qt cargada desde el anfitrión: {target}'))
            elif name in bundled_names:
                if name in asked_by_bundle:
                    fails.append((rel, f'{name} empaquetada pero cargada desde el anfitrión: {target}'))
                else:
                    warns[f'{name} (solo la piden bibliotecas del sistema) -> {target}'] += 1
            else:
                host_libs[name] += 1
    return fails, warns, host_libs


def s2(root, elfs, bundled_names):
    fails = []
    lib64 = os.path.join(root, 'lib64')
    for path in elfs:
        rel = os.path.relpath(path, root)
        needed, runpath, rpath = dynamic(path)
        base = os.path.dirname(path)
        if rpath:
            fails.append((rel, 'usa DT_RPATH'))
        targets = []
        for e in ':'.join(runpath).split(':') if runpath else []:
            if not e.startswith('$ORIGIN'):
                fails.append((rel, f'entrada no relativa: {e}'))
                continue
            t = os.path.normpath(base + e[len('$ORIGIN'):])
            if not inside(t, root) or not os.path.isdir(t):
                fails.append((rel, f'entrada fuera de la raíz o inexistente: {e}'))
            targets.append(t)
        if any(n in bundled_names for n in needed) and lib64 not in targets:
            fails.append((rel, 'tiene dependencias empaquetadas y su RUNPATH no llega a lib64'))
    return fails


def s4(root, ref, root_files, applied, allow_new):
    fails, info = [], collections.Counter()
    _, _, ref_files = inventory(ref)
    expected = {f['file'] for f in applied['files'] if f['status'] == 'changed'}
    for rel in sorted(set(ref_files) - set(root_files)):
        fails.append((rel, 'falta en la copia'))
    for rel in sorted(set(root_files) - set(ref_files)):
        if rel in allow_new:
            info['archivos nuevos permitidos'] += 1
        else:
            fails.append((rel, 'archivo nuevo no previsto'))
    differing = set()
    for rel in sorted(set(ref_files) & set(root_files)):
        a, b = ref_files[rel], root_files[rel]
        pa, pb = os.path.join(ref, rel), os.path.join(root, rel)
        if stat.S_IFMT(a.st_mode) != stat.S_IFMT(b.st_mode) or stat.S_IMODE(a.st_mode) != stat.S_IMODE(b.st_mode):
            fails.append((rel, 'tipo o permisos distintos'))
            continue
        if stat.S_ISLNK(a.st_mode):
            if os.readlink(pa) != os.readlink(pb):
                fails.append((rel, 'destino de enlace distinto'))
            continue
        if a.st_size == b.st_size and sha256(pa) == sha256(pb):
            continue
        differing.add(rel)
        if rel not in expected:
            fails.append((rel, 'difiere y no figura en el manifiesto de cambios'))
            continue
        if a.st_size != b.st_size:
            fails.append((rel, 'tamaño distinto'))
            continue
        if structure(pa) != structure(pb):
            fails.append((rel, 'estructura ELF distinta (cabeceras, secciones, dinámica, símbolos o versiones)'))
            continue
        with open(pa, 'rb') as fa, open(pb, 'rb') as fb:
            da, db = fa.read(), fb.read()
        rng, bounds = section_range(da, '.dynstr'), diff_bounds(da, db)
        if not rng or (bounds and (bounds[0] < rng[0] or bounds[1] >= rng[0] + rng[1])):
            fails.append((rel, 'bytes modificados fuera de .dynstr'))
        else:
            info['ELF que solo difieren en RUNPATH'] += 1
    for rel in sorted(expected - differing):
        fails.append((rel, 'figura como modificado pero es idéntico a la referencia'))
    info['archivos distintos'] = len(differing)
    return fails, info


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument('--root', required=True)
    ap.add_argument('--reference', required=True)
    ap.add_argument('--applied', required=True, help='manifest written by fix-runpath.py (applied run)')
    ap.add_argument('--allow-new', action='append', default=[])
    ap.add_argument('--report', required=True)
    a = ap.parse_args()
    root, ref = os.path.realpath(a.root), os.path.realpath(a.reference)
    with open(a.applied, encoding='utf-8') as f:
        applied = json.load(f)

    elfs, names, files = inventory(root)
    f1, w1, host = s1(root, ref, elfs, names)
    f2 = s2(root, elfs, names)
    f4, i4 = s4(root, ref, files, applied, set(a.allow_new))

    report = {'elf_count': len(elfs),
              'S1': {'fails': f1, 'warnings': dict(w1), 'host_libraries': dict(host)},
              'S2': {'fails': f2}, 'S4': {'fails': f4, 'info': dict(i4)}}
    with open(a.report, 'x', encoding='utf-8') as f:
        json.dump(report, f, indent=1, ensure_ascii=False)

    print(f'ELF analizados: {len(elfs)}')
    for tag, fl in (('S1', f1), ('S2', f2), ('S4', f4)):
        print(f'{tag}: {"OK" if not fl else f"FALLO ({len(fl)})"}')
        for rel, msg in fl[:40]:
            print('   ', rel, '-', msg)
    for w, n in sorted(w1.items()):
        print(f'S1 aviso: {w}  [{n} ELF]')
    print('S1 bibliotecas del anfitrión:', ', '.join(sorted(host)))
    for k, v in sorted(i4.items()):
        print(f'S4 {k}: {v}')
    print('informe:', a.report)
    sys.exit(1 if (f1 or f2 or f4) else 0)


if __name__ == '__main__':
    main()
