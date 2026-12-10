# Estado de la portabilidad Linux (etapas 6A–6D.4 y v0.1.0-alpha)

Base: Mergin Maps Mobile 2026.4.2, upstream e7000722e8402c92a26b6f598b46faaa6c084c3f,
compilado desde el código fuente con Qt 6.10.3 (vcpkg) y los parches 0001–0004.

Todos los árboles experimentales se derivan de `dist/install-mm`, que nunca se modifica.

| Árbol | Derivado de | Cambio | Entradas | ELF |
|---|---|---|---|---|
| `dist/install-mm` | instalación CMake | — (referencia) | 1268 | 314 |
| `dist/install-mm-6a` | install-mm | RUNPATH relativos dentro del árbol y `bin/qt.conf` | 1269 | 314 |
| `dist/install-mm-6b` | install-mm-6a | sin libdbus-1 ni libsystemd (se usan las del anfitrión) | 1263 | 312 |
| `dist/install-mm-6c` | install-mm-6b | más `bin/platforms/libqwayland.so` (plugin Wayland) | 1264 | 313 |

## Etapa 6A: RUNPATH y qt.conf

- Se corrigió el RUNPATH de 78 ELF con patchelf 0.15.5, procedente de la caché de vcpkg.
- Se añadió `bin/qt.conf` (`assets/qt.conf`). La aplicación arranca sin
  `LD_LIBRARY_PATH`, `QT_PLUGIN_PATH` ni `QML*_IMPORT_PATH`.
- Validación funcional en el equipo de desarrollo (Linux Mint, X11):
  - 139 objetos cargados desde la copia y ninguno desde el original;
  - ninguna biblioteca Qt del anfitrión;
  - OpenGL 4.6 con Mesa Intel;
  - sincronización con Mergin Maps CE.
- Scripts: `scripts/portability/{tree-manifest,fix-runpath,check-elf,check-maps}.py` y
  `run-6a.sh`. Datos de prueba en `dist/test-6a`.

## Etapa 6B: libdbus y libsystemd del anfitrión

Estática (bloque A, comprobaciones X1–X7 correctas):

- 312 ELF; solo faltan las 6 entradas excluidas (2 ELF y 4 enlaces simbólicos).
- libdbus: 103 símbolos `LIBDBUS_1_3` presentes en la libdbus 1.14.10 del anfitrión.
- libsystemd: 3 símbolos `LIBSYSTEMD_209` presentes en la libsystemd 255 del anfitrión.
- Relocación completa (`LD_BIND_NOW`) sin errores nuevos.
- Mezcla nueva: la libsystemd del anfitrión usa la liblzma y la libzstd incluidas en el paquete.
  Los símbolos están cubiertos en este anfitrión, pero no es una garantía general.
- Requisitos máximos de los binarios incluidos: GLIBC 2.38, GLIBCXX 3.4.32, CXXABI 1.3.13.
- El anfitrión debe proporcionar `libdbus-1.so.3` y `libsystemd.so.0`. Sin libdbus la
  aplicación no arranca, porque libQt6Gui necesita libQt6DBus.

Funcional (bloque B, ejecutado por el equipo en Linux Mint X11):

- Sin variables de búsqueda de bibliotecas y sin bibliotecas Qt del anfitrión.
- GeoClue funciona sin `DBUS_SYSTEM_BUS_ADDRESS` y respeta la variable cuando viene del entorno.
- Control negativo N3 correcto: 6A sin la variable no crea cliente de GeoClue.
- OpenGL 4.6 con Mesa Intel; captura y sincronización con Mergin Maps CE.
- Enlaces: la sonda funciona. El navegador real abrió el sitio oficial después de la
  corrección de TMPDIR (ver abajo). No se pudo inspeccionar su entorno porque la instancia ya
  estaba cerrada.
- Integridad final: los tres árboles coinciden con sus manifiestos y los seis SHA-256 de
  referencia de los scripts de 6A y de `qt.conf` no cambiaron.

Corrección F9b: Chrome abortaba con "Socket path too long". El TMPDIR del perfil de prueba
dejaba la ruta de su socket en 123 bytes, por encima del límite de 107. En el modo
`--real-browser`, `run-6b.sh` usa ahora un TMPDIR privado y corto creado con `mktemp`
(0700) en `XDG_RUNTIME_DIR`, o en `/tmp` si no es válido; no se borra al salir. Afecta solo
al lanzador experimental: el AppRun definitivo no debe cambiar `TMPDIR` ni las variables `XDG_*`.

## Etapa 6C.1: plugin Wayland

Estática (comprobaciones A1–A11 correctas):

- `libqwayland.so` procede de nuestra compilación de Qt 6.10.3 (paquete vcpkg `qtbase_6.10.3`;
  sha256 `cb0a6701…d2a7`). La regla de instalación de upstream `PATTERN "*d.so" EXCLUDE`, pensada
  para las bibliotecas de depuración de Windows, lo había excluido. No hizo falta recompilar.
- RUNPATH `$ORIGIN:$ORIGIN/../../../lib` → `$ORIGIN:$ORIGIN/../../lib64`, con el mismo patchelf
  0.15.5 que en 6A. Solo cambian 6 bytes dentro de `.dynstr`. Ninguno de los 312 ELF anteriores
  se modificó, y la segunda ejecución no cambia nada (idempotente).
- La única diferencia con 6B es el archivo añadido. La relocación completa no da errores nuevos.
  Los 21 símbolos `Qt_*` del plugin los proporciona la Qt del paquete. No aparecen mezclas nuevas
  de bibliotecas y los requisitos máximos no cambian.
- Scripts: `scripts/portability/{copy-adding,check-addition}.py` y `run-6c.sh`.
  Datos de prueba en `dist/test-6c`.

Funcional (ejecutado por el equipo en Linux Mint 22.3 con Cinnamon 6.6.9; portátil con Intel
RPL-P y NVIDIA):

| | X11 | Wayland nativo | XWayland |
|---|---|---|---|
| Plugin QPA | xcb + GLX | wayland (xdg-shell, wayland-egl, decoraciones bradient) | xcb + GLX |
| Renderer OpenGL | Mesa Intel, 4.6 | **llvmpipe (software)**, 4.5 | **llvmpipe (software)**, 4.5 |
| Objetos desde 6C / desde árboles anteriores / Qt del anfitrión | 131 / 0 / 0 | 132 / 0 / 0 | 131 / 0 / 0 |
| Bibliotecas incluidas pero resueltas desde el anfitrión | 5 | 5 | 5 |
| Otras bibliotecas del anfitrión | 56 | 63 | 56 |

- Las 5 bibliotecas tomadas del anfitrión son libcap, libffi, libgcrypt, libgpg-error y liblz4,
  las mismas que en 6B. Ninguna variable de búsqueda.
