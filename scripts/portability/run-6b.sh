#!/bin/bash
# Stage 6B test launcher (block B). Not a replacement for AppRun.
#
# Starts Mergin Maps from a clean environment (env -i) with an isolated XDG
# profile under dist/test-6b. dist/install-mm-6b uses the host libdbus-1 and
# libsystemd; DBUS_SYSTEM_BUS_ADDRESS is never set here, only passed through
# when the calling environment already defines it.
#
#   run-6b.sh [--trace] [MODE]
#
# Modes:
#   (none)                dist/install-mm-6b, profile-6b; DBUS_SYSTEM_BUS_ADDRESS
#                         passed through only if already set by the caller
#   --no-system-bus-env   dist/install-mm-6b, profile-6b-nobus; the variable is
#                         never passed, even if the caller defines it
#   --control-6a-no-bus   dist/install-mm-6a (bundled libdbus), profile-control,
#                         without the variable (control N3: no GeoClue client)
#   --real-browser        dist/install-mm-6b, profile-browser: a profile that
#                         never had the MIME probe, so links open the real
#                         browser; refused together with --trace. TMPDIR is a
#                         short private directory (mktemp, 0700) under
#                         XDG_RUNTIME_DIR or /tmp, because the browser inherits
#                         it and Unix socket paths are limited to 107 bytes.
#                         It is not removed on exit (the browser may still use it).
#
#   --trace               QT_DEBUG_PLUGINS, QML_IMPORT_TRACE, QSG_INFO,
#                         LD_DEBUG=libs and qt.positioning / qt.bluetooth logging
set -euo pipefail
umask 077

PROJECT="$(cd "$(dirname "$(readlink -f "$0")")/../.." && pwd -P)"
T="$PROJECT/dist/test-6b"

MODE=default
TRACE=0
for arg in "$@"; do
    case "$arg" in
        --trace) TRACE=1 ;;
        --no-system-bus-env) MODE=nobus ;;
        --control-6a-no-bus) MODE=control ;;
        --real-browser) MODE=browser ;;
        *) echo "Argumento no reconocido: $arg" >&2; exit 2 ;;
    esac
done

case "$MODE" in
    default) ROOT="$PROJECT/dist/install-mm-6b"; PROFILE="$T/profile-6b" ;;
    nobus)   ROOT="$PROJECT/dist/install-mm-6b"; PROFILE="$T/profile-6b-nobus" ;;
    control) ROOT="$PROJECT/dist/install-mm-6a"; PROFILE="$T/profile-control" ;;
    browser) ROOT="$PROJECT/dist/install-mm-6b"; PROFILE="$T/profile-browser" ;;
esac
[ -x "$ROOT/bin/MerginMaps" ] || { echo "No existe $ROOT/bin/MerginMaps" >&2; exit 1; }

if [ "$MODE" = browser ]; then
    if [ "$TRACE" = 1 ]; then
        echo "--real-browser no admite --trace (no se transmiten variables de depuración al navegador)" >&2
        exit 2
    fi
    if [ -e "$PROFILE/data/applications/mm-6a-probe.desktop" ] || \
       grep -qs 'mm-6a-probe' "$PROFILE/config/mimeapps.list"; then
        echo "El perfil $PROFILE tiene la sonda registrada; no se usa para la prueba con navegador real" >&2
        exit 1
    fi
fi

mkdir -p "$PROFILE"/{data,config,cache,state,tmp,projects} "$T/logs"
chmod 0700 "$T" "$PROFILE" "$T/logs"

# Browser probe (same behaviour as in 6A), never registered in profile-browser
if [ "$MODE" != browser ]; then
    mkdir -p "$T/probe"; chmod 0700 "$T/probe"
    PROBE="$T/probe/probe-env.sh"
    if [ ! -e "$PROBE" ]; then
        cat > "$PROBE" <<'EOF'
#!/bin/bash
umask 077
out="$(dirname "$0")/../logs/probe-env-$(date +%Y%m%d-%H%M%S).txt"
{
    echo "url_scheme_host=$(printf '%s' "${1:-}" | sed -E 's#^([a-z]+://[^/]*).*#\1#')"
    for v in LD_LIBRARY_PATH LD_PRELOAD QT_PLUGIN_PATH QML_IMPORT_PATH QML2_IMPORT_PATH QT_QPA_PLATFORM_PLUGIN_PATH DBUS_SYSTEM_BUS_ADDRESS; do
        if [ -n "${!v+x}" ]; then echo "$v=PRESENTE"; else echo "$v=ausente"; fi
    done
    echo "nombres LD_*/QT_*/QML*: $(env | cut -d= -f1 | grep -E '^(LD_|QT_|QML)' | sort | tr '\n' ' ')"
} > "$out"
EOF
        chmod 0700 "$PROBE"
    fi
    DESKTOP="$PROFILE/data/applications/mm-6a-probe.desktop"
    if [ ! -e "$DESKTOP" ]; then
        mkdir -p "$PROFILE/data/applications"
        cat > "$DESKTOP" <<EOF
