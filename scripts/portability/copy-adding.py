#!/usr/bin/env python3
"""Copy an install tree and add files taken from build artifacts (stage 6C).

The source tree is copied unchanged (regular files, symlinks and directories,
with modes and times); the manifest of that plain copy is written; then every
--add file is copied into the new tree. Nothing is deleted or overwritten.

  --add SRC=REL@SHA256   SRC: artifact file (regular file, not a symlink)
                         REL: path inside the new tree; its directory must
                              already exist in the source tree and REL itself
                              must not exist there
                         SHA256: full hash, checked before and after copying

Safety: the destination and the output files must not exist; source and
destination must not overlap; the source must have no symlink leaving the
tree or broken, and no hard links. The added copy keeps the artifact's mode
and modification time and never shares its inode.

Usage:
  copy-adding.py --source SRC --dest DST --add SRC=REL@SHA256 [--add ...]
                 --manifest OUT.json --copy-manifest COPY.tsv [--dry-run]
"""

import argparse
import datetime
import hashlib
import importlib.util
import json
import os
import re
import shutil
import stat
import struct
import sys

HERE = os.path.dirname(os.path.realpath(__file__))


def load(name, filename):
    spec = importlib.util.spec_from_file_location(name, os.path.join(HERE, filename))
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


tman = load('tree_manifest', 'tree-manifest.py')


def inside(path, root):
    return path == root or path.startswith(root + os.sep)


def sha256(path):
    h = hashlib.sha256()
    with open(path, 'rb') as f:
        for chunk in iter(lambda: f.read(1 << 20), b''):
            h.update(chunk)
    return h.hexdigest()


def elf_type(path):
    with open(path, 'rb') as f:
        head = f.read(18)
    if len(head) < 18 or head[:4] != b'\x7fELF':
        return None
    return struct.unpack_from('<H', head, 16)[0]