- Pruebas funcionales comunicadas por el equipo:
  - Arranque correcto en X11, en Wayland nativo y en XWayland.
  - Con Mergin Maps CE: conexión, autenticación, descarga de proyectos, mapa e identificación
    de geometrías; ya no aparecen las transparencias incorrectas detectadas antes.
  - Captura de puntos, formularios y sincronización con el servidor y con el móvil; en Wayland
    lo confirma expresamente el equipo.
  - Acentos y ñ: confirmados solo en X11.
  - Maximizar y restaurar la ventana: confirmado en Wayland.
- Evidencias en los logs:
  - GeoClue sin `DBUS_SYSTEM_BUS_ADDRESS`: «Client successfully started» en X11 y en Wayland.
  - Sonda de enlaces: 6 registros en la sesión Wayland, sin variables de búsqueda. Con
    `--no-gfx-env` tampoco llegan `QSG_RHI_BACKEND` ni `QT_XCB_GL_INTEGRATION`.
- Navegador real (Wayland): Chrome se abrió con un perfil experimental nuevo y cargó el sitio
  oficial de Mergin Maps (el equipo tiene capturas). El TMPDIR fue `$XDG_RUNTIME_DIR/mm6c.*`,
  con permisos 0700. Chrome se registró como predeterminado solo dentro de
  `profile-6c-browser/config/mimeapps.list`.
- En el modo `--platform=wayland-fallback` desde X11, el plugin Wayland se carga desde 6C, no
  encuentra compositor y Qt pasa a xcb. En una sesión Wayland, el modo automático ya usa
  `wayland;xcb`.
- En la prueba A/B de X11 (`--no-gfx-env`), Qt elige GLX por sí mismo y el renderer es el mismo:
  Mesa Intel, 4.6.

### Aceleración en la sesión Cinnamon Wayland: no validada

- Mergin Maps renderizó con llvmpipe tanto en Wayland nativo como en XWayland. Mesa avisa con
  `failed to get driver name for fd -1` y `MESA-LOADER: failed to retrieve device information`.
- Control independiente: el equipo ejecutó `eglinfo -B` desde el sistema, fuera del lanzador,
  en la misma sesión:

  | Plataforma EGL | Resultado |
  |---|---|
  | GBM | NVIDIA RTX 4060 Laptop, OpenGL 4.6 (controlador nvidia 595.112.07) |
  | Wayland | Mesa llvmpipe, OpenGL 4.5 |
  | X11 dentro de la sesión Wayland | Mesa llvmpipe, OpenGL 4.5 |
  | Surfaceless | NVIDIA, OpenGL 4.6 |
  | Device #2 | Mesa Intel RPL-P, OpenGL 4.6 (controlador i915) |

  La herramienta del sistema reproduce los mismos avisos de Mesa.
- Conclusión: el renderizado por software en las plataformas Wayland y X11 de esa sesión se
  reproduce sin Mergin Maps, así que la limitación no es exclusiva del paquete. No se ha
  determinado la causa exacta.
- `glxinfo -B` dentro de la sesión Wayland: **no se ejecutó**.
- Decisión: la validación de la aceleración GPU en Wayland y XWayland pasa a la etapa 9, con
  otras distribuciones y entornos gráficos. No se repetirá en Cinnamon Wayland.

### Conflicto de argumentos en `run-6c.sh`

- Síntoma: `run-6c.sh --real-browser --no-gfx-env --no-system-bus-env` usó el perfil
  `profile-6c-nobus` (log `app-nobus-auto-nogfx-20261207-221858.log`, cuya cabecera indica
  `modo=nobus`). Las tres sondas registradas entre 22:19:49 y 22:20:08 corresponden a esa
  ejecución, porque los enlaces fueron a la sonda de ese perfil y no al navegador.
  `run-6c.sh --real-browser` por sí solo funcionó.
- Causa: en el bucle de argumentos, `--real-browser` y `--no-system-bus-env` asignan la misma
  variable `MODE`, y el último argumento sustituye al anterior sin avisar. `--platform=` repetido
  se comporta igual. `run-6b.sh` tiene el mismo patrón, ya que `--control-6a-no-bus` también
  asigna `MODE`.
- Corrección aplicada (aprobada) solo en `run-6c.sh`; `run-6b.sh` se conserva sin cambios como
  evidencia de la etapa 6B cerrada. Las funciones `set_mode` y `set_platform` rechazan dos modos
  distintos, o dos valores distintos de `--platform`, con un mensaje explícito y código 2.
  Repetir el mismo valor se acepta. La comprobación ocurre antes de crear perfiles, directorios
  temporales o registros. Se mantiene el rechazo de `--real-browser` junto con `--trace`.
  sha256 del lanzador: `5aa375fc…` → `d7fd3589…`.
- Pruebas (en una réplica aislada con una aplicación falsa que imprime su entorno; no se lanzó
  Mergin Maps ni hizo falta Wayland):
  - `bash -n` correcto.
  - 19 combinaciones válidas (modos, plataformas, repeticiones, `QT_QPA_PLATFORM` del usuario,
    `DBUS_SYSTEM_BUS_ADDRESS` heredada, navegador real con TMPDIR corto): la salida del
    lanzador y el entorno de la aplicación son idénticos antes y después de la corrección.
  - Modos incompatibles en ambos órdenes, plataformas incompatibles en ambos órdenes
    (incluido `auto` explícito), navegador con trazas y argumento desconocido: 11 casos,
    todos con código 2, sin lanzar la aplicación y sin cambios en el árbol ni en
    `XDG_RUNTIME_DIR`. Con el lanzador anterior, los 7 conflictos se aceptaban en silencio.
  - Lanzador real con 5 casos de rechazo: código 2, sin cambios en `dist/test-6c` ni en
    `XDG_RUNTIME_DIR`, y ningún proceso de Mergin Maps.
  - Integridad: los cuatro árboles coinciden con sus manifiestos, y los demás scripts y
    `qt.conf` no han cambiado.

### Asociaciones MIME personales

- `~/.config/mimeapps.list` tiene fecha de modificación 2026-12-07 22:27:45, después de las
  pruebas. El equipo verificó a mano las asociaciones del navegador: predeterminado, `http`,
  `https` y `text/html` apuntan todas a `google-chrome.desktop`, el navegador habitual.
- Observación verificada: no hay alteraciones indeseadas en las asociaciones comprobadas. No se
  ha determinado qué proceso modificó el archivo, y no se afirma que el resto del archivo
  permanezca intacto. No requiere intervención.

### Dictamen de cierre de 6C.1

6C.1 se cierra **con observaciones documentadas**:

- **Validado:**
  - plugin Wayland recuperado sin recompilar y aislado en 6C, con integridad de los cuatro
    árboles;
  - funcionamiento completo de la aplicación en X11 (acelerado, Mesa Intel), en Wayland nativo
    y en XWayland;
  - paso a xcb desde wayland cuando no hay compositor;
  - GeoClue sin imponer la variable del bus del sistema;
  - sonda de enlaces y navegador real.
