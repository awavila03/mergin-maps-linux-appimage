#!/bin/bash
# Builds the Mergin Maps AppImage (v0.1.0-alpha, internal use) from the
# validated install tree. Nothing is compiled and the source tree is only read.
#
#   scripts/build-appimage.sh [OUTPUT_DIR]
#
# OUTPUT_DIR defaults to dist/appimage-<version>; give another one to rebuild
# without touching an image that has already been validated.
#
# Steps (each one must pass before the next):
#   1. Check the pinned appimagetool and runtime in cache/appimage-tools.
#   2. Check that dist/install-mm-6c is identical to its final manifest
#      (stage 6C, including libxcb-cursor from 6C.2).
#   3. Copy it into a new AppDir (cp -a) and check the copy against the same
#      manifest and for isolation (no shared inode, no symlink leaving it).
#   4. Add AppRun, the desktop entry, the icon and the licence notices.
#   5. Static checks of the AppDir (stage A2 of the alpha plan).
#   6. Build the AppImage, extract it again and compare it with the AppDir.
#
# The output directory must not exist: nothing is overwritten or removed.
set -euo pipefail
umask 022

PROJECT="$(cd "$(dirname "$(readlink -f "$0")")/.." && pwd -P)"
VERSION=0.1.0-alpha
SRC="$PROJECT/dist/install-mm-6c"
SRC_MANIFEST="$PROJECT/dist/test-6c/manifests/6c-final.tsv"
VCPKG_SHARE="$PROJECT/build/mm-release/vcpkg_installed/x64-linux/share"
UPSTREAM_LICENSE="$PROJECT/build/src/LICENSE"
[ "$#" -le 1 ] || { echo "uso: $0 [OUTPUT_DIR]" >&2; exit 2; }
OUT="$(realpath -m -- "${1:-$PROJECT/dist/appimage-$VERSION}")"
APPDIR="$OUT/MerginMaps.AppDir"
IMAGE="$OUT/MerginMaps-$VERSION-x86_64.AppImage"
TM=(python3 -I -B "$PROJECT/scripts/portability/tree-manifest.py")

TOOLS="$PROJECT/cache/appimage-tools"
APPIMAGETOOL="$TOOLS/appimagetool-1.9.1-x86_64.AppImage"
RUNTIME="$TOOLS/runtime-20251108-x86_64"
# Digests published by GitHub for the release assets:
#   AppImage/appimagetool 1.9.1, appimagetool-x86_64.AppImage
#   AppImage/type2-runtime 20251108, runtime-x86_64
readonly APPIMAGETOOL_SHA256=ed4ce84f0d9caff66f50bcca6ff6f35aae54ce8135408b3fa33abfc3cb384eb0
readonly RUNTIME_SHA256=2fca8b443c92510f1483a883f60061ad09b46b978b2631c807cd873a47ec260d

fail() { echo "ERROR: $*" >&2; exit 1; }
step() { echo; echo "== $*"; }

check_sha256() {   # $1 file, $2 expected digest
    [ -f "$1" ] && [ ! -L "$1" ] || fail "falta $1"
    [ "$(sha256sum -- "$1" | cut -d' ' -f1)" = "$2" ] || fail "SHA-256 de $1 distinto del fijado"
    echo "SHA-256 correcto: ${1#"$PROJECT"/}"
}

# SOURCE_DATE_EPOCH is the time of the last commit (HEAD): the same content
# packaged after another commit gets other timestamps and another SHA-256.
source_date_epoch() {   # prints it; stops the build when it cannot be read
    local t
    t="$(git -C "$PROJECT" log -1 --format=%ct 2>/dev/null)" \
        || fail "no se puede leer la fecha del último commit con git log (SOURCE_DATE_EPOCH)"
    [[ "$t" =~ ^[1-9][0-9]*$ ]] || fail "fecha del último commit no válida para SOURCE_DATE_EPOCH: '$t'"
    printf '%s\n' "$t"
}