def parse_add(spec):
    m = re.fullmatch(r'(.+)=(.+)@([0-9a-f]{64})', spec)
    if not m:
        sys.exit(f'ABORTADO: --add mal formado (SRC=REL@SHA256): {spec}')
    src, rel, digest = m.groups()
    if os.path.isabs(rel) or os.path.normpath(rel) != rel or rel.startswith('..'):
        sys.exit(f'ABORTADO: REL debe ser una ruta relativa normalizada dentro del árbol: {rel}')
    return os.path.abspath(src), rel, digest


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument('--source', required=True)
    ap.add_argument('--dest', required=True)
    ap.add_argument('--add', action='append', required=True)
    ap.add_argument('--manifest', required=True)
    ap.add_argument('--copy-manifest', required=True)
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
    for out in (a.manifest, a.copy_manifest):
        if os.path.lexists(out):
            sys.exit(f'ABORTADO: el archivo de salida ya existe: {out}')

    # Files to add: checked completely before anything is created
    adds, rels = [], set()
    for spec in a.add:
        s, rel, digest = parse_add(spec)
        st = os.lstat(s) if os.path.lexists(s) else None
        if st is None or not stat.S_ISREG(st.st_mode):
            sys.exit(f'ABORTADO: el artefacto no es un archivo regular: {s}')
        if inside(os.path.realpath(s), src) or inside(os.path.realpath(s), os.path.realpath(dst)):
            sys.exit(f'ABORTADO: el artefacto no puede estar dentro del origen ni del destino: {s}')
        got = sha256(s)
        if got != digest:
            sys.exit(f'ABORTADO: sha256 de {s} = {got}, se esperaba {digest}')
        parent = os.path.join(src, os.path.dirname(rel))
        if not os.path.isdir(parent) or os.path.islink(parent):
            sys.exit(f'ABORTADO: el directorio de destino no existe en el origen: {os.path.dirname(rel)}')
        if os.path.lexists(os.path.join(src, rel)) or rel in rels:
            sys.exit(f'ABORTADO: {rel} ya existe en el origen o está repetido; no se sobrescribe')
        rels.add(rel)
        adds.append({'source': s, 'path': rel, 'sha256': digest, 'size': st.st_size,
                     'mode': '%04o' % stat.S_IMODE(st.st_mode), 'elf_type': elf_type(s)})

    # Safety checks on the source tree
    errors, counts = [], {'dirs': 0, 'files': 0, 'symlinks': 0}
    for dirpath, dirnames, filenames in os.walk(src, followlinks=False):
        for n in dirnames + filenames:
            p = os.path.join(dirpath, n)
            st = os.lstat(p)
            if stat.S_ISLNK(st.st_mode):
                t = os.path.realpath(p)
                if not inside(t, src) or not os.path.exists(t):
                    errors.append(f'enlace fuera del origen o roto: {os.path.relpath(p, src)}')
            elif stat.S_ISREG(st.st_mode) and st.st_nlink > 1:
                errors.append(f'enlace duro (nlink={st.st_nlink}): {os.path.relpath(p, src)}')
    for e in errors:
        print('ERROR', e)
    if errors:
        sys.exit('ABORTADO: el origen no cumple las condiciones de seguridad')

    for x in adds:
        print(f'AÑADIR {x["path"]}  <- {x["source"]}  sha256={x["sha256"]}  '
              f'tamaño={x["size"]}  modo={x["mode"]}  ELF tipo={x["elf_type"]}')

    report = {'stage': '6C.1', 'date': datetime.datetime.now(datetime.timezone.utc).isoformat(),
              'source': a.source, 'dest': a.dest, 'dry_run': a.dry_run, 'added': adds}
    if not a.dry_run:
        os.mkdir(dst)
        dirs = [(src, dst)]
        for dirpath, dirnames, filenames in os.walk(src, followlinks=False):
            rel = os.path.relpath(dirpath, src)
            out = dst if rel == '.' else os.path.join(dst, rel)
            for n in sorted(dirnames + filenames):
                p, q = os.path.join(dirpath, n), os.path.join(out, n)
                st = os.lstat(p)
                if stat.S_ISLNK(st.st_mode):
                    os.symlink(os.readlink(p), q)
                    os.utime(q, ns=(st.st_atime_ns, st.st_mtime_ns), follow_symlinks=False)
                    counts['symlinks'] += 1
                elif stat.S_ISDIR(st.st_mode):
                    os.mkdir(q)
                    dirs.append((p, q))
                    counts['dirs'] += 1
                else:
                    shutil.copy2(p, q, follow_symlinks=False)
                    counts['files'] += 1
        for p, q in reversed(dirs):            # directory modes and times last
            shutil.copystat(p, q, follow_symlinks=False)

        # Manifest of the plain copy, before any addition
        tman.create(dst, a.copy_manifest)

        for x in adds:
            q = os.path.join(dst, x['path'])
            parent = os.path.dirname(q)
            pst = os.stat(parent)
            shutil.copy2(x['source'], q, follow_symlinks=False)
            os.utime(parent, ns=(pst.st_atime_ns, pst.st_mtime_ns))   # keep the copied dir time
            qs, ss = os.lstat(q), os.lstat(x['source'])
            if sha256(q) != x['sha256'] or (qs.st_dev, qs.st_ino) == (ss.st_dev, ss.st_ino):
                sys.exit(f'ABORTADO: la copia de {x["path"]} no coincide o comparte inodo con el artefacto')
            x['copied_mode'] = '%04o' % stat.S_IMODE(qs.st_mode)
    report['copied'] = counts

    with open(a.manifest, 'x', encoding='utf-8') as f:
        json.dump(report, f, indent=1, ensure_ascii=False)
    print(f'copiados={counts}  añadidos={len(adds)}  '
          f'modo={"simulación (no se crea nada)" if a.dry_run else "copia creada"}  manifiesto={a.manifest}')


if __name__ == '__main__':
    main()
