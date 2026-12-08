#!/bin/bash
# Stage 6D.4 test launcher (audio). Not a replacement for AppRun.
#
# Starts dist/install-mm-6c (read only) from a clean environment (env -i)
# with an isolated XDG profile under dist/test-6d4, and sets only the audio
# variables of the chosen variant. Based on run-6c.sh (6C): same environment
# rules, same argument protections, same link probe; no real-browser mode,
# so links always reach the probe and never a browser.
#
#   run-6d.sh --audio=VARIANT [--omit=spa|mod|conf] [--profile=NAME]
#             [--platform=P] [--no-gfx-env] [--trace] [--dry-run]
#
# Audio variants (exactly one, required):
#   --audio=pulseaudio      A  QT_AUDIO_BACKEND=pulseaudio (current setting)
#   --audio=auto            B  QT_AUDIO_BACKEND not set: Qt chooses
#   --audio=pipewire        C  QT_AUDIO_BACKEND=pipewire, paths not corrected
#   --audio=pipewire-fixed  D-a QT_AUDIO_BACKEND=pipewire plus
#                              SPA_PLUGIN_DIR=<tree>/lib64/spa-0.2
#                              PIPEWIRE_MODULE_DIR=<tree>/lib64/pipewire-0.3
#                              PIPEWIRE_CONFIG_DIR=dist/test-6d4/pw-config
#                              (client.conf from vcpkg, SHA-256 checked here)
#   --omit=spa|mod|conf     only with pipewire-fixed: leave out one of the
#                           three path variables (ablation)
#
# Audio variables are never passed through from the caller (env -i); the
# names of those found in the caller's environment are reported.
# Diagnostics, set in every variant and inherited by child processes:
#   QT_LOGGING_RULES=qt.multimedia.*=true, PIPEWIRE_DEBUG=3, PULSE_LOG=3.
#
#   --profile=NAME   profile dist/test-6d4/profile-NAME (default: audio);
#                    NAME: lowercase letters, digits and '-'. The profile
#                    must be a real directory inside dist/test-6d4.
#   --platform=auto|xcb|wayland|wayland-fallback   as in run-6c.sh
#   --no-gfx-env     QSG_RHI_BACKEND and QT_XCB_GL_INTEGRATION not set
#   --trace          as in run-6c.sh (plugins, QML imports, RHI, LD_DEBUG)
#   --dry-run        validate and print the environment; create nothing and
#                    do not start the application
#
# Every argument is validated before anything is created. Two different
# values of --audio, --omit, --profile or --platform are refused (exit 2);
# repeating the same one is accepted.
#
# Passed through from the caller when defined (as in run-6c.sh):
#   locale: LANG LANGUAGE LC_ALL LC_MESSAGES LC_NUMERIC LC_TIME
#   session: DISPLAY XAUTHORITY WAYLAND_DISPLAY XDG_RUNTIME_DIR
#            DBUS_SESSION_BUS_ADDRESS XDG_SESSION_TYPE XDG_CURRENT_DESKTOP
#            DBUS_SYSTEM_BUS_ADDRESS (never invented)
#   input: QT_IM_MODULE
#   scaling and cursor: QT_SCALE_FACTOR QT_SCREEN_SCALE_FACTORS
#            QT_ENABLE_HIGHDPI_SCALING QT_SCALE_FACTOR_ROUNDING_POLICY
#            XCURSOR_THEME XCURSOR_SIZE
set -euo pipefail
umask 077

PROJECT="$(cd "$(dirname "$(readlink -f "$0")")/../.." && pwd -P)"
T="$PROJECT/dist/test-6d4"
ROOT="$PROJECT/dist/install-mm-6c"
PW_CONFIG="$T/pw-config"
readonly CLIENT_CONF_SHA256=839ce6dcb99257bd110536b537bcb7d2d672a3d89a8c729408516d5a10d6807b

AUDIO= AUDIO_ARG=
OMIT= OMIT_ARG=
PROFILE_NAME=audio PROFILE_NAME_ARG=
PLATFORM=auto PLATFORM_ARG=
TRACE=0
GFX_ENV=1
DRY_RUN=0
# One value per option: the same one repeated is accepted, two different
# ones are refused (exit 2) instead of the last one silently winning.
set_once() {   # $1 variable, $2 value, $3 argument as given
    local cur="$1" prev_arg="${1}_ARG"
    if [ -n "${!prev_arg}" ] && [ "${!cur}" != "$2" ]; then
        echo "Argumentos incompatibles: ${!prev_arg} y $3 (elija uno)" >&2
        exit 2
    fi
    printf -v "$cur" '%s' "$2"; printf -v "$prev_arg" '%s' "$3"
}
for arg in "$@"; do
    case "$arg" in
        --audio=pulseaudio|--audio=auto|--audio=pipewire|--audio=pipewire-fixed) set_once AUDIO "${arg#--audio=}" "$arg" ;;
        --omit=spa|--omit=mod|--omit=conf) set_once OMIT "${arg#--omit=}" "$arg" ;;
        --profile=*) set_once PROFILE_NAME "${arg#--profile=}" "$arg" ;;
        --platform=auto|--platform=xcb|--platform=wayland|--platform=wayland-fallback) set_once PLATFORM "${arg#--platform=}" "$arg" ;;
        --trace) TRACE=1 ;;
        --no-gfx-env) GFX_ENV=0 ;;
        --dry-run) DRY_RUN=1 ;;
        *) echo "Argumento no reconocido: $arg" >&2; exit 2 ;;
    esac
