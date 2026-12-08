#!/usr/bin/env python3
"""Manifest of an install tree, and isolation checks between two trees.

  tree-manifest.py create  ROOT OUT.tsv
      One line per entry (the root included): kind, mode, size, sha256 or
      symlink target, relative path. Symlinks are recorded, never followed.

  tree-manifest.py compare ROOT MANIFEST.tsv
      Rebuilds the manifest of ROOT and reports every difference
      (content, mode, symlink target, added or missing entries).

  tree-manifest.py isolation ROOT REFERENCE
      ROOT must not share any inode with REFERENCE (no hard links between
      the experimental copy and the reference), and no symlink in ROOT may
      resolve outside ROOT.

Exit status: 0 when everything matches, 1 otherwise.
"""

import hashlib
import os
import stat
import sys


def sha256(path):
    h = hashlib.sha256()
    with open(path, 'rb') as f:
        for chunk in iter(lambda: f.read(1 << 20), b''):
            h.update(chunk)
    return h.hexdigest()


def walk(root):
    """Yield (relative path, lstat) for the root and everything under it."""
    yield '.', os.lstat(root)
    for dirpath, dirnames, filenames in os.walk(root, followlinks=False):
        dirnames.sort()
        for name in dirnames + sorted(filenames):
            path = os.path.join(dirpath, name)
            yield os.path.relpath(path, root), os.lstat(path)


def entry(root, rel, st):
    path = os.path.join(root, rel)
    mode = '%04o' % stat.S_IMODE(st.st_mode)
    if stat.S_ISLNK(st.st_mode):
        return ('l', mode, '-', os.readlink(path))
    if stat.S_ISDIR(st.st_mode):
        return ('d', mode, '-', '-')
    if stat.S_ISREG(st.st_mode):
        return ('f', mode, str(st.st_size), sha256(path))
    return ('?', mode, '-', '-')


def build(root):
    return {rel: entry(root, rel, st) for rel, st in walk(root)}


def create(root, out):
    manifest = build(root)
    with open(out, 'w', encoding='utf-8') as f:
        for rel in sorted(manifest):
            f.write('\t'.join(manifest[rel] + (rel,)) + '\n')
    kinds = {}
    for k, *_ in manifest.values():
        kinds[k] = kinds.get(k, 0) + 1
    print(f'manifiesto: {out}  entradas={len(manifest)}  '
          f'archivos={kinds.get("f", 0)} directorios={kinds.get("d", 0)} '
          f'enlaces={kinds.get("l", 0)} otros={kinds.get("?", 0)}')
    return 0


def load(path):
    manifest = {}
    with open(path, encoding='utf-8') as f:
        for line in f:
            kind, mode, size, value, rel = line.rstrip('\n').split('\t', 4)
            manifest[rel] = (kind, mode, size, value)
    return manifest


def compare(root, path):
    expected = load(path)
    current = build(root)
    missing = sorted(set(expected) - set(current))
    added = sorted(set(current) - set(expected))
    changed = sorted(r for r in set(expected) & set(current) if expected[r] != current[r])
    for r in missing:
        print('FALTA     ', r)
    for r in added:
        print('NUEVO     ', r)
    for r in changed:
        what = [n for n, a, b in zip(('tipo', 'permisos', 'tamaño', 'contenido/destino'),
                                     expected[r], current[r]) if a != b]
        print('CAMBIADO  ', r, '(' + ', '.join(what) + ')')
    ok = not (missing or added or changed)
    print(f'comparación con {path}: entradas={len(expected)} faltan={len(missing)} '
          f'nuevas={len(added)} cambiadas={len(changed)} -> {"IDÉNTICO" if ok else "DIFERENCIAS"}')
    return 0 if ok else 1


def inside(path, root):
    return path == root or path.startswith(root + os.sep)


def isolation(root, reference):
    root = os.path.realpath(root)
    reference = os.path.realpath(reference)
    errors = 0

    ref_inodes = set()
    for rel, st in walk(reference):
        if stat.S_ISREG(st.st_mode):
            ref_inodes.add((st.st_dev, st.st_ino))

    shared = links = escapes = multi = 0
    for rel, st in walk(root):
        path = os.path.join(root, rel)
        if stat.S_ISREG(st.st_mode):
            if (st.st_dev, st.st_ino) in ref_inodes:
                shared += 1
                print('INODO COMPARTIDO con la referencia:', rel)
            if st.st_nlink > 1:
                multi += 1
                print('AVISO enlace duro (nlink=%d):' % st.st_nlink, rel)
        elif stat.S_ISLNK(st.st_mode):
            links += 1
            target = os.path.realpath(path)
            if not inside(target, root) or not os.path.exists(target):
                escapes += 1
                print('ENLACE fuera de la raíz o roto:', rel, '->', os.readlink(path))
    errors = shared + escapes
    print(f'aislamiento: inodos compartidos={shared} enlaces simbólicos={links} '
          f'escapan o rotos={escapes} archivos con nlink>1={multi} -> {"OK" if not errors else "FALLO"}')
    return 0 if not errors else 1


def main(argv):
    if len(argv) != 4 or argv[1] not in ('create', 'compare', 'isolation'):
        print(__doc__, file=sys.stderr)
        return 2
    cmd, a, b = argv[1:]
    if not os.path.isdir(a):
        print('no es un directorio:', a, file=sys.stderr)
        return 2
    return {'create': create, 'compare': compare, 'isolation': isolation}[cmd](a, b)


if __name__ == '__main__':
    sys.exit(main(sys.argv))
