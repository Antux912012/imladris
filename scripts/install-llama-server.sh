#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Antonio De Gaetano <antux912012@users.noreply.github.com>
# SPDX-License-Identifier: Apache-2.0
#
# Imladris: Installer & Manager for llama-server engines (Vulkan & CUDA)
set -euo pipefail

FLAVOR="${1:-vulkan}"
DEST_DIR="${XDG_DATA_HOME:-$HOME/.local/share}/imladris/bin"
mkdir -p "${DEST_DIR}"

ARCH=$(uname -m)
if [ "${ARCH}" != "x86_64" ]; then
    echo "✖ Unsupported architecture for prebuilt binary: ${ARCH}" >&2
    exit 1
fi

TMP_DIR=$(mktemp -d -t imladris-llama-XXXXXX)
trap 'rm -rf "${TMP_DIR}"' EXIT

# Resolve active nightly release tag
RELEASE_TAG="b11669"
if command -v curl >/dev/null 2>&1; then
    RESOLVED_TAG=$(curl -sL -m 6 "https://github.com/ggml-org/llama.cpp/releases/download/v0.7.0/nightly-tag.txt" 2>/dev/null | tr -d '[:space:]' || true)
    if [ -n "${RESOLVED_TAG}" ]; then
        RELEASE_TAG="${RESOLVED_TAG}"
    fi
fi

echo "--> Target engine flavor: [${FLAVOR}], release tag: [${RELEASE_TAG}]"

RELEASE_JSON=""
fetch_release_json() {
    if [ -z "${RELEASE_JSON}" ] && command -v curl >/dev/null 2>&1; then
        RELEASE_JSON=$(curl -fsSL -m 15 "https://api.github.com/repos/ggml-org/llama.cpp/releases/tags/${RELEASE_TAG}" 2>/dev/null || true)
    fi
}

resolve_expected_sha256() {
    local asset_name="$1"
    case "${asset_name}" in
        "llama-b11669-bin-ubuntu-cuda-12.8-x64.tar.gz")
            echo "4703ed1a3cd6e8504affb6cb9866f501e96d634d68a002dc9a8251c9e2819b49"
            return 0
            ;;
        "cudart-llama-b11669-bin-ubuntu-cuda-12.8-x64.tar.gz")
            echo "ab3eda89a82096bcba00b6448218c3c11eec2016b0f38d64884dc29736549f26"
            return 0
            ;;
        "llama-b11669-bin-ubuntu-vulkan-x64.tar.gz")
            echo "e8709e5ba6c1b093dea7f3de57f4aba842f9a188fba6b465782d65d6fcfa4d9f"
            return 0
            ;;
        "llama-b11669-bin-ubuntu-x64.tar.gz")
            echo "cf07c1c112d709bd67e522017471de57ed0ec8bea031d732c5422351c07f65ac"
            return 0
            ;;
    esac

    fetch_release_json
    if [ -n "${RELEASE_JSON}" ]; then
        printf '%s' "${RELEASE_JSON}" | tr '\n' ' ' | grep -oE "\"name\"[[:space:]]*:[[:space:]]*\"${asset_name}\"[^}]*\"digest\"[[:space:]]*:[[:space:]]*\"sha256:[0-9a-fA-F]{64}\"" | head -n 1 | sed -E 's/.*"sha256:([0-9a-fA-F]{64})".*/\1/' || true
    fi
}

verify_tarball_sha256() {
    local file_path="$1"
    local asset_name="$2"
    local expected
    expected=$(resolve_expected_sha256 "${asset_name}" | tr '[:upper:]' '[:lower:]' | tr -d '[:space:]')
    if [ -z "${expected}" ]; then
        echo "✖ Could not resolve expected SHA-256 digest for ${asset_name}; aborting extraction." >&2
        return 1
    fi

    local actual=""
    if command -v sha256sum >/dev/null 2>&1; then
        actual=$(sha256sum "${file_path}" | awk '{print $1}' | tr '[:upper:]' '[:lower:]')
    elif command -v shasum >/dev/null 2>&1; then
        actual=$(shasum -a 256 "${file_path}" | awk '{print $1}' | tr '[:upper:]' '[:lower:]')
    else
        echo "✖ Neither sha256sum nor shasum is available to verify ${asset_name}." >&2
        return 1
    fi

    if [ "${actual}" != "${expected}" ]; then
        echo "✖ SHA-256 verification failed for ${asset_name}: expected ${expected}, got ${actual}" >&2
        return 1
    fi
    echo "✔ Verified ${asset_name} (SHA-256: ${actual})"
}

