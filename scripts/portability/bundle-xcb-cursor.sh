#!/bin/bash
# Stage 6C.2: add libxcb-cursor (runtime library, SONAME link and license) to
# an install tree, reproducibly, from the libxcb-cursor0 package installed in
# the build container. Run inside the container:
#
#   docker exec -u "$(id -u):$(id -g)" -w /work mergin-maps-build \
#     scripts/portability/bundle-xcb-cursor.sh --dest DIR --manifest OUT.json [--dry-run]
#
# Entries written under DEST (each one only if absent):
#   lib64/libxcb-cursor.so.0.0.0              (0644, package modification time)
#   lib64/libxcb-cursor.so.0 -> libxcb-cursor.so.0.0.0
#   share/licenses/libxcb-cursor0/copyright   (0644, package modification time)
#
# Phase A verifies everything before writing: OS, package (status, version,
# architecture, source, dpkg --verify, file ownership), pinned SHA-256 of the
# library and the license, link target, ELF (type, SONAME, exact NEEDED, no
# RUNPATH/RPATH, highest GLIBC version), and the destination and manifest
# paths. While experimental, DEST and the manifest must lie inside
# /work/dist/test-6c2, given without ".." and without any symlink in the path;
# the approved install trees are refused. An entry already present and
# identical is left alone (idempotent); a different one aborts the run.
#
# Phase B creates only what is missing, by hard-linking staged copies or
# creating the symlink (never overwriting), then writes the manifest the same
# way. On any failure, everything created by this run (entries, directories,
# manifest) is removed again in reverse order; nothing pre-existing is touched.
# Staging happens in a private directory on the same filesystem.
#
# --dry-run prints the plan after phase A and writes nothing (no manifest).
#
# This reproduces the packaging from the current container image; it does
# not make the Docker image itself reproducible (apt versions are not pinned
# there: a different package version makes this script fail on purpose).
set -euo pipefail
umask 022
export LC_ALL=C

# Pinned values ---------------------------------------------------------------
readonly PKG=libxcb-cursor0
readonly PKG_VERSION=0.1.4-1build1
readonly PKG_ARCH=amd64
readonly PKG_SOURCE=xcb-util-cursor
readonly OS_ID=ubuntu
readonly OS_VERSION_ID=24.04
readonly SRC_LIB=/usr/lib/x86_64-linux-gnu/libxcb-cursor.so.0.0.0
readonly SRC_LINK=/usr/lib/x86_64-linux-gnu/libxcb-cursor.so.0
readonly SRC_LICENSE=/usr/share/doc/libxcb-cursor0/copyright
readonly LIB_SHA256=10fc489c85d5a208843437d4a9b8867b9599b29a1b0a8e864afa79dca141aceb
readonly LICENSE_SHA256=8ee3b982784137d7e651d37c8c0978983984b0fe93ce2760013b0abbf6652bed
readonly LINK_TARGET=libxcb-cursor.so.0.0.0
readonly SONAME=libxcb-cursor.so.0
readonly NEEDED="libxcb-render-util.so.0 libxcb-render.so.0 libxcb-image.so.0 libxcb.so.1 libc.so.6"
readonly GLIBC_MAX=2.38
readonly REL_LIB=lib64/libxcb-cursor.so.0.0.0
readonly REL_LINK=lib64/libxcb-cursor.so.0
readonly REL_LICENSE=share/licenses/libxcb-cursor0/copyright
readonly ALLOWED_ROOT=/work/dist/test-6c2
readonly PROTECTED="/work/dist/install-mm /work/dist/install-mm-6a /work/dist/install-mm-6b /work/dist/install-mm-6c"

