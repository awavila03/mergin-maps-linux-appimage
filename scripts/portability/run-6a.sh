#!/bin/bash
# Stage 6A test launcher (block B). Not a replacement for AppRun.
#
# Starts Mergin Maps from a clean environment (env -i) with an isolated XDG
# profile under dist/test-6a, so nothing is inherited from the session and
# nothing is written to the personal profile.
#
#   run-6a.sh [--trace] [MODE]
#
# Modes:
#   (none)               experimental copy dist/install-mm-6a, no library or
#                        plugin search variables (the test itself)
#   --baseline           reference dist/install-mm with the search variables
#                        of the current AppRun (functional reference)
#   --negative-original  reference dist/install-mm without search variables
#                        (control N1: expected to fail or load host Qt)
#
#   --trace              adds QT_DEBUG_PLUGINS, QML_IMPORT_TRACE, QSG_INFO and
#                        LD_DEBUG=libs (written to the logs directory)
#
# Kept from the session: HOME, USER, LOGNAME, LANG/LC_*, DISPLAY, XAUTHORITY,
# WAYLAND_DISPLAY, XDG_RUNTIME_DIR, DBUS_SESSION_BUS_ADDRESS,
# XDG_SESSION_TYPE, XDG_CURRENT_DESKTOP, QT_IM_MODULE.
# DBUS_SYSTEM_BUS_ADDRESS keeps a value that already exists, otherwise the
# temporary fix (stage 4.6) is used until stage 6B.
set -euo pipefail
umask 077

PROJECT="$(cd "$(dirname "$(readlink -f "$0")")/../.." && pwd -P)"
COPY="$PROJECT/dist/install-mm-6a"
REF="$PROJECT/dist/install-mm"
T="$PROJECT/dist/test-6a"

MODE=copy
TRACE=0
for arg in "$@"; do
    case "$arg" in
        --trace) TRACE=1 ;;
        --baseline) MODE=baseline ;;
        --negative-original) MODE=negative ;;
        *) echo "Argumento no reconocido: $arg" >&2; exit 2 ;;
    esac
done

case "$MODE" in
    copy)     ROOT="$COPY"; PROFILE="$T/profile-6a" ;;
    baseline) ROOT="$REF";  PROFILE="$T/profile-baseline" ;;
    negative) ROOT="$REF";  PROFILE="$T/profile-negative" ;;
esac
[ -x "$ROOT/bin/MerginMaps" ] || { echo "No existe $ROOT/bin/MerginMaps" >&2; exit 1; }

# Isolated profile (0700 directories thanks to umask 077)
mkdir -p "$PROFILE"/{data,config,cache,state,tmp,projects} "$T/logs" "$T/probe"
chmod 0700 "$T" "$PROFILE" "$T/logs" "$T/probe"

# Browser probe: an https/http handler that only records which library and
# plugin search variables it inherited (names and presence, never the URL
# path or other values). Registered only inside the isolated profile.
PROBE="$T/probe/probe-env.sh"
if [ ! -e "$PROBE" ]; then
    cat > "$PROBE" <<'EOF'
#!/bin/bash
umask 077
out="$(dirname "$0")/../logs/probe-env-$(date +%Y%m%d-%H%M%S).txt"
{
    echo "url_scheme_host=$(printf '%s' "${1:-}" | sed -E 's#^([a-z]+://[^/]*).*#\1#')"
    for v in LD_LIBRARY_PATH LD_PRELOAD QT_PLUGIN_PATH QML_IMPORT_PATH QML2_IMPORT_PATH QT_QPA_PLATFORM_PLUGIN_PATH; do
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
Name=Mergin Maps 6A probe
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
    TMPDIR="$PROFILE/tmp"
    MM_DESKTOP_ID=mergin_maps
    MM_PROJECTS_DIR="$PROFILE/projects"
    DBUS_SYSTEM_BUS_ADDRESS="${DBUS_SYSTEM_BUS_ADDRESS:-unix:path=/run/dbus/system_bus_socket}"
    # Same graphics and audio selection as the current reference (not search variables)
    QSG_RHI_BACKEND=opengl
    QT_XCB_GL_INTEGRATION=xcb_glx
    QT_AUDIO_BACKEND=pulseaudio
)
for v in LC_ALL LC_MESSAGES LC_NUMERIC LC_TIME DISPLAY XAUTHORITY WAYLAND_DISPLAY \
         XDG_RUNTIME_DIR DBUS_SESSION_BUS_ADDRESS XDG_SESSION_TYPE XDG_CURRENT_DESKTOP QT_IM_MODULE; do
    [ -n "${!v:-}" ] && ENV+=("$v=${!v}")
done

if [ "$MODE" = baseline ]; then
    ENV+=(
        LD_LIBRARY_PATH="$ROOT/lib64"
        QGIS_PREFIX_PATH="$ROOT"
        QML_IMPORT_PATH="$ROOT/qml"
        QML2_IMPORT_PATH="$ROOT/qml"
        QT_PLUGIN_PATH="$ROOT/bin"
    )
fi

if [ "$TRACE" = 1 ]; then
    ENV+=(
        QT_DEBUG_PLUGINS=1
        QML_IMPORT_TRACE=1
        QSG_INFO=1
        LD_DEBUG=libs
        LD_DEBUG_OUTPUT="$T/logs/ld-$MODE-$STAMP"
    )
fi

LOG="$T/logs/app-$MODE-$STAMP.log"
echo "modo=$MODE raíz=$ROOT perfil=$PROFILE"
echo "log=$LOG"
cd "$PROFILE"
env -i "${ENV[@]}" "$ROOT/bin/MerginMaps" 2>&1 | tee "$LOG"