if [ "${FLAVOR}" = "cuda" ]; then
    TARGET_SUBDIR="${DEST_DIR}/cuda"
    TARGET_BIN="${DEST_DIR}/llama-server-cuda"
    mkdir -p "${TARGET_SUBDIR}"

    CUDA_TARBALL="llama-${RELEASE_TAG}-bin-ubuntu-cuda-12.8-x64.tar.gz"
    CUDART_TARBALL="cudart-llama-${RELEASE_TAG}-bin-ubuntu-cuda-12.8-x64.tar.gz"

    URL_CUDA="https://github.com/ggml-org/llama.cpp/releases/download/${RELEASE_TAG}/${CUDA_TARBALL}"
    URL_CUDART="https://github.com/ggml-org/llama.cpp/releases/download/${RELEASE_TAG}/${CUDART_TARBALL}"

    echo "--> Downloading NVIDIA CUDA binary package: ${URL_CUDA}"
    curl -sSfL --connect-timeout 20 --max-time 1800 -o "${TMP_DIR}/cuda.tar.gz" "${URL_CUDA}"
    verify_tarball_sha256 "${TMP_DIR}/cuda.tar.gz" "${CUDA_TARBALL}"
    tar -xzf "${TMP_DIR}/cuda.tar.gz" --strip-components=1 -C "${TARGET_SUBDIR}"

    echo "--> Downloading CUDA runtime libraries: ${URL_CUDART}"
    if curl -sSfL --connect-timeout 20 --max-time 900 -o "${TMP_DIR}/cudart.tar.gz" "${URL_CUDART}" 2>/dev/null; then
        verify_tarball_sha256 "${TMP_DIR}/cudart.tar.gz" "${CUDART_TARBALL}"
        tar -xzf "${TMP_DIR}/cudart.tar.gz" --strip-components=1 -C "${TARGET_SUBDIR}" || true
    fi

    # Ensure symlinks exist
    for so in "${TARGET_SUBDIR}"/lib*.so.*.*.*; do
        [ -f "$so" ] || continue
        base="${so%.*.*}"
        major="${so%.*}"
        [ ! -e "$major" ] && ln -sf "$(basename "$so")" "$major" 2>/dev/null || true
        [ ! -e "$base" ] && ln -sf "$(basename "$major")" "$base" 2>/dev/null || true
    done

    chmod 755 "${TARGET_SUBDIR}/llama-server" 2>/dev/null || true

    # Create wrapper launcher script
    cat << 'EOF_LAUNCHER' > "${TARGET_BIN}"
#!/bin/sh
DIR="$(cd "$(dirname "$0")" && pwd)"
exec "$DIR/cuda/llama-server" "$@"
EOF_LAUNCHER
    chmod 755 "${TARGET_BIN}"
    cp -f "${TARGET_BIN}" "${DEST_DIR}/llama-server"
    echo "✔ Successfully installed NVIDIA CUDA engine to ${TARGET_SUBDIR}/llama-server"

else
    # Default: Vulkan / Universal GPU & CPU
    TARGET_SUBDIR="${DEST_DIR}/vulkan"
    TARGET_BIN="${DEST_DIR}/llama-server-vulkan"
    mkdir -p "${TARGET_SUBDIR}"

    VULKAN_TARBALL="llama-${RELEASE_TAG}-bin-ubuntu-vulkan-x64.tar.gz"
    URL_VULKAN="https://github.com/ggml-org/llama.cpp/releases/download/${RELEASE_TAG}/${VULKAN_TARBALL}"
    DOWNLOADED_ASSET="${VULKAN_TARBALL}"

    echo "--> Downloading Vulkan/Universal binary package: ${URL_VULKAN}"
    if ! curl -sSfL --connect-timeout 20 --max-time 1800 -o "${TMP_DIR}/vulkan.tar.gz" "${URL_VULKAN}" 2>/dev/null; then
        echo "--> Vulkan download failed, falling back to CPU archive..."
        CPU_TARBALL="llama-${RELEASE_TAG}-bin-ubuntu-x64.tar.gz"
        URL_CPU="https://github.com/ggml-org/llama.cpp/releases/download/${RELEASE_TAG}/${CPU_TARBALL}"
        DOWNLOADED_ASSET="${CPU_TARBALL}"
        curl -sSfL --connect-timeout 20 --max-time 1800 -o "${TMP_DIR}/vulkan.tar.gz" "${URL_CPU}"
    fi

    verify_tarball_sha256 "${TMP_DIR}/vulkan.tar.gz" "${DOWNLOADED_ASSET}"
    tar -xzf "${TMP_DIR}/vulkan.tar.gz" --strip-components=1 -C "${TARGET_SUBDIR}"

    # Ensure symlinks exist
    for so in "${TARGET_SUBDIR}"/lib*.so.*.*.*; do
        [ -f "$so" ] || continue
        base="${so%.*.*}"
        major="${so%.*}"
        [ ! -e "$major" ] && ln -sf "$(basename "$so")" "$major" 2>/dev/null || true
        [ ! -e "$base" ] && ln -sf "$(basename "$major")" "$base" 2>/dev/null || true
    done

    chmod 755 "${TARGET_SUBDIR}/llama-server" 2>/dev/null || true

    # Create wrapper launcher script
    cat << 'EOF_LAUNCHER' > "${TARGET_BIN}"
#!/bin/sh
DIR="$(cd "$(dirname "$0")" && pwd)"
exec "$DIR/vulkan/llama-server" "$@"
EOF_LAUNCHER
    chmod 755 "${TARGET_BIN}"
    cp -f "${TARGET_BIN}" "${DEST_DIR}/llama-server"
    echo "✔ Successfully installed Vulkan/Universal engine to ${TARGET_SUBDIR}/llama-server"
fi

exit 0