done
[ -n "$AUDIO" ] || { echo "Uso: $0 --audio=pulseaudio|auto|pipewire|pipewire-fixed [--omit=spa|mod|conf] [--profile=NOMBRE] [--platform=P] [--no-gfx-env] [--trace] [--dry-run]" >&2; exit 2; }
if [ -n "$OMIT" ] && [ "$AUDIO" != pipewire-fixed ]; then
    echo "$OMIT_ARG solo es válido con --audio=pipewire-fixed" >&2; exit 2
fi
[[ "$PROFILE_NAME" =~ ^[a-z0-9][a-z0-9-]{0,31}$ ]] || { echo "Nombre de perfil no válido: '$PROFILE_NAME' (minúsculas, dígitos y '-', hasta 32)" >&2; exit 2; }

# Paths: real directories (no symlink anywhere) inside the project
real_dir_or_absent() {   # $1 label, $2 path
    if [ -L "$2" ]; then echo "$1 es un enlace simbólico: $2" >&2; exit 1; fi
    if [ -e "$2" ]; then
        [ -d "$2" ] && [ -O "$2" ] || { echo "$1 no es un directorio propio: $2" >&2; exit 1; }
        [ "$(realpath -e -- "$2")" = "$2" ] || { echo "$1 atraviesa un enlace simbólico: $2" >&2; exit 1; }
    fi
}
[ "$(realpath -e -- "$PROJECT/dist")" = "$PROJECT/dist" ] || { echo "dist atraviesa un enlace simbólico" >&2; exit 1; }
PROFILE="$T/profile-$PROFILE_NAME"
real_dir_or_absent "El directorio de pruebas" "$T"
real_dir_or_absent "El perfil" "$PROFILE"
[ -x "$ROOT/bin/MerginMaps" ] && [ ! -L "$ROOT" ] || { echo "No existe $ROOT/bin/MerginMaps" >&2; exit 1; }
PROBE_NAME=mm-6d-probe.desktop
# An existing profile must already send links to the probe (never to a browser)
if [ -e "$PROFILE/config/mimeapps.list" ] && ! grep -qs "^x-scheme-handler/https=$PROBE_NAME\$" "$PROFILE/config/mimeapps.list"; then
    echo "El perfil $PROFILE no tiene la sonda como navegador; no se usa (evita abrir el navegador real)" >&2; exit 1
fi

if [ "$AUDIO" = pipewire-fixed ]; then
    for d in "$ROOT/lib64/spa-0.2" "$ROOT/lib64/pipewire-0.3"; do
        [ -d "$d" ] && [ ! -L "$d" ] || { echo "Falta el directorio $d" >&2; exit 1; }
    done
    if [ "$OMIT" != conf ]; then
        real_dir_or_absent "El directorio de configuración de PipeWire" "$PW_CONFIG"
        CONF="$PW_CONFIG/client.conf"
        [ -f "$CONF" ] && [ ! -L "$CONF" ] || { echo "Falta $CONF (prepárelo antes; ver el manifiesto de 6D.4)" >&2; exit 1; }
        [ "$(sha256sum -- "$CONF" | cut -d' ' -f1)" = "$CLIENT_CONF_SHA256" ] || { echo "SHA-256 de $CONF distinto del fijado" >&2; exit 1; }
    fi
fi

# Environment ---------------------------------------------------------------------------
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
)
for v in LANGUAGE LC_ALL LC_MESSAGES LC_NUMERIC LC_TIME DISPLAY XAUTHORITY WAYLAND_DISPLAY \
         XDG_RUNTIME_DIR DBUS_SESSION_BUS_ADDRESS DBUS_SYSTEM_BUS_ADDRESS XDG_SESSION_TYPE XDG_CURRENT_DESKTOP \
         QT_IM_MODULE QT_SCALE_FACTOR QT_SCREEN_SCALE_FACTORS QT_ENABLE_HIGHDPI_SCALING \
         QT_SCALE_FACTOR_ROUNDING_POLICY XCURSOR_THEME XCURSOR_SIZE; do
    [ -n "${!v:-}" ] && ENV+=("$v=${!v}")
done

# Audio: only the variables of the variant
case "$AUDIO" in
    pulseaudio) ENV+=(QT_AUDIO_BACKEND=pulseaudio) ;;
    auto) ;;
    pipewire) ENV+=(QT_AUDIO_BACKEND=pipewire) ;;
    pipewire-fixed)
        ENV+=(QT_AUDIO_BACKEND=pipewire)
        [ "$OMIT" = spa ]  || ENV+=("SPA_PLUGIN_DIR=$ROOT/lib64/spa-0.2")
        [ "$OMIT" = mod ]  || ENV+=("PIPEWIRE_MODULE_DIR=$ROOT/lib64/pipewire-0.3")
        [ "$OMIT" = conf ] || ENV+=("PIPEWIRE_CONFIG_DIR=$PW_CONFIG") ;;