- **No validado:**
  - aceleración GPU en Wayland y XWayland (etapa 9);
  - portapapeles bidireccional;
  - entrada de texto en Wayland: acentos, ñ, ibus.
- **Corrección del lanzador:** aplicada y verificada (ver «Conflicto de argumentos»).

Dictamen definitivo: **6C.1 cerrada con observaciones documentadas**. La aceleración GPU bajo
Wayland no se considera validada.

## Etapa 6C.2: `libxcb-cursor` reproducible

Script nuevo: `scripts/portability/bundle-xcb-cursor.sh` (sha256 `de335e8b…5850`). Se ejecuta
dentro del contenedor con `docker exec -u "$(id -u):$(id -g)"`. Escribe en el árbol de destino,
cada entrada solo si falta:

- `lib64/libxcb-cursor.so.0.0.0` (0644, conserva el mtime del paquete);
- `lib64/libxcb-cursor.so.0 -> libxcb-cursor.so.0.0.0`;
- `share/licenses/libxcb-cursor0/copyright` (0644).

Valores fijados:

| Campo | Valor |
|---|---|
| Paquete | `libxcb-cursor0` 0.1.4-1build1, amd64, fuente `xcb-util-cursor`, Ubuntu 24.04 |
| Biblioteca | sha256 `10fc489c85d5a208843437d4a9b8867b9599b29a1b0a8e864afa79dca141aceb` |
| Licencia | sha256 `8ee3b982784137d7e651d37c8c0978983984b0fe93ce2760013b0abbf6652bed` |
| SONAME | `libxcb-cursor.so.0` |
| NEEDED | `libxcb-render-util.so.0 libxcb-render.so.0 libxcb-image.so.0 libxcb.so.1 libc.so.6` |
| RUNPATH/RPATH | ninguno |
| GLIBC máximo | 2.38 |

### Diseño

- **Fase A, verificación sin escritura.** Comprueba:
  - sistema, estado del paquete, versión, arquitectura, fuente, `dpkg --verify` y pertenencia
    de los tres archivos de origen;
  - los sha256 fijados, el destino del enlace y el ELF (cabecera, SONAME, NEEDED exacto, sin
    RUNPATH, GLIBC);
  - las rutas.
- **Protección de rutas.** Mientras la etapa sea experimental:
  - destino y manifiesto deben estar dentro de `/work/dist/test-6c2/`;
  - las rutas deben ser absolutas, sin componentes `..` ni `.` y sin ningún enlace simbólico
    (se exige que la forma canónica de `realpath -e` coincida con la forma léxica de
    `realpath -s`);
  - `lib64` y los directorios intermedios `share`, `share/licenses` y
    `share/licenses/libxcb-cursor0` deben ser directorios reales o no existir;
  - las cuatro instalaciones aprobadas están en una lista de protección. Esa lista es una
    defensa adicional: la restricción de alcance ya las excluye antes.
- **Entradas preexistentes.** Una entrada idéntica (mismo tipo, sha256, modo 0644, mismo destino
  de enlace) se deja intacta. Cualquier otra aborta sin sobrescribir.
- **Fase B, escritura.**
  - Prepara las copias en `/work/dist/test-6c2/.bundle-xcb-cursor.XXXXXX`, en el mismo sistema
    de archivos; el script lo comprueba.
  - Las coloca con `ln -T` (enlace duro, que falla si el nombre ya existe) o con `ln -s -T`.
  - Escribe el manifiesto con `open(..., "x")` y lo coloca también con `ln -T`.
  - Registra solo lo creado por la ejecución. Si falla o recibe INT/TERM, lo elimina en orden
    inverso, y siempre borra el directorio de preparación.
- `--dry-run` imprime el plan y no escribe nada, ni siquiera el manifiesto.

### Resultados

- **Simulación** (esqueleto `lib64` + `share`):
  - código de salida 0 y plan correcto;
  - huella del árbol sin cambios;
  - sin manifiesto ni directorio de preparación.
- **Instalación en el esqueleto:**
  - 3 entradas y 2 directorios creados (`share/licenses`, `share/licenses/libxcb-cursor0`);
  - biblioteca, licencia y enlace idénticos byte a byte a los de `install-mm-6b` e
    `install-mm-6c`;
  - modos 0644 y una sola referencia por archivo (nlink 1).
- **Idempotencia:**
  - la segunda ejecución sobre el esqueleto informa «ya presente» en las tres entradas y deja
    la huella estricta (inodos y mtimes) sin cambios;
  - solo crea su manifiesto, con `created_directories` vacío.
- **Reconstrucción de 6C:**
  1. `copy-excluding.py` crea una copia de `install-mm-6c` sin el SONAME `libxcb-cursor.so.0`
     (2 entradas excluidas; la licencia permanece porque la exclusión es por SONAME).
  2. Comparación con `6c-final.tsv`: «faltan=2», las dos entradas excluidas.
  3. Tras el script: **IDÉNTICO** a `6c-final.tsv` (1264 entradas).
  4. Aislamiento respecto de `install-mm-6c` OK.
  5. En el anfitrión, `libxcb-cursor.so.0` se resuelve dentro del árbol desde
     `bin/platforms/libqxcb.so`, a través de `libQt6XcbQpa`.
  6. La segunda ejecución es idempotente: huella estricta igual.
- **Pruebas negativas:** 45 casos y 5 simulaciones de fallo.
  - Constantes alteradas mediante réplicas en `dist/test-6c2/negtests/replicas`: versión,
    arquitectura, sha256 de la biblioteca y de la licencia, NEEDED, SONAME, GLIBC, sistema y
    destino del enlace.
  - Entradas preexistentes distintas: biblioteca distinta o con modo 0755, enlace a otro
    destino, archivo en lugar del enlace, licencia incorrecta.
  - Destinos protegidos: directos, `test-6c2/../install-mm-6c`, `./../install-mm`.
  - Destinos fuera de alcance o inválidos: `/tmp`, `/work/dist`, la raíz autorizada misma, ruta
    relativa, inexistente, archivo, sin `lib64`.
  - Enlaces simbólicos: destino como enlace (interno y hacia `install-mm-6c`), componente
    intermedio enlazado, `lib64` enlazado, `share/licenses` enlazado a `install-mm-6c`, `share`
    enlazado fuera del destino.
  - Manifiesto: fuera de alcance, con `..`, en `install-mm-6c`, con directorio enlazado, dentro
    del destino, ya existente, enlace colgante, directorio inexistente, relativo.
  - Argumentos: ausentes, desconocidos o incompletos.
  - Todos terminan con código de salida distinto de 0. La huella estricta de `test-6c2` y de las
    cuatro instalaciones (incluidos ctime e inodos) no cambia, y no quedan manifiesto ni
    directorio de preparación.
