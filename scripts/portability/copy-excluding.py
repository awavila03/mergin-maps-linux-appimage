#!/usr/bin/env python3
"""Copy an install tree leaving out whole shared libraries, selected by SONAME.

For every --soname the excluded set is the regular ELF file whose DT_SONAME
matches, plus every symlink of the tree that resolves to it (directly or
through other symlinks). Nothing is deleted: the destination is a new copy
without those entries.

Safety: the destination must not exist; source and destination must not
overlap; the source must have no symlink leaving the tree or broken, and no
hard links; a SONAME carried by more than one file, or by none, aborts.
The manifest records every excluded entry (sha256 of the files, target of
the symlinks) so that the exclusion can be reverted from the source.

Usage:
  copy-excluding.py --source SRC --dest DST --soname S [--soname S ...]
                    --manifest OUT.json [--dry-run]
"""

import argparse
import datetime
import hashlib
import json
import os
import re
import shutil
import stat
import struct
import subprocess
import sys


def inside(path, root):
    return path == root or path.startswith(root + os.sep)


def is_elf_so(path):
    with open(path, 'rb') as f:
        head = f.read(18)
    return len(head) == 18 and head[:4] == b'\x7fELF' and struct.unpack_from('<H', head, 16)[0] in (2, 3)


def soname(path):
    out = subprocess.run(['readelf', '-dW', path], capture_output=True, text=True,
                         env={'LC_ALL': 'C', 'PATH': '/usr/bin:/bin'}).stdout
    m = re.search(r'\(SONAME\)\s.*\[(.*?)\]', out)
    return m.group(1) if m else None


def sha256(path):
    h = hashlib.sha256()
    with open(path, 'rb') as f:
        for chunk in iter(lambda: f.read(1 << 20), b''):
            h.update(chunk)
    return h.hexdigest()


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument('--source', required=True)
    ap.add_argument('--dest', required=True)
    ap.add_argument('--soname', action='append', required=True)
    ap.add_argument('--manifest', required=True)
    ap.add_argument('--dry-run', action='store_true')
    a = ap.parse_args()

    src = os.path.realpath(a.source)
    dst = os.path.abspath(a.dest)
    if not os.path.isdir(src):
        sys.exit(f'ABORTADO: no existe el origen {src}')
    if os.path.lexists(dst):
        sys.exit(f'ABORTADO: el destino ya existe, no se sobrescribe: {dst}')
    if inside(os.path.realpath(os.path.dirname(dst)), src) or inside(src, os.path.realpath(dst)):
        sys.exit('ABORTADO: origen y destino se solapan')
    if os.path.lexists(a.manifest):
        sys.exit(f'ABORTADO: el manifiesto ya existe: {a.manifest}')

    # Inventory and safety checks on the source
    files, links, errors = [], [], []
    for dirpath, dirnames, filenames in os.walk(src, followlinks=False):
        for n in dirnames + filenames:
            p = os.path.join(dirpath, n)
            st = os.lstat(p)
            if stat.S_ISLNK(st.st_mode):
                t = os.path.realpath(p)
                if not inside(t, src) or not os.path.exists(t):
                    errors.append(f'enlace fuera del origen o roto: {os.path.relpath(p, src)}')
                links.append(p)
            elif stat.S_ISREG(st.st_mode):
                if st.st_nlink > 1:
                    errors.append(f'enlace duro (nlink={st.st_nlink}): {os.path.relpath(p, src)}')
                files.append(p)
    for e in errors:
        print('ERROR', e)
    if errors:
        sys.exit('ABORTADO: el origen no cumple las condiciones de seguridad')

    wanted = set(a.soname)
    by_soname = {}
    for p in files:
        if is_elf_so(p):
            s = soname(p)
            if s in wanted:
                by_soname.setdefault(s, []).append(p)
    for s in sorted(wanted):
        found = by_soname.get(s, [])
        if len(found) != 1:
            sys.exit(f'ABORTADO: SONAME {s} en {len(found)} archivos: '
                     + ', '.join(os.path.relpath(x, src) for x in found))

    real = {by_soname[s][0]: s for s in wanted}
    excluded = []
    for p, s in sorted(real.items()):
        excluded.append({'path': os.path.relpath(p, src), 'kind': 'file', 'soname': s,
                         'sha256': sha256(p), 'size': os.path.getsize(p)})
    for p in sorted(links):
        t = os.path.realpath(p)
        if t in real:
            excluded.append({'path': os.path.relpath(p, src), 'kind': 'symlink', 'soname': real[t],
                             'target': os.readlink(p)})
    skip = {os.path.join(src, e['path']) for e in excluded}

    report = {'stage': '6B', 'date': datetime.datetime.now(datetime.timezone.utc).isoformat(),
              'source': a.source, 'dest': a.dest, 'sonames': sorted(wanted), 'dry_run': a.dry_run,
              'excluded': excluded}
    for e in excluded:
        print(f'EXCLUIR {e["kind"]:7s} {e["path"]}' + (f' -> {e["target"]}' if e['kind'] == 'symlink' else
                                                    f'  sha256={e["sha256"]}'))

    copied = {'dirs': 0, 'files': 0, 'symlinks': 0}
    if not a.dry_run:
        os.mkdir(dst)
        dirs = [(src, dst)]
        for dirpath, dirnames, filenames in os.walk(src, followlinks=False):
            rel = os.path.relpath(dirpath, src)
            out = dst if rel == '.' else os.path.join(dst, rel)
            for n in sorted(dirnames + filenames):
                p, q = os.path.join(dirpath, n), os.path.join(out, n)
                if p in skip:
                    continue
                st = os.lstat(p)
                if stat.S_ISLNK(st.st_mode):
                    os.symlink(os.readlink(p), q)
                    os.utime(q, ns=(st.st_atime_ns, st.st_mtime_ns), follow_symlinks=False)
                    copied['symlinks'] += 1
                elif stat.S_ISDIR(st.st_mode):
                    os.mkdir(q)
                    dirs.append((p, q))
                    copied['dirs'] += 1
                else:
                    shutil.copy2(p, q, follow_symlinks=False)
                    copied['files'] += 1
        for p, q in reversed(dirs):            # directory modes and times last
            shutil.copystat(p, q, follow_symlinks=False)
    report['copied'] = copied

    with open(a.manifest, 'x', encoding='utf-8') as f:
        json.dump(report, f, indent=1, ensure_ascii=False)
    print(f'entradas excluidas={len(excluded)}  copiadas={copied}  '
          f'modo={"simulación (no se crea nada)" if a.dry_run else "copia creada"}  manifiesto={a.manifest}')


if __name__ == '__main__':
    main()
