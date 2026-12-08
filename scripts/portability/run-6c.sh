#!/bin/bash
# Stage 6C test launcher (functional tests). Not a replacement for AppRun.
#
# Starts dist/install-mm-6c from a clean environment (env -i) with an isolated
# XDG profile under dist/test-6c. Same rules as run-6b.sh: no library or
# plugin search variables, MM_DESKTOP_ID=mergin_maps, DBUS_SYSTEM_BUS_ADDRESS
# never set here (only passed through when the caller defines it), umask 077,
# and in --real-browser mode a short private TMPDIR (F9b).
#
#   run-6c.sh [--trace] [--no-gfx-env] [--platform=P] [MODE]
#
# Modes (profile):
#   (none)                profile-6c; DBUS_SYSTEM_BUS_ADDRESS passed through
#                         only if already set by the caller
#   --no-system-bus-env   profile-6c-nobus; the variable is never passed
#   --real-browser        profile-6c-browser: never had the link probe, so links
#                         open the real browser; refused together with --trace.
#                         TMPDIR is a short private directory (mktemp, 0700)
#                         under XDG_RUNTIME_DIR or /tmp (Unix socket paths are
#                         limited to 107 bytes); it is not removed on exit.
#   Two different modes (or two different --platform values) are refused with
#   exit status 2 before anything is created; repeating the same one is fine.
#
# Graphics platform (QT_QPA_PLATFORM), in order of precedence:
#   --platform=xcb               QT_QPA_PLATFORM=xcb (X11, or XWayland in a
#                                Wayland session); replaces the caller's value
#   --platform=wayland           QT_QPA_PLATFORM=wayland (native Wayland only);
#                                replaces the caller's value
#   --platform=wayland-fallback  QT_QPA_PLATFORM="wayland;xcb" (experimental:
#                                Qt tries wayland first, then xcb); replaces
#                                the caller's value
#   --platform=auto (default)    the caller's QT_QPA_PLATFORM if defined;
#                                otherwise none, and Qt chooses from the
#                                session (XDG_SESSION_TYPE, WAYLAND_DISPLAY)
#
# Graphics variables kept from the old AppRun:
#   QSG_RHI_BACKEND=opengl and QT_XCB_GL_INTEGRATION=xcb_glx are set unless
#   --no-gfx-env is given (A/B test: then neither is set nor passed through).
#   QT_AUDIO_BACKEND=pulseaudio is always set (audio is out of scope here).
#
# Passed through from the caller when defined (none is a search variable):
#   locale: LANG LANGUAGE LC_ALL LC_MESSAGES LC_NUMERIC LC_TIME
#   session: DISPLAY XAUTHORITY WAYLAND_DISPLAY XDG_RUNTIME_DIR
#            DBUS_SESSION_BUS_ADDRESS XDG_SESSION_TYPE XDG_CURRENT_DESKTOP
#   input: QT_IM_MODULE
#   scaling and cursor: QT_SCALE_FACTOR QT_SCREEN_SCALE_FACTORS
#            QT_ENABLE_HIGHDPI_SCALING QT_SCALE_FACTOR_ROUNDING_POLICY
#            XCURSOR_THEME XCURSOR_SIZE
#
#   --trace               QT_DEBUG_PLUGINS, QML_IMPORT_TRACE, QSG_INFO,
#                         LD_DEBUG=libs, and logging for the platform plugin
#                         (qt.qpa.plugin, qt.qpa.wayland, qt.qpa.gl), the RHI
#                         backend (qt.rhi.general), positioning and Bluetooth
set -euo pipefail
umask 077

PROJECT="$(cd "$(dirname "$(readlink -f "$0")")/../.." && pwd -P)"
T="$PROJECT/dist/test-6c"
ROOT="$PROJECT/dist/install-mm-6c"