esac
LOG_RULES="qt.multimedia.*=true"
ENV+=(PIPEWIRE_DEBUG=3 PULSE_LOG=3)
DROPPED="$(env | cut -d= -f1 | grep -E '^(QT_AUDIO_BACKEND|QT_MEDIA_BACKEND|PIPEWIRE_|SPA_|PULSE_|ALSA_|JACK_)' | sort | tr '\n' ' ' || true)"

# Graphics platform (as in run-6c.sh)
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
[ "$GFX_ENV" = 1 ] && ENV+=(QSG_RHI_BACKEND=opengl QT_XCB_GL_INTEGRATION=xcb_glx)

TAG="$AUDIO$([ -n "$OMIT" ] && echo "-sin-$OMIT" || true)-$PLATFORM$([ "$GFX_ENV" = 0 ] && echo -nogfx || true)"
if [ "$TRACE" = 1 ]; then
    LOG_RULES="$LOG_RULES;qt.qpa.plugin=true;qt.qpa.wayland=true;qt.qpa.gl=true;qt.rhi.general=true"
    ENV+=(QT_DEBUG_PLUGINS=1 QML_IMPORT_TRACE=1 QSG_INFO=1 LD_DEBUG=libs LD_DEBUG_OUTPUT="$T/logs/ld-$TAG-$STAMP")
fi
ENV+=("QT_LOGGING_RULES=$LOG_RULES")

AUDIO_VARS="$(printf '%s\n' "${ENV[@]}" | grep -E '^(QT_AUDIO_BACKEND|SPA_PLUGIN_DIR|PIPEWIRE_MODULE_DIR|PIPEWIRE_CONFIG_DIR)=' | tr '\n' ' ' || true)"
HEADER="audio=$AUDIO omitida=${OMIT:-ninguna} variables-audio=[${AUDIO_VARS% }] perfil=profile-$PROFILE_NAME plataforma=$PLATFORM QT_QPA_PLATFORM=$QPA_SOURCE variables-gráficas=$([ "$GFX_ENV" = 1 ] && echo sí || echo no) sesión=${XDG_SESSION_TYPE:-?} trazas=$TRACE descartadas-del-llamador=[${DROPPED% }]"

if [ "$DRY_RUN" = 1 ]; then
    echo "$HEADER"
    echo "simulación: no se crea nada ni se inicia la aplicación; entorno:"
    printf '  %s\n' "${ENV[@]}"
    exit 0
fi

# Creation (only after every check) ---------------------------------------------------
mkdir -p "$PROFILE"/{data,config,cache,state,tmp,projects} "$T/logs" "$T/probe"
chmod 0700 "$T" "$PROFILE" "$T/logs" "$T/probe"

# Link probe: records which audio variables a launched external process inherits
PROBE="$T/probe/probe-env.sh"
if [ ! -e "$PROBE" ]; then
    cat > "$PROBE" <<'EOF'
#!/bin/bash
umask 077
out="$(dirname "$0")/../logs/probe-env-$(date +%Y%m%d-%H%M%S)-$$.txt"
{
    echo "url_scheme_host=$(printf '%s' "${1:-}" | sed -E 's#^([a-z]+://[^/]*).*#\1#')"
    for v in LD_LIBRARY_PATH LD_PRELOAD QT_PLUGIN_PATH QML_IMPORT_PATH QML2_IMPORT_PATH QT_QPA_PLATFORM_PLUGIN_PATH \
             DBUS_SYSTEM_BUS_ADDRESS QT_QPA_PLATFORM QSG_RHI_BACKEND QT_XCB_GL_INTEGRATION; do
        if [ -n "${!v+x}" ]; then echo "$v=PRESENTE"; else echo "$v=ausente"; fi
    done
    echo "variables de audio heredadas:"
    env | grep -E '^(QT_AUDIO_BACKEND|QT_MEDIA_BACKEND|PIPEWIRE_|SPA_|PULSE_|QT_LOGGING_RULES)' | sort | sed 's/^/  /'
    echo "nombres LD_*/QT_*/QML*/PIPEWIRE_*/SPA_*/PULSE_*: $(env | cut -d= -f1 | grep -E '^(LD_|QT_|QML|PIPEWIRE_|SPA_|PULSE_)' | sort | tr '\n' ' ')"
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
Name=Mergin Maps 6D probe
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
grep -qs "x-scheme-handler/https=$PROBE_NAME" "$PROFILE/config/mimeapps.list" \
    || { echo "El perfil no tiene la sonda como navegador; no se inicia (evita abrir el navegador real)" >&2; exit 1; }

LOG="$T/logs/app-$TAG-$STAMP.log"
echo "$HEADER" | tee "$LOG"
echo "raíz=$ROOT perfil=$PROFILE log=$LOG"
cd "$PROFILE"
env -i "${ENV[@]}" "$ROOT/bin/MerginMaps" 2>&1 | tee -a "$LOG"