# appimagetool writes the image MD5 into the runtime's .digest_md5 section:
# the first bytes of the image must equal the pinned runtime everywhere else.
check_header() {   # $1 image, $2 runtime
    local image="$1" runtime="$2" section doff dsize rsize isize out rc=0 counts
    section="$(LC_ALL=C readelf -S -W -- "$runtime" | awk '$2 == ".digest_md5" { print $5, $6 }')" \
        || fail "no se pueden leer las secciones de $runtime"
    [[ "$section" =~ ^([0-9a-f]+)\ ([0-9a-f]+)$ ]] || fail "$runtime no tiene una única sección .digest_md5"
    doff=$((16#${BASH_REMATCH[1]})); dsize=$((16#${BASH_REMATCH[2]}))
    rsize="$(stat -c %s -- "$runtime")" || fail "no se puede leer el tamaño de $runtime"
    isize="$(stat -c %s -- "$image")" || fail "no se puede leer el tamaño de $image"
    [ "$dsize" -gt 0 ] && [ $((doff + dsize)) -le "$rsize" ] || fail ".digest_md5 fuera de $runtime"
    [ "$isize" -gt "$rsize" ] || fail "$image ($isize bytes) no contiene el runtime completo ($rsize bytes) y una carga"
    # cmp: 0 equal, 1 different (evaluated below), 2 or more error
    out="$(LC_ALL=C cmp -l -n "$rsize" -- "$image" "$runtime")" || rc=$?
    case "$rc" in
        0) counts="0 0" ;;
        1) counts="$(awk -v o="$doff" -v s="$dsize" '
               NF != 3 || $1 !~ /^[0-9]+$/ { bad = 1; exit }
               { b = $1 - 1; if (b < o || b >= o + s) n++; else m++ }
               END { if (bad || NR == 0) exit 1; print n + 0, m + 0 }' <<<"$out")" \
               || fail "salida de cmp no interpretable al comparar $image con $runtime" ;;
        *) fail "cmp no pudo comparar $image con $runtime (código $rc)" ;;
    esac
    [ "${counts% *}" = 0 ] || fail "la cabecera difiere del runtime fijado fuera de .digest_md5 (${counts% *} bytes)"
    echo "cabecera = runtime fijado (bytes distintos solo en .digest_md5: ${counts#* } de $dsize): sí"
}

step "1. Herramientas fijadas"
check_sha256 "$APPIMAGETOOL" "$APPIMAGETOOL_SHA256"
check_sha256 "$RUNTIME" "$RUNTIME_SHA256"
[ -x "$APPIMAGETOOL" ] || fail "$APPIMAGETOOL no es ejecutable"
EPOCH="$(source_date_epoch)" || exit 1
echo "SOURCE_DATE_EPOCH: $EPOCH (último commit)"

step "2. Árbol de origen"
[ ! -L "$SRC" ] && [ -d "$SRC" ] || fail "no existe $SRC"
"${TM[@]}" compare "$SRC" "$SRC_MANIFEST" || fail "$SRC no coincide con su manifiesto"
[ -f "$PROJECT/scripts/AppRun" ] || fail "falta scripts/AppRun"
for f in merginmaps.desktop merginmaps.png; do [ -f "$PROJECT/assets/$f" ] || fail "falta assets/$f"; done
[ -f "$UPSTREAM_LICENSE" ] || fail "falta $UPSTREAM_LICENSE"
[ -d "$VCPKG_SHARE" ] || fail "falta $VCPKG_SHARE"
desktop-file-validate "$PROJECT/assets/merginmaps.desktop" || fail "entrada de escritorio no válida"
[ ! -e "$OUT" ] && [ ! -L "$OUT" ] || fail "$OUT ya existe; no se sobrescribe"

step "3. Copia al AppDir"
mkdir "$OUT"
cp -a -- "$SRC" "$APPDIR"
"${TM[@]}" compare "$APPDIR" "$SRC_MANIFEST" || fail "la copia no coincide con el manifiesto"
"${TM[@]}" isolation "$APPDIR" "$SRC" || fail "la copia comparte inodos o enlaces con el origen"

