#!/usr/bin/env python3
"""Runtime check of a running Mergin Maps process (stage 6A, block B).

Reads /proc/PID/maps and /proc/PID/environ of the process and reports:
  - shared objects loaded from the experimental root (expected);
  - anything loaded from the reference tree (failure);
  - host libQt6* (failure);
  - host libraries whose SONAME the bundle also ships (listed for review:
    the loader took the host copy, usually because a host library asked
    for it first);
  - other host libraries (expected: glibc, GL/Mesa, X11/XCB, ...);
  - library search variables present in the process environment (failure).
Only variable names are printed, never their values.

Usage: check-maps.py --pid PID --root DIR --reference REF --report OUT.json
"""

import argparse
import json
import os
import re
import subprocess
import sys

SEARCH_VARS = ('LD_LIBRARY_PATH', 'LD_PRELOAD', 'QT_PLUGIN_PATH', 'QML_IMPORT_PATH', 'QML2_IMPORT_PATH')


def inside(path, root):
    return path == root or path.startswith(root + os.sep)


def soname(path):
    out = subprocess.run(['readelf', '-dW', path], capture_output=True, text=True,
                         env={'LC_ALL': 'C', 'PATH': '/usr/bin:/bin'}).stdout
    m = re.search(r'\(SONAME\)\s.*\[(.*?)\]', out)
    return m.group(1) if m else os.path.basename(path)


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument('--pid', required=True, type=int)
    ap.add_argument('--root', required=True)
    ap.add_argument('--reference', required=True)
    ap.add_argument('--report', required=True)
    a = ap.parse_args()
    root, ref = os.path.realpath(a.root), os.path.realpath(a.reference)

    bundled = set()
    for dirpath, _, files in os.walk(root, followlinks=False):
        bundled.update(files)

    with open(f'/proc/{a.pid}/maps') as f:
        mapped = sorted({l.split(None, 5)[5].strip() for l in f
                         if len(l.split(None, 5)) == 6 and '.so' in l.split(None, 5)[5]})
    with open(f'/proc/{a.pid}/environ', 'rb') as f:
        env_names = {e.split(b'=', 1)[0].decode(errors='replace') for e in f.read().split(b'\0') if e}

    result = {'from_root': [], 'from_reference': [], 'host_qt': [], 'host_bundled_soname': [],
              'host_other': [], 'search_vars_present': sorted(v for v in SEARCH_VARS if v in env_names)}
    for path in mapped:
        p = path.replace(' (deleted)', '')
        if inside(p, root):
            result['from_root'].append(os.path.relpath(p, root))
        elif inside(p, ref):
            result['from_reference'].append(p)
        else:
            name = soname(p) if os.path.exists(p) else os.path.basename(p)
            if name.startswith('libQt6'):
                result['host_qt'].append(p)
            elif name in bundled:
                result['host_bundled_soname'].append(f'{name} -> {p}')
            else:
                result['host_other'].append(p)

    with open(a.report, 'x', encoding='utf-8') as f:
        json.dump(result, f, indent=1, ensure_ascii=False)

    fail = result['from_reference'] or result['host_qt'] or result['search_vars_present']
    print(f'objetos desde la copia: {len(result["from_root"])}')
    print(f'objetos desde la referencia: {len(result["from_reference"])}')
    print(f'Qt del anfitrión: {len(result["host_qt"])}')
    print(f'variables de búsqueda presentes: {", ".join(result["search_vars_present"]) or "ninguna"}')
    print(f'sonames empaquetados tomados del anfitrión (revisar): {len(result["host_bundled_soname"])}')
    for x in result['host_bundled_soname']:
        print('   ', x)
    print(f'otras bibliotecas del anfitrión: {len(result["host_other"])}')
    print('resultado:', 'FALLO' if fail else 'OK', '| informe:', a.report)
    sys.exit(1 if fail else 0)


if __name__ == '__main__':
    main()