MODE=default
TRACE=0
GFX_ENV=1
PLATFORM=auto
MODE_ARG=
PLATFORM_ARG=
# One mode and one platform per run: repeating the same one is accepted, two
# different ones are refused (exit 2) instead of the last one silently winning.
set_mode() {
    if [ -n "$MODE_ARG" ] && [ "$MODE" != "$1" ]; then
        echo "Modos incompatibles: $MODE_ARG y $2 (elija uno)" >&2
        exit 2
    fi
    MODE="$1"; MODE_ARG="$2"
}
set_platform() {
    if [ -n "$PLATFORM_ARG" ] && [ "$PLATFORM" != "$1" ]; then
        echo "Plataformas incompatibles: $PLATFORM_ARG y $2 (elija una)" >&2
        exit 2
    fi
    PLATFORM="$1"; PLATFORM_ARG="$2"
}
for arg in "$@"; do
    case "$arg" in
        --trace) TRACE=1 ;;
        --no-gfx-env) GFX_ENV=0 ;;
        --no-system-bus-env) set_mode nobus "$arg" ;;
        --real-browser) set_mode browser "$arg" ;;
        --platform=auto|--platform=xcb|--platform=wayland|--platform=wayland-fallback) set_platform "${arg#--platform=}" "$arg" ;;
        *) echo "Argumento no reconocido: $arg" >&2; exit 2 ;;
    esac
done

case "$MODE" in
    default) PROFILE="$T/profile-6c" ;;
    nobus)   PROFILE="$T/profile-6c-nobus" ;;
    browser) PROFILE="$T/profile-6c-browser" ;;
esac
[ -x "$ROOT/bin/MerginMaps" ] || { echo "No existe $ROOT/bin/MerginMaps" >&2; exit 1; }

PROBE_NAME=mm-6c-probe.desktop
if [ "$MODE" = browser ]; then
    if [ "$TRACE" = 1 ]; then
        echo "--real-browser no admite --trace (no se transmiten variables de depuración al navegador)" >&2
        exit 2
    fi
    if [ -e "$PROFILE/data/applications/$PROBE_NAME" ] || \
       grep -qs -E 'mm-6[ac]-probe' "$PROFILE/config/mimeapps.list"; then
        echo "El perfil $PROFILE tiene la sonda registrada; no se usa para la prueba con navegador real" >&2
        exit 1
    fi
fi

mkdir -p "$PROFILE"/{data,config,cache,state,tmp,projects} "$T/logs"
chmod 0700 "$T" "$PROFILE" "$T/logs"

# Link probe (same behaviour as in 6A/6B), never registered in the browser profile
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
    for v in LD_LIBRARY_PATH LD_PRELOAD QT_PLUGIN_PATH QML_IMPORT_PATH QML2_IMPORT_PATH QT_QPA_PLATFORM_PLUGIN_PATH \
             DBUS_SYSTEM_BUS_ADDRESS QT_QPA_PLATFORM QSG_RHI_BACKEND QT_XCB_GL_INTEGRATION; do
        if [ -n "${!v+x}" ]; then echo "$v=PRESENTE"; else echo "$v=ausente"; fi
    done
    echo "nombres LD_*/QT_*/QML*: $(env | cut -d= -f1 | grep -E '^(LD_|QT_|QML)' | sort | tr '\n' ' ')"
} > "$out"
EOF
        chmod 0700 "$PROBE"
    fi
    DESKTOP="$PROFILE/data/applications/$PROBE_NAME"
    if [ ! -e "$DESKTOP" ]; then
        mkdir -p "$PROFILE/data/applications"
        cat > "$DESKTOP" <<EOF
[Desktop Entry]
Type=Application
Name=Mergin Maps 6C probe
Exec="$PROBE" %u
NoDisplay=true
MimeType=x-scheme-handler/http;x-scheme-handler/https;
EOF
    fi
    if [ ! -e "$PROFILE/config/mimeapps.list" ]; then
        cat > "$PROFILE/config/mimeapps.list" <<EOF
