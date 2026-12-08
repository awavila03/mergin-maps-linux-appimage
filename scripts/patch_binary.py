#!/usr/bin/env python3

import sys
from pathlib import Path
import shutil

source = Path(sys.argv[1])
target = Path(sys.argv[2])

old = b"/home/runner/work/mobile/mobile/build-mm/app/android/assets/qgis-data"
new = b"./share/input/qgis-data"

assert source.resolve() != target.resolve()

binary = source.read_bytes()

assert binary.count(old + b"\x00") == 1
assert len(new) < len(old)

replacement = new.ljust(len(old), b"\x00")
patched = binary.replace(old + b"\x00", replacement + b"\x00")

assert len(patched) == len(binary)

shutil.copy2(source, target)
target.write_bytes(patched)

print("Binary successfully patched")