- **Reversión** (réplicas con el fallo inyectado):
  - fallo al crear el enlace: se revierten 4 creaciones;
  - fallo al generar el manifiesto: se revierten 5;
  - destino parcial con biblioteca y `share/licenses` preexistentes y un archivo ajeno: solo se
    revierten la licencia y su directorio; lo preexistente se conserva;
  - interrupción TERM: se revierten 4, código de salida 130;
  - manifiesto que aparece concurrentemente: se revierten las 5 creaciones y el archivo
    concurrente, que no es de la ejecución, se conserva;
  - en todos los casos el contenido de `test-6c2` vuelve a ser idéntico, aunque cambian los
    mtimes de los directorios padre; las instalaciones protegidas siguen intactas y no queda
    directorio de preparación.
- **Integridad:**
  - las cuatro instalaciones son IDÉNTICAS a sus manifiestos de referencia;
  - los 11 scripts anteriores y `assets/qt.conf` conservan su sha256;
  - no hay `.pyc` nuevos;
  - Dockerfile, parches, AppRun y fuentes no han cambiado.

Manifiestos en `dist/test-6c2/manifests/`: `skeleton-1.json`, `skeleton-2.json`,
`6c-minus-exclusion.json`, `6c-minus-bundle-1.json`, `6c-minus-bundle-2.json`.

### Alcance de la reproducibilidad

- **Validado:** la **reproducción del empaquetado desde el contenedor actual**. El script falla a
  propósito si el paquete instalado no es exactamente el fijado.
- **No validado todavía:** la reproducibilidad de la imagen Docker. El Dockerfile no fija las
  versiones de apt, así que una reconstrucción futura podría traer otra versión y el script la
  rechazaría.
- **El `.deb` original no está disponible.** El sha256 `137cf524…` registrado en
  `docs/build-checksums.txt` no puede volver a verificarse. La procedencia se apoya en
  `dpkg --verify` y en los sha256 fijados de los archivos instalados.
- **Diferencia de mtime de la licencia:**
  - las instalaciones aprobadas tienen la licencia con mtime 2026-12-07T14:00:32Z (no se
    conservó al copiarla);
  - el script conserva el del paquete, 2023-02-17;
  - el contenido es idéntico y `tree-manifest.py` no compara mtimes;
  - la biblioteca conserva 2024-04-18 en ambos casos.

### Dictamen de cierre de 6C.2

**6C.2 cerrada** (aprobación formal tras revisión directa del script, de `skeleton-1.json` y
del informe de pruebas). El script reproduce exactamente la incorporación de `libxcb-cursor`
presente en 6B y 6C, es idempotente, protege los destinos y revierte solo sus propias
creaciones. No está integrado en la cadena definitiva de construcción.

La reversión es **de mejor esfuerzo en un entorno controlado**, no una transacción atómica.
Observaciones menores registradas para la integración definitiva (etapa 8), sin corregir ahora:

- `cleanup` se ejecuta bajo `set -e`: si una eliminación de la reversión falla, la reversión
  puede interrumpirse y dejar el resto de las creaciones registradas sin eliminar.
- Entre la creación de una entrada (`mkdir`, `ln -T`, `ln -s -T`) y su incorporación a
  `CREATED` hay una ventana pequeña: una señal recibida justo entonces dejaría esa entrada sin
  revertir.

## Etapa 6D.4: audio (Qt Multimedia)

Estado: **cerrada** (aprobación formal el 2026-12-08). Sin cambios en ningún árbol de instalación.

### Alcance y medios

- Uso real del audio en Mergin Maps: solo el sonido háptico, un `SoundEffect`
  (`qrc:/sounds/haptic_sound.wav`, 0,199 s, mono, 16 bits, 44,1 kHz). Está en
  `MMRecordingTools.qml`, dentro del cargador de las herramientas de captura. Se crea un
  `SoundEffect` por cada sesión de captura o edición. En escritorio las opciones son
  Desactivado (valor por defecto) y Sonido.
- Lanzador experimental `scripts/portability/run-6d.sh` (sha256 `acf5ba01…3dcb862`).
  - Usa `dist/install-mm-6c` en solo lectura.
  - Recursos, perfiles y registros en `dist/test-6d4`.
  - No crea `install-mm-6d4`.
- `dist/test-6d4/pw-config/client.conf`: copia externa del `client.conf` del puerto
  `pipewire` 1.6.3 de vcpkg, sha256 `839ce6dc…6807b`, 4433 B, licencia MIT.
  Manifiesto en `dist/test-6d4/manifests/client-conf.json`.
- Anfitrión: servidor PipeWire 1.0.5 con pipewire-pulse y WirePlumber. Pruebas en una
  sesión X11.

### Resultados

| Variante | Variables de audio | Selección | Inicialización | Conexión | Reproducción |
|---|---|---|---|---|---|
| A `pulseaudio` | `QT_AUDIO_BACKEND=pulseaudio` | PulseAudio | sin `pw_init` (libpipewire se carga, pero no se inicializa) | 2 conexiones al motor, «Ready» | audible; 5 flujos abiertos; cierre limpio |
| B `auto` | ninguna | **PipeWire** | `pw_init` 1.6.3 y fallo de `pw_loop_new` | — | cierre abrupto al crear el `SoundEffect` |
| C `pipewire` | `QT_AUDIO_BACKEND=pipewire` | PipeWire | igual que B | — | igual que B |
| D-a `pipewire-fixed` | C más `SPA_PLUGIN_DIR`, `PIPEWIRE_MODULE_DIR`, `PIPEWIRE_CONFIG_DIR` | PipeWire | correcta | `protocol-native`, mismo PID | audible; 5 de 5 instrumentado |

- **Hipótesis corregida:** se esperaba que B (sin variable) seleccionara PulseAudio. Qt 6.10.3
  selecciona PipeWire cuando está disponible. Por eso **el valor por defecto se cierra igual que
  `pipewire` explícito**.
- Error de B y C: `pw_loop_new(): can't make support.system handle: No existe el archivo o el
  directorio`. Después aparece `Failed to create pipewire main loop` y el proceso se cierra.
  - Causa inferida: el `SPA_PLUGIN_DIR` compilado
    (`/work/build/vcpkg-packages/pipewire_x64-linux/lib/spa-0.2`) no existe en el anfitrión.
  - El registro no imprime la ruta; la inferencia se apoya en que D-a corrige el fallo.
- El cierre ocurre aunque la háptica esté Desactivada: el `SoundEffect` abre el flujo al
  crearse. En D-a, la primera sesión, con la háptica Desactivada, llega a «paused» y nunca a
  «streaming».
- Evidencia instrumental de A (`pactl subscribe`, salida en español):
  - los eventos de flujo aparecen como «entrada-destino», no como «sink-input»;
  - hay 4 pares nuevo/eliminar de Mergin Maps, de unos 3 s cada uno, que coinciden con las
    sesiones 2–5 del registro;
  - la primera sesión es anterior al inicio de `pactl`;
  - una quinta «entrada-destino» llega con un cliente nuevo justo cuando Mergin Maps pierde el
    foco; se atribuye a otra aplicación.