[Default Applications]
x-scheme-handler/http=$PROBE_NAME
x-scheme-handler/https=$PROBE_NAME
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
        # Check the length before creating anything ("/mm6c." + 8 = 14 bytes)
        [ $(( $(nbytes "$base") + 14 )) -le "$MAX_TMP_BYTES" ] || continue
        TMP_DIR="$(mktemp -d "$base/mm6c.XXXXXXXX")" || { TMP_DIR=; continue; }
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
    QT_AUDIO_BACKEND=pulseaudio
)
for v in LANGUAGE LC_ALL LC_MESSAGES LC_NUMERIC LC_TIME DISPLAY XAUTHORITY WAYLAND_DISPLAY \
         XDG_RUNTIME_DIR DBUS_SESSION_BUS_ADDRESS XDG_SESSION_TYPE XDG_CURRENT_DESKTOP QT_IM_MODULE \
         QT_SCALE_FACTOR QT_SCREEN_SCALE_FACTORS QT_ENABLE_HIGHDPI_SCALING QT_SCALE_FACTOR_ROUNDING_POLICY \
         XCURSOR_THEME XCURSOR_SIZE; do
    [ -n "${!v:-}" ] && ENV+=("$v=${!v}")
done
# Legitimate host configuration only; never invented here
if [ "$MODE" = default ] || [ "$MODE" = browser ]; then
    [ -n "${DBUS_SYSTEM_BUS_ADDRESS:-}" ] && ENV+=("DBUS_SYSTEM_BUS_ADDRESS=$DBUS_SYSTEM_BUS_ADDRESS")
fi

# Graphics platform
QPA_SOURCE=ninguna
case "$PLATFORM" in
    auto)
        if [ -n "${QT_QPA_PLATFORM:-}" ]; then
            ENV+=("QT_QPA_PLATFORM=$QT_QPA_PLATFORM"); QPA_SOURCE="usuario ($QT_QPA_PLATFORM)"
        fi ;;
    xcb)              ENV+=(QT_QPA_PLATFORM=xcb);            QPA_SOURCE="modo xcb" ;;
    wayland)          ENV+=(QT_QPA_PLATFORM=wayland);        QPA_SOURCE="modo wayland" ;;
    wayland-fallback) ENV+=("QT_QPA_PLATFORM=wayland;xcb");  QPA_SOURCE="modo wayland-fallback (wayland;xcb)" ;;
esac
if [ "$PLATFORM" != auto ] && [ -n "${QT_QPA_PLATFORM:-}" ]; then
    echo "Aviso: QT_QPA_PLATFORM del usuario ($QT_QPA_PLATFORM) sustituida por --platform=$PLATFORM" >&2
fi
if [ "$GFX_ENV" = 1 ]; then
    ENV+=(QSG_RHI_BACKEND=opengl QT_XCB_GL_INTEGRATION=xcb_glx)
fi

if [ "$TRACE" = 1 ]; then
    ENV+=(
        QT_DEBUG_PLUGINS=1
        QML_IMPORT_TRACE=1
        QSG_INFO=1
        "QT_LOGGING_RULES=qt.qpa.plugin=true;qt.qpa.wayland=true;qt.qpa.gl=true;qt.rhi.general=true;qt.positioning.*=true;qt.bluetooth*=true"
        LD_DEBUG=libs
        LD_DEBUG_OUTPUT="$T/logs/ld-$MODE-$PLATFORM-$STAMP"
    )
fi

TAG="$MODE-$PLATFORM$([ "$GFX_ENV" = 0 ] && echo -nogfx || true)"
LOG="$T/logs/app-$TAG-$STAMP.log"
SYSBUS=no; for e in "${ENV[@]}"; do [[ "$e" == DBUS_SYSTEM_BUS_ADDRESS=* ]] && SYSBUS=yes; done
echo "modo=$MODE plataforma=$PLATFORM QT_QPA_PLATFORM=$QPA_SOURCE variables-gráficas=$([ "$GFX_ENV" = 1 ] && echo sí || echo no)" \
     "sesión=${XDG_SESSION_TYPE:-?} WAYLAND_DISPLAY=$([ -n "${WAYLAND_DISPLAY:-}" ] && echo sí || echo no)" \
     "DBUS_SYSTEM_BUS_ADDRESS=$SYSBUS trazas=$TRACE" | tee "$LOG"
echo "raíz=$ROOT perfil=$PROFILE log=$LOG"
cd "$PROFILE"
env -i "${ENV[@]}" "$ROOT/bin/MerginMaps" 2>&1 | tee -a "$LOG"