die() { echo "ABORTADO: $*" >&2; exit 1; }
sha() { sha256sum -- "$1" | cut -d' ' -f1; }
inside() { case "$1/" in "$2"/*) return 0 ;; *) return 1 ;; esac; }

# Arguments -----------------------------------------------------------------------
DEST= MANIFEST= DRY_RUN=0
while [ $# -gt 0 ]; do
    case "$1" in
        --dest) [ $# -ge 2 ] || die "falta el valor de --dest"; DEST="$2"; shift 2 ;;
        --manifest) [ $# -ge 2 ] || die "falta el valor de --manifest"; MANIFEST="$2"; shift 2 ;;
        --dry-run) DRY_RUN=1; shift ;;
        *) echo "Argumento no reconocido: $1" >&2; exit 2 ;;
    esac
done
[ -n "$DEST" ] && [ -n "$MANIFEST" ] || { echo "Uso: $0 --dest DIR --manifest OUT.json [--dry-run]" >&2; exit 2; }

# Phase A: verification (nothing is written) --------------------------------------------
# Paths: absolute, no "..", no symlink anywhere, canonical form inside ALLOWED_ROOT.
check_path() {   # $1 label, $2 path that must exist
    local p="$2" canon
    case "$p" in /*) ;; *) die "$1 debe ser una ruta absoluta: $p" ;; esac
    case "/$p/" in */../*|*/./*) die "$1 contiene componentes '..' o '.': $p" ;; esac
    canon="$(realpath -e -- "$p" 2>/dev/null)" || die "$1 no existe: $p"
    [ "$canon" = "$(realpath -s -m -- "$p")" ] || die "$1 atraviesa un enlace simbólico: $p -> $canon"
    printf '%s' "$canon"
}
[ -d "$ALLOWED_ROOT" ] && [ ! -L "$ALLOWED_ROOT" ] && [ "$(realpath -e "$ALLOWED_ROOT")" = "$ALLOWED_ROOT" ] \
    || die "el directorio autorizado $ALLOWED_ROOT no existe o no es un directorio real"
DEST="$(check_path "el destino" "$DEST")"
[ -d "$DEST" ] || die "el destino no es un directorio: $DEST"
inside "$DEST" "$ALLOWED_ROOT" && [ "$DEST" != "$ALLOWED_ROOT" ] \
    || die "el destino debe estar dentro de $ALLOWED_ROOT: $DEST"
for p in $PROTECTED; do
    { [ "$DEST" = "$p" ] || inside "$DEST" "$p" || inside "$p" "$DEST"; } && die "destino protegido: $DEST"
done
[ -d "$DEST/lib64" ] && [ ! -L "$DEST/lib64" ] && [ -w "$DEST/lib64" ] || die "falta $DEST/lib64, es un enlace o no se puede escribir"

MANIFEST_DIR="$(check_path "el directorio del manifiesto" "$(dirname -- "$MANIFEST")")"
MANIFEST="$MANIFEST_DIR/$(basename -- "$MANIFEST")"
inside "$MANIFEST_DIR" "$ALLOWED_ROOT" || die "el manifiesto debe estar dentro de $ALLOWED_ROOT: $MANIFEST"
inside "$MANIFEST" "$DEST" && die "el manifiesto no puede estar dentro del destino: $MANIFEST"
[ -e "$MANIFEST" ] || [ -L "$MANIFEST" ] && die "el manifiesto ya existe: $MANIFEST"
[ -w "$MANIFEST_DIR" ] || die "no se puede escribir en $MANIFEST_DIR"
[ "$(stat -c %d "$DEST")" = "$(stat -c %d "$ALLOWED_ROOT")" ] && [ "$(stat -c %d "$MANIFEST_DIR")" = "$(stat -c %d "$ALLOWED_ROOT")" ] \
    || die "el destino y el manifiesto deben estar en el mismo sistema de archivos que $ALLOWED_ROOT"

# Operating system and package
OS_LINE="$(. /etc/os-release && printf '%s %s' "$ID" "$VERSION_ID")"
[ "$OS_LINE" = "$OS_ID $OS_VERSION_ID" ] || die "sistema $OS_LINE, se esperaba $OS_ID $OS_VERSION_ID"
[ "$(dpkg --print-architecture)" = "$PKG_ARCH" ] || die "arquitectura de dpkg distinta de $PKG_ARCH"
PKG_LINE="$(dpkg-query -W -f '${Status}|${Version}|${Architecture}|${source:Package}' "$PKG" 2>/dev/null)" \
    || die "el paquete $PKG no está instalado"
[ "$PKG_LINE" = "install ok installed|$PKG_VERSION|$PKG_ARCH|$PKG_SOURCE" ] \
    || die "paquete $PKG: '$PKG_LINE', se esperaba 'install ok installed|$PKG_VERSION|$PKG_ARCH|$PKG_SOURCE'"
VERIFY="$(dpkg --verify "$PKG" 2>&1)" || die "dpkg --verify $PKG falló: $VERIFY"
[ -z "$VERIFY" ] || die "dpkg --verify $PKG informa de cambios: $VERIFY"
for f in "$SRC_LIB" "$SRC_LINK" "$SRC_LICENSE"; do
    [ "$(dpkg -S -- "$f" 2>/dev/null)" = "$PKG:$PKG_ARCH: $f" ] || die "$f no pertenece a $PKG:$PKG_ARCH"
done

# Source files
[ -f "$SRC_LIB" ] && [ ! -L "$SRC_LIB" ] || die "$SRC_LIB no es un archivo regular"
[ "$(sha "$SRC_LIB")" = "$LIB_SHA256" ] || die "sha256 de $SRC_LIB distinto del fijado"
[ -L "$SRC_LINK" ] && [ "$(readlink -- "$SRC_LINK")" = "$LINK_TARGET" ] || die "$SRC_LINK no apunta a $LINK_TARGET"
[ -f "$SRC_LICENSE" ] && [ ! -L "$SRC_LICENSE" ] || die "$SRC_LICENSE no es un archivo regular"
[ "$(sha "$SRC_LICENSE")" = "$LICENSE_SHA256" ] || die "sha256 de $SRC_LICENSE distinto del fijado"

# ELF of the library
HDR="$(readelf -hW "$SRC_LIB")"
grep -Eq 'Class:[[:space:]]+ELF64' <<<"$HDR" && grep -Eq 'Type:[[:space:]]+DYN' <<<"$HDR" \
    && grep -Eq 'Machine:[[:space:]]+Advanced Micro Devices X86-64' <<<"$HDR" || die "cabecera ELF inesperada"
DYN="$(readelf -dW "$SRC_LIB")"
got_soname="$(sed -n 's/.*(SONAME).*\[\(.*\)\]/\1/p' <<<"$DYN")"
got_needed="$(sed -n 's/.*(NEEDED).*\[\(.*\)\]/\1/p' <<<"$DYN" | tr '\n' ' ' | sed 's/ $//')"
[ "$got_soname" = "$SONAME" ] || die "SONAME '$got_soname', se esperaba '$SONAME'"
[ "$got_needed" = "$NEEDED" ] || die "NEEDED '$got_needed', se esperaba '$NEEDED'"
grep -Eq '\((RUNPATH|RPATH)\)' <<<"$DYN" && die "la biblioteca de origen tiene RUNPATH o RPATH"
got_glibc="$(objdump -T "$SRC_LIB" | grep -o 'GLIBC_[0-9.]*' | sed 's/GLIBC_//' | sort -Vu | tail -1)"
[ "$got_glibc" = "$GLIBC_MAX" ] || die "GLIBC máximo $got_glibc, se esperaba $GLIBC_MAX"

# Destination entries: absent -> install, identical -> keep, anything else -> abort
state_file() {   # $1 rel, $2 sha256
    local p="$DEST/$1"
    if [ ! -e "$p" ] && [ ! -L "$p" ]; then echo absent; return; fi
    [ -f "$p" ] && [ ! -L "$p" ] && [ "$(stat -c %a "$p")" = 644 ] && [ "$(sha "$p")" = "$2" ] \
        || die "$p ya existe con otro contenido, tipo o permisos; no se sobrescribe"
    echo present
}
state_link() {
    local p="$DEST/$REL_LINK"
    if [ ! -e "$p" ] && [ ! -L "$p" ]; then echo absent; return; fi
    [ -L "$p" ] && [ "$(readlink -- "$p")" = "$LINK_TARGET" ] || die "$p ya existe y no es el enlace a $LINK_TARGET"
    echo present
}
# Intermediate directories of the license: real directories (no symlink) or absent
DIRS_TO_CREATE=()
d="$DEST"
for c in share licenses libxcb-cursor0; do
    d="$d/$c"
    if [ -L "$d" ]; then die "directorio intermedio es un enlace simbólico: $d"
    elif [ -e "$d" ]; then
        [ -d "$d" ] || die "no es un directorio: $d"
        [ "$(realpath -e -- "$d")" = "$d" ] || die "directorio intermedio redirigido: $d"
    else DIRS_TO_CREATE+=("$d")
    fi
done
LIB_STATE="$(state_file "$REL_LIB" "$LIB_SHA256")"
LICENSE_STATE="$(state_file "$REL_LICENSE" "$LICENSE_SHA256")"
LINK_STATE="$(state_link)"
if [ ${#DIRS_TO_CREATE[@]} -gt 0 ]; then
    parent="$(dirname -- "${DIRS_TO_CREATE[0]}")"
else
    parent="$DEST/share/licenses/libxcb-cursor0"
fi
[ -w "$parent" ] || [ "$LICENSE_STATE" = present ] || die "no se puede escribir en $parent"

echo "origen: $PKG $PKG_VERSION $PKG_ARCH ($PKG_SOURCE), dpkg --verify sin cambios, sha256 fijados correctos"
echo "destino: $DEST"
for x in "${DIRS_TO_CREATE[@]+"${DIRS_TO_CREATE[@]}"}"; do echo "  crear directorio  ${x#"$DEST"/}"; done
echo "  $REL_LIB: $([ "$LIB_STATE" = absent ] && echo 'instalar' || echo 'ya presente e idéntica')"
echo "  $REL_LICENSE: $([ "$LICENSE_STATE" = absent ] && echo 'instalar' || echo 'ya presente e idéntica')"
echo "  $REL_LINK -> $LINK_TARGET: $([ "$LINK_STATE" = absent ] && echo 'crear' || echo 'ya presente')"
echo "manifiesto: $MANIFEST"
if [ "$DRY_RUN" = 1 ]; then
    echo "modo: simulación (no se escribe nada)"
    exit 0
fi

# Phase B: write only what is missing; undo this run's creations on failure ------------------
CREATED=()
STAGE=
COMMITTED=0
cleanup() {
    local rc=$? i p
    if [ "$COMMITTED" != 1 ] && [ ${#CREATED[@]} -gt 0 ]; then
        echo "REVERSIÓN: se eliminan las ${#CREATED[@]} entradas creadas por esta ejecución" >&2
        for (( i=${#CREATED[@]}-1; i>=0; i-- )); do
            p="${CREATED[$i]}"
            if [ -L "$p" ] || [ -f "$p" ]; then rm -f -- "$p"; elif [ -d "$p" ]; then rmdir -- "$p"; fi
            echo "  revertido: $p" >&2
        done
    fi
    [ -n "$STAGE" ] && [ -d "$STAGE" ] && rm -rf -- "$STAGE"
    exit "$rc"
}
trap cleanup EXIT
trap 'exit 130' INT TERM

STAGE="$(mktemp -d "$ALLOWED_ROOT/.bundle-xcb-cursor.XXXXXX")"
for x in "${DIRS_TO_CREATE[@]+"${DIRS_TO_CREATE[@]}"}"; do
    mkdir -m 0755 -- "$x"
    CREATED+=("$x")
done
install_file() {   # $1 source, $2 rel, $3 sha256
    local staged="$STAGE/$(basename -- "$2")"
    install -m 0644 -p -- "$1" "$staged"
    [ "$(sha "$staged")" = "$3" ] || die "la copia preparada de $1 no coincide"
    ln -T -- "$staged" "$DEST/$2"      # fails if the entry appeared meanwhile
    CREATED+=("$DEST/$2")
}
[ "$LIB_STATE" = absent ] && install_file "$SRC_LIB" "$REL_LIB" "$LIB_SHA256"
[ "$LICENSE_STATE" = absent ] && install_file "$SRC_LICENSE" "$REL_LICENSE" "$LICENSE_SHA256"
if [ "$LINK_STATE" = absent ]; then
    ln -s -T -- "$LINK_TARGET" "$DEST/$REL_LINK"
    CREATED+=("$DEST/$REL_LINK")
fi

# Manifest: written in the staging directory, then hard-linked into place
SELF_SHA="$(sha "$(readlink -f -- "$0")")"
env M_SELF="$SELF_SHA" M_DATE="$(date -u +%Y-%m-%dT%H:%M:%SZ)" M_OS="$OS_LINE" M_PKG="$PKG" \
    M_VERSION="$PKG_VERSION" M_ARCH="$PKG_ARCH" M_SOURCE="$PKG_SOURCE" M_SONAME="$SONAME" \
    M_NEEDED="$NEEDED" M_GLIBC="$GLIBC_MAX" M_DEST="$DEST" \
    M_LIB="$REL_LIB|$SRC_LIB|$LIB_SHA256|$LIB_STATE" M_LICENSE="$REL_LICENSE|$SRC_LICENSE|$LICENSE_SHA256|$LICENSE_STATE" \
    M_LINK="$REL_LINK|$SRC_LINK|$LINK_TARGET|$LINK_STATE" \
    python3 -I -B -c '
import json, os, sys
e = os.environ
state = {"absent": "instalada", "present": "ya presente"}
def entry(var, kind):
    rel, src, value, st = e[var].split("|")
    d = {"path": rel, "kind": kind, "source": src, "state": state[st]}
    d.update({"sha256": value, "mode": "0644"} if kind == "file" else {"target": value})
    return d
data = {
    "stage": "6C.2", "script_sha256": e["M_SELF"], "date_utc": e["M_DATE"], "os": e["M_OS"],
    "package": {"name": e["M_PKG"], "version": e["M_VERSION"], "architecture": e["M_ARCH"],
                "source": e["M_SOURCE"], "dpkg_verify": "sin cambios"},
    "elf": {"soname": e["M_SONAME"], "needed": e["M_NEEDED"].split(), "glibc_max": e["M_GLIBC"], "runpath": None},
    "dest": e["M_DEST"],
    "created_directories": sys.argv[2:],
    "entries": [entry("M_LIB", "file"), entry("M_LINK", "symlink"), entry("M_LICENSE", "file")],
}
with open(sys.argv[1], "x", encoding="utf-8") as f:
    json.dump(data, f, indent=1, ensure_ascii=False)
    f.write("\n")
' "$STAGE/manifest.json" "${DIRS_TO_CREATE[@]+"${DIRS_TO_CREATE[@]}"}"
ln -T -- "$STAGE/manifest.json" "$MANIFEST"
CREATED+=("$MANIFEST")

COMMITTED=1
echo "resultado: ${#CREATED[@]} entradas creadas (incluido el manifiesto); idempotente si se repite"