- Evidencia instrumental de D-a (registro con `qt.multimedia.*`):
  - 6 sesiones de `SoundEffect`;
  - la primera (Desactivado) llega a «paused»;
  - las 5 siguientes pasan de «paused» a «streaming» y vuelven a «paused».
- A: **4 reproducciones corroboradas**. El registro contiene 5 sesiones de captura. Angel
  confirma que una se hizo con la respuesta táctil desactivada y probablemente 4 con sonido.
  Esto coincide con los 4 eventos «entrada-destino» de `pactl`.
- D-a: 5 reproducciones, audibles e instrumentadas. Angel confirma el guardado, la
  sincronización y la visualización desde el teléfono.

### Avisos residuales de D-a

- `can't load dbus library: support/libspa-dbus` (×7, uno por contexto): el plugin no se
  compiló. Afecta solo a la integración con RTKit o el portal para prioridad de tiempo real.
  No es funcional para un sonido de 0,2 s. Relevancia baja.
- El módulo opcional `rt` falla («La operación no está soportada»): sin prioridad de tiempo
  real, con «Portal/RTKit fallback disabled». Es la consecuencia del aviso anterior. Relevancia
  baja.
- `devicemonitor: adding device nullopt` (×110) y la mezcla de canales MONO→STEREO son
  informativos.
- En A, el aviso de la cookie de PulseAudio (×4) es inocuo: `XDG_CONFIG_HOME` está aislado y
  pipewire-pulse autentica por credenciales del socket [H].

### Módulos, configuración y rutas `/work` (solo por registro)

- Cada uno de los 7 `pw_context` carga `client.conf` desde `dist/test-6d4/pw-config` («8
  items»).
- Se cargan 6 módulos desde el árbol: `adapter`, `client-device`, `client-node`, `metadata`,
  `protocol-native` y `session-manager`. El módulo `rt` no se carga, como se explica arriba.
- El registro de D-a no contiene ninguna referencia a `/work`, `/etc/pipewire`,
  `/usr/share/pipewire`, `~/.config/pipewire` ni a rutas personales.
- **No se usó `strace`.** No hay evidencia de que no se intente abrir ninguna otra ruta. Esto
  se tratará en 6D.6.
- Las rutas compiladas de libpulse llevan el prefijo `~~invalid~~` y son inertes. El socket
  se obtiene de `XDG_RUNTIME_DIR`.

### Hallazgo para 6D.5: `libspa-journal`

- `lib64/spa-0.2/support/libspa-journal.so` tiene NEEDED `libsystemd.so.0`, que se resuelve
  desde el anfitrión, y usa `sd_journal_send_with_location@LIBSYSTEMD_209`.
- Solo se carga con PipeWire nativo (D-a). Es un consumidor directo nuevo de libsystemd del
  anfitrión.
- No añade ninguna biblioteca al proceso: libsystemd ya está cargada a través de libdbus desde
  6B.
- Riesgo en anfitriones sin libsystemd: solo para la variante PipeWire.

### Sonda de aislamiento (D-a)

- `url_scheme_host=https://merginmaps.com`.
- Sin variables `LD_*`, de plugins Qt ni de QML.
- Variables de audio heredadas por el navegador simulado: las de la variante y las de
  diagnóstico (`PIPEWIRE_*`, `SPA_PLUGIN_DIR`, `QT_AUDIO_BACKEND`, `PULSE_LOG`,
  `QT_LOGGING_RULES`). Confirma que no se debe abrir el navegador real con variables
  experimentales.
- A, B y C no tienen registro de sonda.

### Comprobaciones no realizadas

- Ablaciones (`--omit=spa|mod|conf`) y la variante D-b: no se ejecutaron porque no son
  necesarias para la decisión.
- Los eventos instrumentales de reproducción no se recogieron en la sesión de prueba. Se
  buscaba «sink-input», pero los eventos están en español («entrada-destino»). Se recuperaron
  en esta auditoría a partir de `pactl-A-*.log`. No existe ningún `evidencia-*.txt`.
- No hay sonda real para A, B ni C.
- No se probó en otras distribuciones, en una sesión Wayland ni con un servidor PulseAudio
  puro: etapa 9.
- Sin `strace`.
- El registro de D-a no termina con «Application has quit»: Mergin Maps seguía en ejecución
  durante la auditoría. No es un cierre inesperado.

### Observaciones sobre `run-6d.sh` (revisión directa)

Son mejoras pendientes antes de reutilizar el lanzador en otras subetapas. El script aprobado
de 6D.4 no se modifica.

1. La comprobación de enlaces simbólicos del perfil no cubre uno a uno sus subdirectorios ni
   los archivos auxiliares preexistentes.
2. La comprobación de la sonda verifica la asociación HTTPS. No aplica el mismo rigor a HTTP
   ni al contenido de los archivos de la sonda preexistentes (`probe-env.sh` y el `.desktop`).
3. Dos ejecuciones de la misma variante en el mismo segundo escriben en el mismo registro
   principal. La sonda ya incluye el PID en el nombre; el registro principal no.

### Decisión (aprobada)

- **Candidata de producción: `QT_AUDIO_BACKEND=pulseaudio`**: funciona con pipewire-pulse, no
  inicializa PipeWire nativo y no necesita recursos adicionales.
- **Alternativa experimental funcional:** PipeWire nativo con `SPA_PLUGIN_DIR`,
  `PIPEWIRE_MODULE_DIR` y `PIPEWIRE_CONFIG_DIR` corregidos.
- Sin ablaciones, sin D-b, sin `install-mm-6d4` y sin `client.conf` en el árbol definitivo.
- Validación en otras plataformas: etapa 9.
- El cambio en AppRun corresponde a la **etapa 7**. La corrección de las rutas compiladas se
  revisará en 6D.6.

## Etapa 6D.1: QGIS y PROJ (diagnóstico aprobado)

Solo diagnóstico estático. Las pruebas exhaustivas (contextos de PROJ, rejillas,
transformaciones verticales, `strace`) quedan para la beta.

- QGIS 3.44.10 está enlazado estáticamente en `bin/MerginMaps`, con los proveedores incluidos.
  PROJ 9.8.1 es `lib64/libproj.so.25`. `proj.db` declara la misma versión (EPSG v12.029).
- Recursos en `share/input/qgis-data`: `proj/` (13 MB, con la rejilla
  `us_nga_egm96_15.tif`), `resources/srs.db` y `resources/qgis.db`.
- La aplicación (parche `MM_LINUX_DESKTOP`) localiza esos recursos junto al ejecutable,
  indica a PROJ las rutas de búsqueda (la carpeta `proj/` incluida y `proj_custom` en los
  datos del usuario) y fija la carpeta de datos de QGIS en la misma ruta.
- Ningún registro de 6A–6D.4 contiene avisos de PROJ ni de sistemas de coordenadas.
- `== Must set QGIS_PREFIX_PATH … ==` lo imprime Mergin Maps, no QGIS. No hay evidencia de
  que `QGIS_PREFIX_PATH` ni `PROJ_DATA` sean necesarias; no se usan.
