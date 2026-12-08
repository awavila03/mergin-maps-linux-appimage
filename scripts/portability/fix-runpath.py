#!/usr/bin/env python3
"""Make the RUNPATH of every ELF in an install tree point inside the tree.

For each ELF executable or shared object (ET_EXEC/ET_DYN; relocatable .o
files are ignored) the new RUNPATH is:

  1. the existing $ORIGIN-based entries that stay inside the root and name an
     existing directory holding at least one shared object (kept in their
     original order: they may serve dlopen());
  2. plus the path from the ELF's directory to lib64, computed per file;
  3. plus the directory of every bundled NEEDED library outside lib64.

Everything else (absolute paths, entries leaving the root, missing
directories) is dropped. An ELF with no RUNPATH and no bundled dependency is
left alone. A NEEDED name found in more than one directory of the tree is a
collision: that ELF is not modified and the run fails.

Every change is verified: patchelf --print-rpath, DT_RUNPATH (never
DT_RPATH), identical ELF header, program headers, section headers, other
dynamic entries, dynamic symbols and symbol versions, unchanged file size,
and every changed byte inside .dynstr. On any failure the original bytes are
restored and the run stops.

The run is idempotent: an ELF whose RUNPATH is already right is not touched.

Usage:
  fix-runpath.py --root DIR --reference REF --patchelf PATH --manifest OUT.json [--dry-run]
"""

import argparse
import collections
import datetime
import hashlib
import json
import os
import re
import stat
import struct
import subprocess
import sys

LC = dict(os.environ, LC_ALL='C')


def sha256_bytes(data):
    return hashlib.sha256(data).hexdigest()


def sha256_file(path):
    with open(path, 'rb') as f:
        return sha256_bytes(f.read())


def run(cmd):
    r = subprocess.run(cmd, capture_output=True, text=True, env=LC)
    if r.returncode != 0:
        raise RuntimeError(f'{cmd[0]} falló ({r.returncode}): {r.stderr.strip()}')
    return r.stdout


def elf_type(path):
    """Return e_type for a 64-bit little-endian ELF, None otherwise."""
    with open(path, 'rb') as f:
        head = f.read(18)
    if len(head) < 18 or head[:4] != b'\x7fELF':
        return None
    if head[4] != 2 or head[5] != 1:
        raise RuntimeError(f'ELF no soportado (se espera ELF64 little-endian): {path}')
    return struct.unpack_from('<H', head, 16)[0]


def section_range(data, wanted):
    """(offset, size) of the named section, read from the section headers."""
    shoff, = struct.unpack_from('<Q', data, 0x28)
    shentsize, shnum, shstrndx = struct.unpack_from('<HHH', data, 0x3A)
    def sh(i):
        return struct.unpack_from('<IIQQQQIIQQ', data, shoff + i * shentsize)
    names_off = sh(shstrndx)[4]
    for i in range(shnum):
        name, _, _, _, off, size, *_ = sh(i)
        end = data.index(b'\0', names_off + name)
        if data[names_off + name:end].decode() == wanted:
            return off, size
    return None


