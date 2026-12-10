<p align="right">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/images/geoavila-horizontal-principal-oscura.svg">
    <img src="docs/images/geoavila-horizontal-principal-clara.svg" height="28" alt="GEOAVILA">
  </picture>
</p>

# Mergin Maps for Linux — AppImage

**An independent, native Linux port and portable packaging project for Mergin Maps.**

English · [Español](README.es.md)

![Status: internal alpha](https://img.shields.io/badge/status-internal%20alpha-informational) ![Platform: Linux x86_64](https://img.shields.io/badge/platform-Linux%20x86__64-lightgrey) ![Package: AppImage](https://img.shields.io/badge/package-AppImage-lightgrey)

<p align="center">
  <a href="docs/images/06-maximized.webp"><img src="docs/images/06-maximized.webp" alt="Maximized Mergin Maps window on Linux Mint showing a stream with its buffer zone, restoration areas, the Lomas Norte polygon and control points over OpenStreetMap"></a>
</p>
<p align="center"><sub>Basemap: <a href="https://www.openstreetmap.org/copyright">© OpenStreetMap contributors</a>. Synthetic vector data from a demo project.</sub></p>

## Overview

This project explores how to bring the Mergin Maps field data collection workflow to the Linux desktop through a native build and a portable AppImage, without requiring an Android emulator.

The goal is to make it possible to work with QGIS projects, collect geospatial data, use configured forms and synchronize changes with a Mergin Maps server from a Linux desktop application.

This is an independent community project, not an official Mergin Maps distribution. It builds on the work of the upstream developers rather than replacing or reimplementing their application.

## Project status

The first internal alpha milestone, `v0.1.0-alpha`, was completed on December 9, 2026. The r2 AppImage was validated on Linux Mint 22.3 with Cinnamon under X11, using an isolated test profile and a Mergin Maps Community Edition server.

| Item | Validated configuration |
| --- | --- |
| Upstream application | Mergin Maps mobile 2026.4.2 |
| Architecture | x86_64 |
| Package | AppImage, approximately 128 MiB |
| Build environment | Ubuntu 24.04-based Docker environment |
| Desktop environment | Linux Mint 22.3 / Cinnamon / X11 |
| Distribution status | Internal alpha; no public binary release |

The source milestone and tested binary are distinct artifacts. The tested r2 binary predates the final build-script validation fixes; the binary was intentionally preserved unchanged. The corrected script has been tested in isolation, not through a complete new packaging run.

## Validated capabilities

- Native application launch, session persistence and project downloads.
- Map rendering with raster basemaps and vector layers.
- Point, line and polygon digitization, including snapping.
- QGIS forms, dependent value lists, expressions and geometry calculations.
- Photo attachments and relative file paths.
- Bidirectional synchronization with Mergin Maps CE, checked with QGIS and Android.
- Capture sound, external links and desktop launcher integration.
- Window grouping in Plank and maximized desktop operation.

These results describe the tested workflows, not a guarantee of compatibility with every QGIS project, server or Linux distribution.

## Screenshots

Real screenshots of the r2 AppImage on Linux Mint 22.3 with Cinnamon (X11), taken with an isolated test profile and a synthetic environmental monitoring project.

### Desktop integration

The AppImage runs as a native desktop window, with its launcher icon and window grouping in Plank.

<p align="center">
  <a href="docs/images/01-desktop.webp"><img src="docs/images/01-desktop.webp" alt="Mergin Maps window on the Cinnamon desktop with the map of the demo project and its icon in the Plank dock"></a>
</p>
<p align="center"><sub>Basemap: <a href="https://www.openstreetmap.org/copyright">© OpenStreetMap contributors</a>. Synthetic vector data from a demo project.</sub></p>

### Map and monitoring stations

Monitoring stations are shown at scales of 1:25,000 or larger, alongside the stream, its buffer zone and the restoration areas.

<p align="center">
  <a href="docs/images/06b-maximized-stations.webp"><img src="docs/images/06b-maximized-stations.webp" alt="Maximized map showing monitoring stations along a stream and inside two restoration areas, with control points"></a>
</p>
<p align="center"><sub>Basemap: <a href="https://www.openstreetmap.org/copyright">© OpenStreetMap contributors</a>. Synthetic vector data from a demo project.</sub></p>

### Forms

QGIS forms with sections, value relations and lists filtered by a previous answer.

<p align="center">
  <a href="docs/images/03a-form-identify.webp"><img src="docs/images/03a-form-identify.webp" width="32%" alt="Identification panel of station EM-04 over the map"></a>
  <a href="docs/images/03b-form-edit.webp"><img src="docs/images/03b-form-edit.webp" width="32%" alt="Edit form with identification and measurement sections"></a>
  <a href="docs/images/03c-form-list.webp"><img src="docs/images/03c-form-list.webp" width="32%" alt="Dependent list of parameters filtered by the soil component"></a>
</p>
<p align="center"><sub>Basemap: <a href="https://www.openstreetmap.org/copyright">© OpenStreetMap contributors</a>. Synthetic vector data from a demo project.</sub></p>

### Field survey workflow

Map view, polygon digitizing and photo evidence attached to a feature.

<p align="center">
  <a href="docs/images/02-map.webp"><img src="docs/images/02-map.webp" width="32%" alt="Map with stations, control points, a stream and its buffer zone"></a>
  <a href="docs/images/04-capture.webp"><img src="docs/images/04-capture.webp" width="32%" alt="Polygon being digitized with the capture crosshair and editing tools"></a>
  <a href="docs/images/05-photo.webp"><img src="docs/images/05-photo.webp" width="32%" alt="Feature form with measurement fields and an attached photo of a dry ravine"></a>
</p>
<p align="center"><sub>Basemap: <a href="https://www.openstreetmap.org/copyright">© OpenStreetMap contributors</a>. Synthetic vector data from a demo project. The attached photo is an illustrative AI-generated image.</sub></p>

## Technical approach

The project uses a pinned upstream source revision and dependency baseline. A containerized build produces the native application and its dependencies. Linux-specific patches, relative library search paths, bundled Qt plugins and geospatial resources are used to assemble a portable runtime.

```mermaid
flowchart TD
    A[Pinned upstream source and dependencies] --> B[Containerized native build]
    B --> C[Linux patches and portable runtime]
    C --> D[Validated install tree]
    D --> E[AppDir assembly and integrity checks]
    E --> F[AppImage x86_64]
    F --> G[Linux desktop and isolated test profile]
    G --> H[Mergin Maps CE synchronization]
```

Key components include Qt 6, QGIS, PROJ and GDAL. The AppImage bundles application dependencies while retaining selected host-system libraries and desktop services. It is not a fully isolated sandbox.

## Validation

A synthetic environmental monitoring project was used to test capture, forms, photos and synchronization across the AppImage, QGIS and Android.

A coordinate-control test compared a newly captured and synchronized WGS 84 point with a reference observation associated with a UTM zone 18S control point.

| Component | Absolute difference | Acceptance tolerance |
| --- | ---: | ---: |
| Longitude | 2.88 × 10⁻¹⁰° | 1 × 10⁻⁸° |
| Latitude | 1.04 × 10⁻¹⁰° | 1 × 10⁻⁸° |

The approximate horizontal discrepancy was 0.034 mm. This measures numerical agreement between stored geometries in this test, not GNSS or field survey accuracy.

See [the technical validation and portability report](docs/portability-status.md) (Spanish) for the test scope, findings and outstanding issues.

## Repository structure

```text
assets/       Desktop launcher, icon and Qt configuration
docker/      Containerized build environment
docs/        Source pins, checksums and technical findings
patches/     Linux-specific upstream changes
scripts/     Runtime launcher, packaging and portability utilities
```

`scripts/patch_binary.py` belongs to an early experimental approach, later abandoned in favour of building from source. It is not part of the validated packaging process.

## Build and packaging

This repository contains the project-specific patches, build environment and packaging utilities. It does not contain the compiled application, dependency cache or private test data.

The build environment is defined in [docker/Dockerfile](docker/Dockerfile). Upstream and dependency pins are recorded in [docs/upstream-commit.txt](docs/upstream-commit.txt) and [docs/VCPKG_BASELINE](docs/VCPKG_BASELINE).

The [packaging script](scripts/build-appimage.sh) assembles an AppImage from the previously prepared and validated install tree. It is not a complete from-scratch build command and requires the corresponding manifests, dependencies and packaging tools to exist locally.

Complete standalone build instructions and independent reproducibility remain future work. No public installation or download is offered at this stage.

## Known limitations and roadmap

Before a public binary release, the project needs further work on credential storage, cryptographic dependencies, runtime path security, certificate handling, distribution licensing and branding, and testing across Linux distributions and display servers.

Additional work includes automated builds, reproducibility independent of Git HEAD, broader geospatial format and transformation testing, and evaluation of translations and optional hardware integration.

The alpha milestone is a working technical proof of concept, not a production-ready release.

## Upstream and licensing

This project builds on [Mergin Maps mobile](https://github.com/MerginMaps/mobile), QGIS, Qt, PROJ, GDAL and the AppImage ecosystem. Credit for the original application and its functionality belongs to the upstream developers and contributors.

See [LICENSE](LICENSE) for the repository's license. Upstream components and bundled dependencies retain their applicable licenses. A complete binary distribution compliance review remains pending.

Mergin Maps and its logo belong to their respective owners and are used solely to identify the original application. This is an independent project and is not officially affiliated with or endorsed by Mergin Maps.

## Maintainer

**Angel Avila Arauco — GEOAVILA**

Independent GIS specialist and developer. This project combines geospatial workflows, Linux application portability and open-source engineering.