- Ni `libproj` ni el código de QGIS contienen rutas `/work`. Las de `MerginMaps` son de GDAL
  (6D.2) y QCA (6D.3).
- QGIS busca `qgisbuildpath.txt` en `bin/`, `bin/..`, `bin/bin` y `bin/../../..`. Si existe,
  toma de él las rutas de una carpeta de compilación. Ver la sección de la alfa.

## v0.1.0-alpha: AppRun y AppImage (uso interno)

### Árbol de origen

`dist/install-mm-6c`, verificado contra `dist/test-6c/manifests/6c-final.tsv` (1264 entradas,
IDÉNTICO). Incluye `bin/qt.conf` y los RUNPATH relativos (6A), y no incluye libdbus ni
libsystemd (6B). También incluye `libqwayland.so` (6C.1) y `libxcb-cursor` con su licencia,
con la misma SHA-256 que el manifiesto de 6C.2 (`10fc489c…` y `8ee3b982…`).

### AppRun (`scripts/AppRun`)

- No exporta nada para bibliotecas, plugins, QML, QGIS ni PROJ.
- Elimina solo las variables heredadas que harían cargar bibliotecas, plugins o datos del
  equipo:
  - `LD_LIBRARY_PATH`, que tiene prioridad sobre RUNPATH;
  - `QT_PLUGIN_PATH`, `QT_QPA_PLATFORM_PLUGIN_PATH`, `QML_IMPORT_PATH` y `QML2_IMPORT_PATH`;
  - `QGIS_PREFIX_PATH` y `QGIS_PLUGINPATH`;
  - `PROJ_DATA`, `PROJ_LIB`, `GDAL_DATA` y `GDAL_DRIVER_PATH`.

  El resto del entorno de la sesión gráfica se conserva (no se usa `env -i`). `LD_PRELOAD` se
  conserva porque es una decisión explícita del usuario.
- Fija solo `QT_AUDIO_BACKEND=pulseaudio` (6D.4). No fija `QSG_RHI_BACKEND` ni
  `QT_XCB_GL_INTEGRATION` (decisión D3).
- Credenciales en texto plano (`USE_KEYCHAIN=FALSE`, solo para la alfa interna):
  - `umask 077`;
  - `~/.config/Lutra Consulting` y `~/.local/share/Lutra Consulting` quedan en `0700`, o
    las rutas equivalentes de `XDG_CONFIG_HOME` y `XDG_DATA_HOME` si son absolutas;
  - `Input.conf` queda en `0600` si existe.

  No se modifican enlaces simbólicos ni entradas de otro usuario, y los permisos nunca se
  cambian de forma recursiva. El `umask` lo heredan los procesos que lanza la aplicación
  (por ejemplo, un navegador que no estuviera abierto).
- Sin migración: las rutas nuevas son independientes de las del AppImage anterior
  (`~/.local/share/mergin-maps`). La configuración `Lutra Consulting/Input.conf` es la misma
  ruta que usaba upstream: en las pruebas se usa un perfil independiente.

### Estructura y generación

- AppDir: copia exacta del árbol de origen, con `bin/` en la raíz, más:
  - `AppRun`;
  - `merginmaps.desktop` (validado con `desktop-file-validate`; desde r2, con
    `StartupWMClass=Input`);
  - `merginmaps.png` y `.DirIcon`;
  - `share/licenses/` con 127 avisos de vcpkg, la licencia de Mergin Maps (GPL-2.0 o
    posterior) y la de libxcb-cursor0.
- Herramientas fijadas en `cache/appimage-tools/`:
  - appimagetool 1.9.1 (commit `8c8c91f`), SHA-256 `ed4ce84f…eb0`;
  - type2-runtime 20251108, SHA-256 `2fca8b44…60d`.

  Ambas sumas coinciden con las que GitHub publica para esos ficheros de la versión.
- `scripts/build-appimage.sh` hace todo esto:
  - verifica las herramientas y el árbol de origen;
  - copia el árbol y comprueba la copia (manifiesto y aislamiento);
  - añade los ficheros del AppImage y hace las comprobaciones estáticas;
  - genera el AppImage con `SOURCE_DATE_EPOCH` (fecha del último commit). Si no puede
    leerla, se detiene antes de crear la carpeta de salida;
  - lo extrae de nuevo y lo compara con el manifiesto del AppDir;
  - comprueba que la cabecera es el runtime fijado. Solo puede diferir en la sección
    `.digest_md5`, de 16 bytes, que escribe appimagetool. La imagen debe ser mayor que el
    runtime, y un error de `cmp` (código 2 o superior) o una salida no interpretable
    detienen el script.

  No sobrescribe una salida existente. Acepta una carpeta de salida opcional
  (`scripts/build-appimage.sh [OUTPUT_DIR]`, por defecto `dist/appimage-<versión>`) para
  regenerar sin tocar una imagen ya validada.
- Resultado: `dist/appimage-0.1.0-alpha/MerginMaps-0.1.0-alpha-x86_64.AppImage`, 134 072 824
  bytes (squashfs zstd de 127 MB; 1524 entradas, todas con propietario root). SHA-256
  `7206f03d4ca81cc2f00d4da5e08f5711bc6d57fbbe42fc6bbb3bed82b11d22c4`. Dos generaciones con
  las mismas entradas dieron el mismo SHA-256. Es la imagen usada en la validación funcional.
- Resultado r2 (cierre de la alfa): `dist/appimage-0.1.0-alpha-r2/MerginMaps-0.1.0-alpha-x86_64.AppImage`,
  134 072 824 bytes, SHA-256 `6040f90e7c5624914c81845787a2bd5c219d95dd00cc9ead39555660fd541e72`.
  Único cambio respecto de la imagen validada: `StartupWMClass=Input` en `merginmaps.desktop`.
  - Manifiestos de ambos AppDir: 1524 entradas; solo difiere `merginmaps.desktop`.
  - Contenido extraído de la imagen validada comparado con el manifiesto r2: 1 diferencia
    (`merginmaps.desktop`).
  - Cabeceras de ambas imágenes: solo difieren los 16 bytes de `.digest_md5`.
  - La imagen validada no se ha modificado (su `SHA256SUMS` coincide antes y después).
  - Tras las correcciones A y B del script (sin regenerar la imagen), la comprobación de
    cabecera corregida da por buena r2: 16 bytes distintos, todos dentro de `.digest_md5`.
    El SHA-256 de r2 sigue siendo `6040f90e…1e72`.

### Comprobaciones estáticas (A2)

| Comprobación | Resultado |
|---|---|
| Copia = manifiesto 6C y aislamiento | IDÉNTICO; 0 inodos compartidos; 0 enlaces que escapan |
| Contenido del AppImage = AppDir | IDÉNTICO (1524 entradas) |
| Escritura para otros, setuid o setgid | Ninguna entrada |
| Exportaciones del AppRun | Solo `QT_AUDIO_BACKEND=pulseaudio` |
| `bin/` en la raíz | Sí |