step "4. Archivos de la AppImage"
install -m 0755 "$PROJECT/scripts/AppRun" "$APPDIR/AppRun"
install -m 0644 "$PROJECT/assets/merginmaps.desktop" "$APPDIR/merginmaps.desktop"
install -m 0644 "$PROJECT/assets/merginmaps.png" "$APPDIR/merginmaps.png"
ln -s merginmaps.png "$APPDIR/.DirIcon"

LIC="$APPDIR/share/licenses"
install -d -m 0755 "$LIC/mergin-maps"
install -m 0644 "$UPSTREAM_LICENSE" "$LIC/mergin-maps/LICENSE"
n=0
for c in "$VCPKG_SHARE"/*/copyright; do
    port="$(basename "$(dirname "$c")")"
    [ -f "$c" ] && [ ! -L "$c" ] || fail "$c no es un archivo regular"
    [ ! -e "$LIC/$port" ] || fail "colisión de licencias: $port"
    install -d -m 0755 "$LIC/$port"
    install -m 0644 "$c" "$LIC/$port/copyright"
    n=$((n + 1))
done
echo "avisos de licencia de vcpkg: $n; Mergin Maps: 1; libxcb-cursor0 (6C.2): ya presente"
"${TM[@]}" create "$APPDIR" "$OUT/appdir.tsv"

step "5. Comprobaciones estáticas del AppDir"
[ -x "$APPDIR/bin/MerginMaps" ] && [ -d "$APPDIR/bin" ] && [ ! -e "$APPDIR/usr" ] \
    || fail "bin/ debe estar en la raíz del AppDir (búsqueda de qgisbuildpath.txt)"
echo "bin/ en la raíz: sí"
w="$(find "$APPDIR" ! -type l -perm /o+w -printf '%P\n')"
[ -z "$w" ] || fail "entradas con escritura para otros: $w"
echo "escritura para otros: ninguna"
s="$(find "$APPDIR" ! -type l -perm /6000 -printf '%P\n')"
[ -z "$s" ] || fail "entradas setuid/setgid: $s"
echo "setuid/setgid: ninguna"
e="$(grep -E '^[[:space:]]*export[[:space:]]' "$APPDIR/AppRun" | sed -E 's/^[[:space:]]*export[[:space:]]+//')"
[ "$e" = "QT_AUDIO_BACKEND=pulseaudio" ] || fail "AppRun exporta algo más que QT_AUDIO_BACKEND: $e"
echo "AppRun exporta: $e"
"${TM[@]}" isolation "$APPDIR" "$SRC" || fail "enlaces fuera del AppDir"

step "6. AppImage"
# Fixed timestamps in the squashfs image (mksquashfs honours SOURCE_DATE_EPOCH)
env -i PATH=/usr/bin:/bin HOME="$HOME" ARCH=x86_64 VERSION="$VERSION" \
    SOURCE_DATE_EPOCH="$EPOCH" LANG=C.UTF-8 \
    "$APPIMAGETOOL" --no-appstream --runtime-file "$RUNTIME" --comp zstd \
    "$APPDIR" "$IMAGE"
[ -f "$IMAGE" ] || fail "no se generó $IMAGE"
chmod 0755 "$IMAGE"

# The runtime only unpacks the image here; the application is not started
mkdir "$OUT/extract"
(cd "$OUT/extract" && "$IMAGE" --appimage-extract >/dev/null)
"${TM[@]}" compare "$OUT/extract/squashfs-root" "$OUT/appdir.tsv" || fail "el contenido de la AppImage difiere del AppDir"
check_header "$IMAGE" "$RUNTIME"

(cd "$OUT" && sha256sum "$(basename "$IMAGE")" > SHA256SUMS)
echo
echo "AppImage: $IMAGE"
echo "tamaño:   $(stat -c %s "$IMAGE") bytes ($(du -h "$IMAGE" | cut -f1))"
echo "SHA-256:  $(cut -d' ' -f1 "$OUT/SHA256SUMS")"
