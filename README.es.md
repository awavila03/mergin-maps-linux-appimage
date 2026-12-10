<p align="right">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/images/geoavila-horizontal-principal-oscura.svg">
    <img src="docs/images/geoavila-horizontal-principal-clara.svg" height="28" alt="GEOAVILA">
  </picture>
</p>

# Mergin Maps para Linux — AppImage

**Proyecto independiente de adaptación nativa y empaquetado portátil de Mergin Maps para Linux.**

[English](README.md) · Español

![Estado: alfa interna](https://img.shields.io/badge/estado-alfa%20interna-informational) ![Plataforma: Linux x86_64](https://img.shields.io/badge/plataforma-Linux%20x86__64-lightgrey) ![Paquete: AppImage](https://img.shields.io/badge/paquete-AppImage-lightgrey)

<p align="center">
  <a href="docs/images/06-maximized.webp"><img src="docs/images/06-maximized.webp" alt="Ventana maximizada de Mergin Maps en Linux Mint con una quebrada y su zona de amortiguamiento, áreas de restauración, el polígono Lomas Norte y puntos de control sobre OpenStreetMap"></a>
</p>
<p align="center"><sub>Mapa base: <a href="https://www.openstreetmap.org/copyright">© Colaboradores de OpenStreetMap</a>. Datos vectoriales sintéticos de un proyecto demostrativo.</sub></p>

## Descripción

Este proyecto explora cómo llevar el flujo de captura de datos de campo de Mergin Maps al escritorio Linux mediante una compilación nativa y un paquete AppImage portátil, sin necesidad de utilizar un emulador de Android.

El objetivo es trabajar con proyectos QGIS, capturar información geográfica, utilizar formularios configurados y sincronizar cambios con un servidor Mergin Maps desde una aplicación de escritorio Linux.

Se trata de una iniciativa independiente de la comunidad, no de una distribución oficial de Mergin Maps. Parte del trabajo de sus desarrolladores originales, sin sustituir ni reimplementar la aplicación.

## Estado del proyecto

El primer hito de alfa interna, `v0.1.0-alpha`, se completó el 9 de diciembre de 2026. El AppImage r2 fue validado en Linux Mint 22.3 con Cinnamon sobre X11, utilizando un perfil experimental aislado y un servidor Mergin Maps Community Edition.

| Elemento | Configuración validada |
| --- | --- |
| Aplicación original | Mergin Maps mobile 2026.4.2 |
| Arquitectura | x86_64 |
| Paquete | AppImage de aproximadamente 128 MiB |
| Entorno de compilación | Docker basado en Ubuntu 24.04 |
| Entorno de escritorio | Linux Mint 22.3 / Cinnamon / X11 |
| Estado de distribución | Alfa interna; sin distribución pública del binario |

El hito del código fuente y el ejecutable probado son artefactos distintos. El binario r2 se generó antes de las últimas correcciones de validación del script de empaquetado y se conservó intacto deliberadamente. El script corregido se probó de forma aislada, sin ejecutar nuevamente todo el empaquetado.

## Capacidades validadas

- Arranque nativo, persistencia de sesión y descarga de proyectos.
- Visualización de mapas base ráster y capas vectoriales.
- Digitalización de puntos, líneas y polígonos, incluido el autoensamblado (snapping).
- Formularios QGIS, listas dependientes, expresiones y cálculos geométricos.
- Fotografías adjuntas y rutas relativas de archivos.
- Sincronización bidireccional con Mergin Maps CE, comprobada con QGIS y Android.
- Sonido durante la captura, enlaces externos e integración con el lanzador del escritorio.
- Agrupación de ventanas en Plank y funcionamiento en vista maximizada.

Estos resultados describen los flujos probados, no garantizan la compatibilidad con todos los proyectos QGIS, servidores o distribuciones Linux.

## Capturas de pantalla

Capturas reales del AppImage r2 en Linux Mint 22.3 con Cinnamon (X11), tomadas con un perfil de pruebas aislado y un proyecto sintético de monitoreo ambiental.

### Integración con el escritorio

El AppImage se ejecuta como una ventana nativa del escritorio, con su icono en el lanzador y la agrupación de ventanas en Plank.

<p align="center">
  <a href="docs/images/01-desktop.webp"><img src="docs/images/01-desktop.webp" alt="Ventana de Mergin Maps en el escritorio Cinnamon con el mapa del proyecto demostrativo y su icono en el dock Plank"></a>
</p>
<p align="center"><sub>Mapa base: <a href="https://www.openstreetmap.org/copyright">© Colaboradores de OpenStreetMap</a>. Datos vectoriales sintéticos de un proyecto demostrativo.</sub></p>

### Mapa y estaciones de monitoreo

Las estaciones de monitoreo se muestran a escalas de 1:25 000 o mayores, junto a la quebrada, su zona de amortiguamiento y las áreas de restauración.

<p align="center">
  <a href="docs/images/06b-maximized-stations.webp"><img src="docs/images/06b-maximized-stations.webp" alt="Mapa maximizado con estaciones de monitoreo a lo largo de una quebrada y dentro de dos áreas de restauración, junto a puntos de control"></a>
</p>
<p align="center"><sub>Mapa base: <a href="https://www.openstreetmap.org/copyright">© Colaboradores de OpenStreetMap</a>. Datos vectoriales sintéticos de un proyecto demostrativo.</sub></p>

### Formularios

Formularios QGIS con secciones, relaciones de valores y listas filtradas por una respuesta anterior.

<p align="center">
  <a href="docs/images/03a-form-identify.webp"><img src="docs/images/03a-form-identify.webp" width="32%" alt="Panel de identificación de la estación EM-04 sobre el mapa"></a>
  <a href="docs/images/03b-form-edit.webp"><img src="docs/images/03b-form-edit.webp" width="32%" alt="Formulario de edición con las secciones de identificación y medición"></a>
  <a href="docs/images/03c-form-list.webp"><img src="docs/images/03c-form-list.webp" width="32%" alt="Lista dependiente de parámetros filtrada por el componente suelo"></a>
</p>
<p align="center"><sub>Mapa base: <a href="https://www.openstreetmap.org/copyright">© Colaboradores de OpenStreetMap</a>. Datos vectoriales sintéticos de un proyecto demostrativo.</sub></p>

### Flujo de levantamiento geográfico

Vista del mapa, digitalización de un polígono y evidencia fotográfica adjunta a una entidad.

<p align="center">
  <a href="docs/images/02-map.webp"><img src="docs/images/02-map.webp" width="32%" alt="Mapa con estaciones, puntos de control, una quebrada y su zona de amortiguamiento"></a>
  <a href="docs/images/04-capture.webp"><img src="docs/images/04-capture.webp" width="32%" alt="Polígono en digitalización con la cruz de captura y las herramientas de edición"></a>
  <a href="docs/images/05-photo.webp"><img src="docs/images/05-photo.webp" width="32%" alt="Formulario de una entidad con campos de medición y la fotografía adjunta de una quebrada seca"></a>
</p>
<p align="center"><sub>Mapa base: <a href="https://www.openstreetmap.org/copyright">© Colaboradores de OpenStreetMap</a>. Datos vectoriales sintéticos de un proyecto demostrativo. La fotografía adjunta es una imagen ilustrativa generada mediante IA.</sub></p>

## Enfoque técnico

El proyecto utiliza una revisión fijada del código original y una referencia de dependencias. La compilación en contenedor genera la aplicación nativa y sus dependencias. Los parches específicos de Linux, las rutas relativas de bibliotecas, los complementos Qt y los recursos geoespaciales incluidos permiten construir un entorno de ejecución portátil.

```mermaid
flowchart TD
    A[Codigo original y dependencias fijadas] --> B[Compilacion nativa en contenedor]
    B --> C[Parches Linux y entorno portatil]
    C --> D[Arbol de instalacion validado]
    D --> E[Ensamblado AppDir y controles de integridad]
    E --> F[AppImage x86_64]
    F --> G[Escritorio Linux y perfil experimental]
    G --> H[Sincronizacion Mergin Maps CE]
```

Los componentes principales incluyen Qt 6, QGIS, PROJ y GDAL. El AppImage incorpora dependencias de la aplicación, pero utiliza determinadas bibliotecas y servicios del sistema anfitrión. No constituye un entorno de ejecución completamente aislado (sandbox).

## Validación

Se utilizó un proyecto sintético de monitoreo ambiental para comprobar la captura, los formularios, las fotografías y la sincronización entre el AppImage, QGIS y Android.

Una prueba de control de coordenadas comparó un punto WGS 84 recién capturado y sincronizado con una observación de referencia asociada a un punto de control UTM zona 18S.

| Componente | Diferencia absoluta | Tolerancia de aceptación |
| --- | ---: | ---: |
| Longitud | 2,88 × 10⁻¹⁰° | 1 × 10⁻⁸° |
| Latitud | 1,04 × 10⁻¹⁰° | 1 × 10⁻⁸° |

La discrepancia horizontal aproximada fue de 0,034 mm. Este resultado mide la concordancia numérica entre las geometrías almacenadas en esta prueba, no la precisión GNSS ni la precisión de un levantamiento de campo.

Consulta el [informe técnico de portabilidad y validación](docs/portability-status.md) para conocer el alcance de las pruebas, los hallazgos y las cuestiones pendientes.

## Estructura del repositorio

```text
assets/       Lanzador, icono y configuración Qt
docker/       Entorno de compilación en contenedor
docs/         Versiones fijadas, sumas de comprobación y hallazgos técnicos
patches/      Modificaciones específicas de Linux
scripts/      Lanzador, empaquetado y utilidades de portabilidad
```

`scripts/patch_binary.py` corresponde a un enfoque experimental inicial, posteriormente abandonado en favor de la compilación desde código fuente. No forma parte del proceso de empaquetado validado.

## Compilación y empaquetado

Este repositorio contiene los parches específicos del proyecto, el entorno de compilación y las utilidades de empaquetado. No contiene la aplicación compilada, la caché de dependencias ni los datos privados de prueba.

El entorno de compilación se define en [docker/Dockerfile](docker/Dockerfile). Las referencias fijadas del código original y las dependencias están en [docs/upstream-commit.txt](docs/upstream-commit.txt) y [docs/VCPKG_BASELINE](docs/VCPKG_BASELINE).

El [script de empaquetado](scripts/build-appimage.sh) ensambla un AppImage a partir del árbol de instalación previamente preparado y validado. No es un comando de compilación completo desde cero y requiere los manifiestos, dependencias y herramientas de empaquetado correspondientes en el entorno local.

Las instrucciones completas de compilación autónoma y la reproducibilidad independiente quedan pendientes. En esta etapa no se ofrece una descarga ni instalación pública.

## Limitaciones y próximos pasos

Antes de distribuir públicamente el binario, se requiere continuar el trabajo sobre almacenamiento de credenciales, dependencias criptográficas, seguridad de rutas de ejecución, certificados, cumplimiento de licencias y uso de marca, y pruebas en otras distribuciones Linux y servidores gráficos.

También quedan pendientes la automatización de compilaciones, la reproducibilidad independiente de Git HEAD, pruebas más amplias de formatos y transformaciones geoespaciales, y la evaluación de traducciones e integración de hardware opcional.

La alfa es una prueba de concepto técnica funcional, no una versión lista para producción.

## Reconocimientos y licencias

El proyecto se basa en [Mergin Maps mobile](https://github.com/MerginMaps/mobile), QGIS, Qt, PROJ, GDAL y el ecosistema AppImage. El reconocimiento por la aplicación original y sus funcionalidades corresponde a sus desarrolladores y colaboradores.

Consulta [LICENSE](LICENSE) para conocer la licencia del repositorio. Los componentes originales y las dependencias incorporadas conservan sus licencias aplicables. La revisión completa de cumplimiento para distribuir el binario sigue pendiente.

Mergin Maps y su logotipo pertenecen a sus respectivos titulares. Se utilizan únicamente para identificar la aplicación original. Este proyecto es independiente y no está afiliado ni respaldado oficialmente por Mergin Maps.

## Mantenedor

**Angel Avila Arauco — GEOAVILA**

Especialista GIS y desarrollador independiente. Este proyecto combina flujos de trabajo geoespaciales, portabilidad de aplicaciones Linux e ingeniería de software libre.