`qgisbuildpath.txt`, análisis estático:

- El runtime monta la imagen en `$TMPDIR/.mount_<nombre>XXXXXX`, por defecto bajo `/tmp`.
- Con `bin/` en la raíz, el último candidato `bin/../../..` es el directorio padre de
  `$TMPDIR`. Con `/tmp` es `/`, donde solo puede escribir el administrador.
- **Riesgo residual:** si `TMPDIR` apunta a una subcarpeta de `/tmp`, el candidato sería
  `/tmp`, donde cualquier usuario puede escribir.
- Ese riesgo desaparecería con `bin/` a tres niveles de profundidad dentro del AppDir
  (`bin/../../..` quedaría dentro de la imagen) o con un parche a QGIS. Queda para la beta y
  es obligatorio antes de publicar.
- La verificación dinámica de los candidatos efectivos se hace en la sesión de validación.

### Validación funcional (A1 + A5), Linux Mint 22.3

Resultados informados por el equipo con la imagen `7206f03d…` y un perfil independiente
(`XDG_*` en `dist/test-alpha/profile`):

- Arranque directo del AppImage.
- `qgisbuildpath.txt`: todos los candidatos devuelven `ENOENT` con el montaje predeterminado.
- Entorno y bibliotecas: sin variables contaminantes ni bibliotecas externas inesperadas
  según los filtros aplicados.
- Inicio de sesión y descarga de proyectos desde Mergin Maps CE. Sesión y datos persisten
  después de apagar el equipo.
- Capas vectoriales y mapas base; superposición de los puntos de control en EPSG:32718 y
  EPSG:4326.
- A1: captura ajustada a PC-02 aprobada por Angel. La diferencia numérica se registró en la
  regresión de r2 (abajo).
- Digitalización de puntos, líneas y polígonos; longitud y superficie automáticas.
- Formularios, listas dependientes y generación de códigos.
- Fotografías con rutas relativas y nombres personalizados.
- Sincronización bidireccional entre QGIS, Mergin Maps CE, el AppImage y Android.
- Sonido durante la captura.
- Enlaces externos: Chrome crea un perfil propio dentro del perfil de pruebas, por las
  variables XDG.
- Registro sin coincidencias con los patrones de errores de PROJ.
- Integración de escritorio con una entrada temporal (`mm-alpha-test.desktop`,
  `StartupWMClass=Input`, perfil aislado): menú de Cinnamon, icono, lanzamiento,
  persistencia y agrupación en Plank. `xprop` devolvió `WM_CLASS = "MerginMaps", "Input"`.

Observación no bloqueante: desde la terminal la aplicación abre directamente el último
proyecto; desde la entrada del menú muestra la lista de proyectos descargados. En ambos casos
se conservan la sesión y los datos. No se investiga ni se corrige en la alfa.

### A1 definitivo y regresión funcional de r2

Resultados informados por el equipo con la imagen r2 (`6040f90e…`) y el mismo perfil:

- A1: nueva captura con snapping sobre PC-02 en «Observaciones de campo» (EPSG:4326),
  guardada, sincronizada y consultada con PyQGIS sin cambiar la estructura de la capa.

  | | X (°) | Y (°) |
  |---|---|---|
  | FID 2, referencia | −77.091924979000 | −11.725080627000 |
  | FID 5, captura desde r2 | −77.091924978712 | −11.725080627104 |
  | Diferencia absoluta | 2.88 × 10⁻¹⁰ | 1.04 × 10⁻¹⁰ |

  Tolerancia: 1 × 10⁻⁸ ° por componente. Discrepancia horizontal aproximada: 0.034 mm.
  **A1 aprobado.** Mide la concordancia matemática entre geometrías (snapping y
  transformación), no la precisión instrumental ni la de un levantamiento GNSS.
- Regresión de r2 aprobada: arranque desde la terminal; sesión y proyectos conservados;
  digitalización, guardado y sincronización de la nueva observación; `mm-alpha-test.desktop`
  apuntando a r2 y validado sin errores; arranque desde el menú de Cinnamon con la sesión y
  los proyectos conservados; icono correcto; agrupación en Plank sin duplicados.

### Seguridad del perfil de pruebas (solo metadatos)

Revisión por permisos, propietarios, enlaces y nombres, sin abrir ningún archivo:

- `dist/test-alpha`, `profile`, `config`, `data` y `cache`: `0700`.
- `config/Lutra Consulting` y `data/Lutra Consulting`: `0700`. `Input.conf` y
  `qgis-auth.db`: `0600`.
- Ninguna entrada de otro propietario, setuid o setgid, ni con enlaces duros.
- Entradas accesibles por grupo u otros (todas dentro de directorios `0700`, por lo que no son
  alcanzables por otros usuarios):
  - `cache/fontconfig` (`0755`), creado así por fontconfig;
  - dos fotos del proyecto con `0664`. La foto capturada con el AppImage tiene `0600`, así
    que estas dos no se crearon bajo el `umask 077` del AppRun. [H] Llegaron por
    sincronización o por copia externa; no se ha determinado.
- Enlaces simbólicos: tres, todos de Chrome (`Singleton*`). Uno apunta fuera del perfil, a la
  carpeta de socket que Chrome crea en `/tmp`, propia y con `0700`. Es el comportamiento
  normal de Chrome.
- Configuración real (`~/.config/Lutra Consulting`, `~/.local/share/Lutra Consulting`): modo
  y fecha sin cambios respecto de antes de las pruebas.

### Incidencias durante la validación

- Widgets numéricos y rutas de fotografías del proyecto de demostración: corregidos en el
  proyecto QGIS, sin cambios en el AppImage.
- Cinnamon falló y abrió su panel de recuperación (MATE). El escritorio se recuperó y Mergin
  Maps siguió funcionando. No se ha establecido relación causal con el AppImage.

### Auditoría del código definitivo

`scripts/AppRun`:

- Si `mkdir` o `chmod` fallan (por ejemplo, en un sistema de archivos de solo lectura), el
  arranque se detiene con un error del shell (`set -eu`). Falla de forma cerrada; aceptable.
- Requiere `HOME` definido aunque las variables XDG sean absolutas (`set -u`).
- Entre la comprobación de enlace simbólico y `chmod` hay una carrera teórica. Exige que un
  atacante pueda escribir en los directorios del propio usuario; despreciable.
- Solo corrige `Input.conf`. Los archivos ya existentes creados con otro `umask` no se
  corrigen (diseño: sin cambios recursivos); quedan protegidos por los directorios `0700`.
- El `umask 077` lo heredan los procesos lanzados (navegador).
- Variables de sesión como `QT_QUICK_CONTROLS_STYLE`, `QT_STYLE_OVERRIDE` o
  `QT_QPA_PLATFORMTHEME` se conservan a propósito. Podrían cambiar la interfaz; no se ha
  observado.

