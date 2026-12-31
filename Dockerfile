# SPDX-FileCopyrightText: 2026 Antonio De Gaetano <antux912012@users.noreply.github.com>
# SPDX-License-Identifier: Apache-2.0
#
# Reproducible container build for Imladris v0.49.0 (Podman & Docker)
# Build:   podman build -t imladris-builder .   (or docker build -t imladris-builder .)
# Extract: podman run --rm -v ./dist:/dist imladris-builder cp /out/imladris /dist/

FROM fedora:latest AS toolchain

RUN dnf -y update && \
    dnf -y install \
      gcc \
      gcc-c++ \
      meson \
      ninja-build \
      vala \
      flatpak \
      flatpak-builder \
      rpm-build \
      pkgconfig \
      desktop-file-utils \
      libappstream-glib \
      appstream \
      gtk4-devel \
      libadwaita-devel \
      gtksourceview5-devel \
      webkitgtk6.0-devel \
      vte291-gtk4-devel \
      openssl-devel \
      libsecret-devel \
      libsoup3-devel \
      json-glib-devel \
      sqlite-devel \
      libgee-devel \
      glib2-devel \
      bubblewrap \
      R-core \
      python3 \
      git && \
    dnf clean all

FROM toolchain AS builder

WORKDIR /src
COPY . .

RUN meson setup build-release --buildtype=release --prefix=/usr && \
    meson compile -C build-release && \
    GSETTINGS_BACKEND=memory meson test -C build-release --print-errorlogs && \
    DESTDIR=/out meson install -C build-release

FROM scratch AS artifacts
COPY --from=builder /out /