def diff_bounds(a, b, block=1 << 16):
    """(first, last) differing offsets of two equal-length buffers, or None."""
    if a == b:
        return None
    n = len(a)
    first = next(i for i in range(0, n, block) if a[i:i + block] != b[i:i + block])
    first = next(i for i in range(first, min(first + block, n)) if a[i] != b[i])
    last = next(i for i in range(((n - 1) // block) * block, -1, -block) if a[i:i + block] != b[i:i + block])
    last = next(i for i in range(min(last + block, n) - 1, last - 1, -1) if a[i] != b[i])
    return first, last


def dynamic(path):
    out = run(['readelf', '-dW', path])
    return (re.findall(r'\(NEEDED\)\s.*\[(.*?)\]', out),
            re.findall(r'\(SONAME\)\s.*\[(.*?)\]', out),
            re.findall(r'\(RUNPATH\)\s.*\[(.*?)\]', out),
            re.findall(r'\(RPATH\)\s.*\[(.*?)\]', out))


def structure(path):
    """Everything that must stay identical when only the RUNPATH string changes."""
    dyn = [l for l in run(['readelf', '-dW', path]).splitlines() if '(RUNPATH)' not in l]
    return {
        'header': run(['readelf', '-hW', path]),
        'segments': run(['readelf', '-lW', path]),
        'sections': run(['readelf', '-SW', path]),
        'dynamic': '\n'.join(dyn),
        'dynsyms': run(['readelf', '--dyn-syms', '-W', path]),
        'versions': run(['readelf', '-VW', path]),
    }


def inside(path, root):
    return path == root or path.startswith(root + os.sep)


def has_shared_object(directory):
    try:
        return any('.so' in n and os.path.isfile(os.path.join(directory, n))
                   for n in os.listdir(directory))
    except OSError:
        return False


def token(target, base):
    rel = os.path.relpath(target, base)
    return '$ORIGIN' if rel == '.' else '$ORIGIN/' + rel


def scan(root, reference):
    """Inventory, soname index, and safety checks. Returns (elfs, index, errors)."""
    errors = []
    ref_inodes = set()
    for dirpath, _, files in os.walk(reference, followlinks=False):
        for n in files:
            st = os.lstat(os.path.join(dirpath, n))
            if stat.S_ISREG(st.st_mode):
                ref_inodes.add((st.st_dev, st.st_ino))

    elfs = []
    index = collections.defaultdict(set)      # library name -> directories providing it
    for dirpath, dirnames, files in os.walk(root, followlinks=False):
        for n in dirnames + files:
            path = os.path.join(dirpath, n)
            st = os.lstat(path)
            if stat.S_ISLNK(st.st_mode):
                target = os.path.realpath(path)
                if not inside(target, root) or not os.path.exists(target):
                    errors.append(f'enlace simbólico fuera de la raíz o roto: {os.path.relpath(path, root)}')
                    continue
            if n in files:
                index[n].add(dirpath)
            if not stat.S_ISREG(st.st_mode):
                continue
            if (st.st_dev, st.st_ino) in ref_inodes:
                errors.append(f'comparte inodo con la referencia: {os.path.relpath(path, root)}')
                continue
            t = elf_type(path)
            if t in (2, 3):                    # ET_EXEC, ET_DYN
                elfs.append(path)
    for path in elfs:                          # also index by DT_SONAME
        _, soname, _, _ = dynamic(path)
        for s in soname:
            index[s].add(os.path.dirname(path))
    return sorted(elfs), index, errors


def plan_for(path, root, lib64, index):
    needed, _, runpath, rpath = dynamic(path)
    base = os.path.dirname(path)
    current = ':'.join(runpath or rpath)
    bundled = [n for n in needed if n in index]
    collisions = {n: sorted(os.path.relpath(d, root) for d in index[n])
                  for n in bundled if len(index[n]) > 1}
    if collisions:
        return {'status': 'collision', 'current': current, 'collisions': collisions}
    if not runpath and not rpath and not bundled:
        return {'status': 'untouched', 'current': current}

    entries, dropped = [], []
    for e in [x for x in current.split(':') if x]:
        target = os.path.normpath(base + e[len('$ORIGIN'):]) if e.startswith('$ORIGIN') else None
        if target and inside(target, root) and os.path.isdir(target) and has_shared_object(target):
            entries.append(token(target, base))
        else:
            dropped.append(e)
    required = [lib64] + sorted({next(iter(index[n])) for n in bundled} - {lib64})
    for d in required:
        entries.append(token(d, base))
    wanted = ':'.join(dict.fromkeys(entries))
    return {'status': 'ok' if wanted == current and not rpath else 'change',
            'current': current, 'new': wanted, 'dropped': dropped, 'uses_rpath': bool(rpath)}


def apply_change(path, new, patchelf):
    """Patch one file; verify; restore and raise on any failure."""
    with open(path, 'rb') as f:
        before = f.read()
    mode = stat.S_IMODE(os.lstat(path).st_mode)
    struct_before = structure(path)
    try:
        run([patchelf, '--set-rpath', new, path])
        with open(path, 'rb') as f:
            after = f.read()
        problems = []
        if run([patchelf, '--print-rpath', path]).strip() != new:
            problems.append('print-rpath no coincide')
        _, _, runpath, rpath = dynamic(path)
        if rpath or runpath != [new]:
            problems.append('no quedó como un único DT_RUNPATH')
        struct_after = structure(path)
        problems += [f'{k} distinto' for k in struct_before if struct_before[k] != struct_after[k]]
        changed = 0
        if len(after) != len(before):
            problems.append(f'tamaño {len(before)} -> {len(after)}')
        else:
            rng = section_range(before, '.dynstr')
            bounds = diff_bounds(before, after)
            if rng is None:
                problems.append('sin sección .dynstr')
            elif bounds and (bounds[0] < rng[0] or bounds[1] >= rng[0] + rng[1]):
                problems.append('bytes modificados fuera de .dynstr')
            elif bounds:
                changed = sum(1 for i in range(bounds[0], bounds[1] + 1) if before[i] != after[i])
        if stat.S_IMODE(os.lstat(path).st_mode) != mode:
            problems.append('permisos alterados')
        if problems:
            raise RuntimeError('; '.join(problems))
        return sha256_bytes(before), sha256_bytes(after), changed
    except Exception:
        with open(path, 'wb') as f:            # restore the exact original bytes
            f.write(before)
        os.chmod(path, mode)
        raise


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument('--root', required=True)
    ap.add_argument('--reference', required=True, help='reference install tree, never modified')
    ap.add_argument('--patchelf', required=True)
    ap.add_argument('--manifest', required=True)
    ap.add_argument('--dry-run', action='store_true')
    a = ap.parse_args()

    root, ref = os.path.realpath(a.root), os.path.realpath(a.reference)
    if not os.path.isdir(root) or not os.path.isdir(ref):
        sys.exit('root y reference deben ser directorios existentes')
    if inside(root, ref) or inside(ref, root):
        sys.exit(f'ABORTADO: la raíz experimental y la referencia se solapan ({root} / {ref})')
    lib64 = os.path.join(root, 'lib64')
    if not os.path.isdir(lib64):
        sys.exit('ABORTADO: no existe lib64 en la raíz')
    if os.path.exists(a.manifest):
        sys.exit(f'ABORTADO: el manifiesto ya existe, no se sobrescribe: {a.manifest}')

    patchelf = os.path.realpath(a.patchelf)
    tool = {'path': a.patchelf, 'sha256': sha256_file(patchelf),
            'version': run([patchelf, '--version']).strip()}

    elfs, index, errors = scan(root, ref)
    for e in errors:
        print('ERROR', e)
    if errors:
        sys.exit('ABORTADO: la raíz experimental no está aislada de la referencia')

    report = {'stage': '6A', 'date': datetime.datetime.now(datetime.timezone.utc).isoformat(),
              'root': a.root, 'reference': a.reference, 'dry_run': a.dry_run, 'patchelf': tool,
              'elf_count': len(elfs), 'files': []}
    counts = collections.Counter()
    failed = False
    for path in elfs:
        rel = os.path.relpath(path, root)
        p = plan_for(path, root, lib64, index)
        p['file'] = rel
        counts[p['status']] += 1
        if p['status'] == 'collision':
            failed = True
            print('COLISIÓN', rel, p['collisions'])
        elif p['status'] == 'change' and not a.dry_run and not failed:
            try:
                p['sha256_before'], p['sha256_after'], p['bytes_changed'] = apply_change(path, p['new'], patchelf)
                p['status'] = 'changed'
                counts['changed'] += 1
            except Exception as exc:
                p['status'] = 'failed'
                p['error'] = str(exc)
                counts['failed'] += 1
                failed = True
                print('FALLO', rel, '-', exc, '(archivo restaurado; proceso detenido)')
        report['files'].append(p)

    report['summary'] = dict(counts)
    os.makedirs(os.path.dirname(os.path.abspath(a.manifest)), exist_ok=True)
    with open(a.manifest, 'x', encoding='utf-8') as f:
        json.dump(report, f, indent=1, ensure_ascii=False)

    print(f'patchelf {tool["version"]} sha256={tool["sha256"]}')
    print(f'ELF evaluados={len(elfs)}  ' + '  '.join(f'{k}={v}' for k, v in sorted(counts.items())))
    print('modo:', 'simulación (sin cambios)' if a.dry_run else 'aplicado')
    print('manifiesto:', a.manifest)
    sys.exit(1 if failed else 0)


if __name__ == '__main__':
    main()