`scripts/build-appimage.sh`:

- `SOURCE_DATE_EPOCH` sale de la fecha del último commit (HEAD). **Implicación:** tras un
  commit nuevo, el mismo contenido produce otro SHA-256, porque cambian las fechas del
  squashfs. Reproducir una imagen exige generarla desde el mismo HEAD (o el mismo valor). El
  mecanismo no se cambia en la alfa.
- Corregido (B, revisión independiente): antes, si `git` fallaba se usaba 0 sin avisar.
  Ahora `source_date_epoch` se calcula en el paso 1 y detiene el script si `git log` falla o
  no devuelve un entero positivo.
- Corregido (A, revisión independiente): antes, la comprobación de la cabecera usaba
  `cmp … | awk … || true`, y un error de `cmp` sin salida daba un recuento de 0 y pasaba.
  Ahora `check_header`:
  - exige una única sección `.digest_md5` dentro del runtime;
  - exige que la imagen sea mayor que el runtime, así que la cabecera se lee completa;
  - compara con `cmp -l -n <tamaño del runtime>`, sin `head` ni sustitución de procesos;
  - trata el código 0 como igual y el 1 como diferencias que se evalúan; el 2 o superior
    detiene el script;
  - detiene el script si la salida de `cmp` está vacía con código 1 o no tiene el formato
    esperado;
  - solo admite diferencias dentro de `.digest_md5`.
- Pruebas aisladas de las dos funciones, extraídas del script sin ejecutar el empaquetado
  (18 casos, todos con el resultado esperado):
  - cabecera: r2 real (pasa); byte cambiado fuera (falla) y dentro (pasa) de
    `.digest_md5`; imagen más corta que el runtime o igual a él (falla); imagen inexistente
    o ilegible (falla, `cmp` código 2); runtime sin `.digest_md5` (falla); `cmp` simulado
    que sale con 2 sin salida, con 1 sin salida o con 1 y salida basura (falla); imagen
    idéntica al runtime más carga (pasa, `cmp` código 0);
  - fecha: repositorio del proyecto (pasa); carpeta sin git, `git` simulado que devuelve
    texto, nada o 0 (falla); la asignación en el script principal se detiene si falla.
- Si falla a mitad, deja la carpeta de salida parcial; hay que apartarla a mano (diseño: no
  borra nada).
- No se ha comprobado con la red cortada que appimagetool no haga conexiones. Con
  `--runtime-file`, `--no-appstream` y sin `UPDATE_INFORMATION` no debería necesitarlas.
- Copia los avisos de todos los puertos de vcpkg, incluidos los que solo se usan para
  compilar. Sobra alguno, pero no falta ninguno.
- Depende de herramientas del equipo: `desktop-file-validate`, `readelf`, `cmp` (GNU, por
  `-n`), `git`, `python3`.
- Comprobaciones sintácticas: `bash -n` sobre `build-appimage.sh`; `sh -n` y `dash -n`
  sobre `AppRun`. `shellcheck` no está instalado y no se ha usado.
- El script corregido no se ha ejecutado de principio a fin (no se regenera el AppImage).

### No comprobado en la alfa

- Caso `TMPDIR` en una subcarpeta de `/tmp` (riesgo residual de `qgisbuildpath.txt`).
- Integración mediante integradores de AppImage (Gear Lever, appimaged) con el `.desktop`
  embebido; no se usaron para no tocar el perfil real.
- Sesión Wayland, otras distribuciones y otros entornos gráficos (etapa 9).
- Generación con la red cortada.
- Ejecución completa de `build-appimage.sh` después de las correcciones A y B.
- `shellcheck` (no instalado).

### Regresión mínima para r2 (completada)

Solo cambia el `.desktop` embebido; el AppRun y el resto del contenido son idénticos. El
equipo informó los puntos 1 a 4 como correctos (ver «A1 definitivo y regresión funcional de
r2»).

1. `sha256sum -c` en `dist/appimage-0.1.0-alpha-r2`.
2. `--appimage-extract merginmaps.desktop` y comprobar `StartupWMClass=Input`.
3. Arranque desde la terminal con el perfil de pruebas: sesión y proyectos conservados.
4. Entrada temporal del menú apuntando a la imagen r2: lanzamiento, icono y agrupación en
   Plank.

## Pendiente

- Aceleración GPU en Wayland y XWayland: etapa 9 (otras distribuciones y entornos gráficos).
  `glxinfo -B` en la sesión Wayland no se ejecutó.
- Portapapeles bidireccional: sin validar en ninguna plataforma.
- Entrada de texto en Wayland (acentos, ñ, ibus): sin validar. En X11, confirmada.
- Audio (6D.4, cerrada): `QT_AUDIO_BACKEND=pulseaudio` ya está en el AppRun de la alfa.
  `libspa-journal` → libsystemd del anfitrión pasa al inventario de 6D.5. Validación en otras
  plataformas: etapa 9. Mejoras del lanzador: 3 observaciones, antes de reutilizarlo.
- Bluetooth: backend Dummy (qtconnectivity se compiló sin BlueZ). Se tratará en la etapa 6F.
- `libcap.so.2` y `libffi.so.8` se resuelven desde el anfitrión (6D.5, beta). El aviso
  `QGIS_PREFIX_PATH` es informativo (6D.1).
- 6C.2: cerrada. Integración en la cadena de construcción y las dos observaciones de la
  reversión: etapa 8. 6G (traducciones de Qt y QGIS):
  pendiente de evaluar el coste de recompilación. ICU: no autorizado.
- Identidad desktop y aviso del portal (`Connection already associated with an application
  ID`, que aparece en todos los modos): pendiente de una intervención de integración.
  `libqxdgdesktopportal` y `libqsvgicon`: observaciones pendientes.
- Variables `QSG_RHI_BACKEND` y `QT_XCB_GL_INTEGRATION`: no se fijan en el AppRun (D3). Se
  reconsideran si la validación en Mint muestra problemas de dibujo.
- Alfa interna: técnicamente cerrada con r2 (`6040f90e…1e72`); A1 y regresión aprobados.
  El cierre no autoriza la distribución pública del ejecutable.
- Antes de cualquier distribución pública:
  - Seguridad: credenciales en texto plano (llavero o advertencia explícita); OpenSSL (6E);
    certificados raíz (6D.3); profundidad de `bin/` o parche de `qgisbuildpath.txt`
    (riesgo `TMPDIR`); firma de la imagen.
  - Licencias: código fuente correspondiente (GPL); revisar los avisos de vcpkg
    (sobreinclusivos) y los de las bibliotecas del sistema empaquetadas; marca y nombre.
  - Compatibilidad: Wayland, otras distribuciones y entornos (etapa 9); `libcap.so.2` y
    `libffi.so.8` del anfitrión (6D.5); Bluetooth (6F); traducciones (6G).
  - Proceso: generación en CI, generación sin red y reproducibilidad independiente de
    HEAD.
