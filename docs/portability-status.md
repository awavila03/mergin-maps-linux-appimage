# Estado de la portabilidad Linux (etapas 6A–6D.4)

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

## Pendiente

- Aceleración GPU en Wayland y XWayland: etapa 9 (otras distribuciones y entornos gráficos).
  `glxinfo -B` en la sesión Wayland no se ejecutó.
- Portapapeles bidireccional: sin validar en ninguna plataforma.
- Entrada de texto en Wayland (acentos, ñ, ibus): sin validar. En X11, confirmada.
- Audio (6D.4, cerrada): `QT_AUDIO_BACKEND=pulseaudio` se fijará en el AppRun en la etapa 7.
  `libspa-journal` → libsystemd del anfitrión pasa al inventario de 6D.5. Validación en otras
  plataformas: etapa 9. Mejoras del lanzador: 3 observaciones, antes de reutilizarlo.
- Bluetooth: backend Dummy (qtconnectivity se compiló sin BlueZ). Se tratará en la etapa 6F.
- `libcap.so.2` y `libffi.so.8` se resuelven desde el anfitrión. Aviso `QGIS_PREFIX_PATH`
  (etapa 6D).
- 6C.2: cerrada. Integración en la cadena de construcción y las dos observaciones de la
  reversión: etapa 8. 6G (traducciones de Qt y QGIS):
  pendiente de evaluar el coste de recompilación. ICU: no autorizado.
- Identidad desktop y aviso del portal (`Connection already associated with an application
  ID`, que aparece en todos los modos): pendiente de una intervención de integración.
  `libqxdgdesktopportal` y `libqsvgicon`: observaciones pendientes.
- Variables `QSG_RHI_BACKEND` y `QT_XCB_GL_INTEGRATION`: la prueba A/B en X11 no muestra que
  sean necesarias; la decisión se tomará en el AppRun.