[Desktop Entry]
Type=Application
Name=Mergin Maps 6B probe
Exec="$PROBE" %u
NoDisplay=true
MimeType=x-scheme-handler/http;x-scheme-handler/https;
EOF
    fi
    if [ ! -e "$PROFILE/config/mimeapps.list" ]; then
        cat > "$PROFILE/config/mimeapps.list" <<EOF
[Default Applications]
x-scheme-handler/http=mm-6a-probe.desktop
x-scheme-handler/https=mm-6a-probe.desktop
EOF
    fi
fi

# TMPDIR: the profile directory, except in browser mode. Chrome creates
# $TMPDIR/com.google.Chrome.XXXXXX/SingletonSocket (42 bytes added) and
# sun_path holds 107 bytes, so TMPDIR is kept within 60 bytes there.
TMP_DIR="$PROFILE/tmp"
if [ "$MODE" = browser ]; then
    MAX_TMP_BYTES=60
    nbytes() { printf '%s' "$1" | wc -c; }
    TMP_DIR=
    for base in "${XDG_RUNTIME_DIR:-}" /tmp; do
        [ -n "$base" ] && [ "${base#/}" != "$base" ] && [ -d "$base" ] && [ ! -L "$base" ] || continue
        if [ "$base" != /tmp ]; then
            # XDG_RUNTIME_DIR must belong to the user and be private
            [ -O "$base" ] && [ "$(stat -c %a "$base")" = 700 ] || continue
        fi
        # Check the length before creating anything ("/mm6b." + 8 = 14 bytes)
        [ $(( $(nbytes "$base") + 14 )) -le "$MAX_TMP_BYTES" ] || continue
        TMP_DIR="$(mktemp -d "$base/mm6b.XXXXXXXX")" || { TMP_DIR=; continue; }
        break
    done
    [ -n "$TMP_DIR" ] || { echo "No se pudo crear un TMPDIR corto (<= $MAX_TMP_BYTES bytes) en XDG_RUNTIME_DIR ni en /tmp" >&2; exit 1; }
    [ "$(stat -c '%a %u' "$TMP_DIR")" = "700 $(id -u)" ] || { echo "Permisos inesperados en $TMP_DIR" >&2; exit 1; }
    echo "TMPDIR (modo navegador): $TMP_DIR ($(nbytes "$TMP_DIR") bytes); no se elimina al salir"
fi

STAMP="$(date +%Y%m%d-%H%M%S)"
ENV=(
    HOME="$HOME" USER="${USER:-}" LOGNAME="${LOGNAME:-}"
    PATH=/usr/local/bin:/usr/bin:/bin
    LANG="${LANG:-C.UTF-8}"
    XDG_DATA_HOME="$PROFILE/data"
    XDG_CONFIG_HOME="$PROFILE/config"
    XDG_CACHE_HOME="$PROFILE/cache"
    XDG_STATE_HOME="$PROFILE/state"
    XDG_DATA_DIRS="${XDG_DATA_DIRS:-/usr/local/share:/usr/share}"
    XDG_CONFIG_DIRS="${XDG_CONFIG_DIRS:-/etc/xdg}"
    TMPDIR="$TMP_DIR"
    MM_DESKTOP_ID=mergin_maps
    MM_PROJECTS_DIR="$PROFILE/projects"
    # Same graphics and audio selection as 6A (not search variables)
    QSG_RHI_BACKEND=opengl
    QT_XCB_GL_INTEGRATION=xcb_glx
    QT_AUDIO_BACKEND=pulseaudio
)
for v in LC_ALL LC_MESSAGES LC_NUMERIC LC_TIME DISPLAY XAUTHORITY WAYLAND_DISPLAY \
         XDG_RUNTIME_DIR DBUS_SESSION_BUS_ADDRESS XDG_SESSION_TYPE XDG_CURRENT_DESKTOP QT_IM_MODULE; do
    [ -n "${!v:-}" ] && ENV+=("$v=${!v}")
done
# Legitimate host configuration only; never invented here
if [ "$MODE" = default ] || [ "$MODE" = browser ]; then
    [ -n "${DBUS_SYSTEM_BUS_ADDRESS:-}" ] && ENV+=("DBUS_SYSTEM_BUS_ADDRESS=$DBUS_SYSTEM_BUS_ADDRESS")
fi

if [ "$TRACE" = 1 ]; then
    ENV+=(
        QT_DEBUG_PLUGINS=1
        QML_IMPORT_TRACE=1
        QSG_INFO=1
        "QT_LOGGING_RULES=qt.positioning.*=true;qt.bluetooth*=true"
        LD_DEBUG=libs
        LD_DEBUG_OUTPUT="$T/logs/ld-$MODE-$STAMP"
    )
fi

LOG="$T/logs/app-$MODE-$STAMP.log"
SYSBUS=no; for e in "${ENV[@]}"; do [[ "$e" == DBUS_SYSTEM_BUS_ADDRESS=* ]] && SYSBUS=yes; done
echo "modo=$MODE raíz=$ROOT perfil=$PROFILE DBUS_SYSTEM_BUS_ADDRESS=$SYSBUS trazas=$TRACE"
echo "log=$LOG"
cd "$PROFILE"
env -i "${ENV[@]}" "$ROOT/bin/MerginMaps" 2>&1 | tee "$LOG"
