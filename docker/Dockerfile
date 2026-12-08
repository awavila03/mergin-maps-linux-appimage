# syntax=docker/dockerfile:1
#
# Build environment for Mergin Maps Mobile 2026.4.2 (Linux x86_64, Release).
#
# Mirrors the upstream CI (.github/workflows/linux.yml, runs-on: ubuntu-24.04)
# without private credentials or upstream binary caches.
#
# The image contains tools only. Sources, vcpkg, caches and build output live
# on the host and are mounted at /work at run time.

# ubuntu:24.04, multi-arch index digest (Docker Hub, last updated 2026-12-03)
FROM ubuntu:24.04@sha256:168a88cc61bdd95c8f871e3903d4e0a525e340c2b28a70dadd6d1503ecc7c391

ARG DEBIAN_FRONTEND=noninteractive

# Same version as the upstream workflow (env.CMAKE_VERSION).
# Checksum from the official cmake-4.3.2-SHA-256.txt, matching the GitHub
# release asset digest.
ARG CMAKE_VERSION=4.3.2
ARG CMAKE_SHA256=791ae3604841ca03cb3889a3ad89165346e4b180ae3448efd4b0caa9ef46d245

# Ninja publishes no checksums for v1.12.1. It is built from the source of the
# official tag and verified against the commit the tag points to.
ARG NINJA_VERSION=1.12.1
ARG NINJA_COMMIT=2daa09ba270b0a43e1929d29b073348aa985dfaa

# UID/GID of the host user, so files written to /work belong to that user.
ARG USER_UID=1000
ARG USER_GID=1000

# ---------------------------------------------------------------------------
# System packages
# ---------------------------------------------------------------------------
# Toolchain and tools vcpkg expects from the system on Linux:
#   build-essential  GCC 13 (Ubuntu 24.04 default), make, libc headers
#   git curl zip unzip tar ca-certificates pkg-config  vcpkg requirements
#   autoconf automake libtool autoconf-archive autopoint  autotools-based ports
#   bison flex       QGIS port (vcpkg does not download them on Linux)
#   gperf nasm libltdl-dev  listed by upstream (linux.yml)
#   python3 python3-venv  meson ports and x_vcpkg_get_python_packages (venv)
#   ccache           compiler launcher for the app (CMAKE_CXX_COMPILER_LAUNCHER)
#
# X11/XCB, OpenGL/GLX, EGL and Wayland: qtbase uses the system libraries; the
# vcpkg "opengl" and "egl" ports are empty on Linux. The package list matches
# linux.yml and the warning in the qtbase port. libxcb-glx0-dev (matched by the
# regex) and libgl-dev/libglx-dev are needed for the xcb GLX integration plugin.
# Wayland: the manifest asks for qtbase[wayland] on Linux.
#
# Multimedia: none from the system. vcpkg builds pulseaudio, pipewire (client),
# alsa, dbus and ffmpeg from source.
#
# Left out on purpose: mono-complete (upstream NuGet cache), lcov and xvfb
# (tests and coverage), libgstreamer-* (runtime libraries; the gstreamer
# feature is not enabled), libfuse2t64 (AppImage packaging, a later stage),
# patchelf (vcpkg downloads its own pinned copy).
RUN apt-get update \
 && apt-get install -y --no-install-recommends \
      build-essential \
      git curl ca-certificates zip unzip tar pkg-config file xz-utils gettext \
      autoconf automake libtool autoconf-archive autopoint \
      bison flex gperf nasm libltdl-dev \
      python3 python3-venv \
      ccache \
      '^libxcb.*-dev' libx11-xcb-dev libxrender-dev libxi-dev libxrandr-dev \
      libxkbcommon-dev libxkbcommon-x11-dev \
      libgl-dev libglx-dev libegl-dev libegl1-mesa-dev libglu1-mesa-dev \
      libwayland-dev libwayland-egl-backend-dev wayland-protocols \
 && rm -rf /var/lib/apt/lists/*

# ---------------------------------------------------------------------------
# CMake (official Kitware binary, checksum verified)
# ---------------------------------------------------------------------------
RUN set -eux; \
    curl -fsSL -o /tmp/cmake.tar.gz \
      "https://github.com/Kitware/CMake/releases/download/v${CMAKE_VERSION}/cmake-${CMAKE_VERSION}-linux-x86_64.tar.gz"; \
    echo "${CMAKE_SHA256}  /tmp/cmake.tar.gz" | sha256sum -c -; \
    mkdir -p /opt/cmake; \
    tar -xzf /tmp/cmake.tar.gz -C /opt/cmake --strip-components=1; \
    rm /tmp/cmake.tar.gz; \
    for b in cmake ctest cpack; do ln -s "/opt/cmake/bin/$b" "/usr/local/bin/$b"; done

# ---------------------------------------------------------------------------
# Ninja (official tag, commit verified, built from source)
# ---------------------------------------------------------------------------
RUN set -eux; \
    git clone --depth 1 --branch "v${NINJA_VERSION}" \
      https://github.com/ninja-build/ninja.git /tmp/ninja; \
    test "$(git -C /tmp/ninja rev-parse HEAD)" = "${NINJA_COMMIT}"; \
    cd /tmp/ninja; \
    python3 configure.py --bootstrap; \
    install -m 0755 ninja /usr/local/bin/ninja; \
    cd /; rm -rf /tmp/ninja

# Check that the toolchain has the approved versions
RUN set -eux; \
    test "$(gcc -dumpversion | cut -d. -f1)" = "13"; \
    test "$(g++ -dumpversion | cut -d. -f1)" = "13"; \
    cmake --version | head -n1 | grep -qx "cmake version ${CMAKE_VERSION}"; \
    test "$(ninja --version)" = "${NINJA_VERSION}"

# ---------------------------------------------------------------------------
# Unprivileged user with the host UID/GID
# ---------------------------------------------------------------------------
# ubuntu:24.04 ships a user "ubuntu" with UID/GID 1000. Remove whichever
# user/group holds the requested IDs, then create "builder".
RUN set -eux; \
    if existing_user="$(getent passwd "${USER_UID}" | cut -d: -f1)" && [ -n "${existing_user}" ]; then \
      userdel -r "${existing_user}"; \
    fi; \
    if existing_group="$(getent group "${USER_GID}" | cut -d: -f1)" && [ -n "${existing_group}" ]; then \
      groupdel "${existing_group}"; \
    fi; \
    groupadd -g "${USER_GID}" builder; \
    useradd -m -u "${USER_UID}" -g "${USER_GID}" -s /bin/bash builder

# ---------------------------------------------------------------------------
# Build environment (paths under /work are host volumes)
# ---------------------------------------------------------------------------
ENV LANG=C.UTF-8 \
    VCPKG_ROOT=/work/cache/vcpkg \
    VCPKG_DOWNLOADS=/work/cache/vcpkg-downloads \
    VCPKG_DEFAULT_BINARY_CACHE=/work/cache/vcpkg-binary \
    VCPKG_BINARY_SOURCES="clear;files,/work/cache/vcpkg-binary,readwrite" \
    VCPKG_DISABLE_METRICS=1 \
    VCPKG_MAX_CONCURRENCY=4 \
    CMAKE_BUILD_PARALLEL_LEVEL=4 \
    CMAKE_GENERATOR=Ninja \
    CCACHE_DIR=/work/cache/ccache \
    CCACHE_MAXSIZE=5G \
    CCACHE_BASEDIR=/work

USER builder
WORKDIR /work
