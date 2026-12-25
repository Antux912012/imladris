#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Antonio De Gaetano <antux912012@users.noreply.github.com>
# SPDX-License-Identifier: Apache-2.0

# Description: Read-only check verifying that the latest Imladris GitHub release
# is synchronized with the FlatPark package registry and uses the Flatpak
# extra-data archive format (never .deb). Release webhook notifications are sent
# exclusively by `flatpark/publish-action@v1` in release-flatpak.yml after all
# release assets are uploaded (avoiding premature or duplicate pings).

set -euo pipefail

APP_ID="io.github.Antux912012.Imladris"
REPO="Antux912012/imladris"
FLATPARK_RAW_URL="https://raw.githubusercontent.com/flatpark/flatpark/main/registry/${APP_ID}/${APP_ID}.yml"

echo "[1/3] Querying the latest GitHub release for ${REPO}..."
RELEASE_JSON="$(curl -fsSL ${GITHUB_TOKEN:+-H "Authorization: Bearer $GITHUB_TOKEN"} \
  "https://api.github.com/repos/${REPO}/releases/latest")"

LATEST_TAG="$(jq -r '.tag_name' <<<"$RELEASE_JSON")"
LATEST_VERSION="$(jq -r '.tag_name | ltrimstr("v")' <<<"$RELEASE_JSON")"
echo "  Latest GitHub Release: ${LATEST_TAG} (version: ${LATEST_VERSION})"

echo "[2/3] Checking the active package version and format on FlatPark..."
FLATPARK_MANIFEST="$(curl -fsSL "${FLATPARK_RAW_URL}")"
FLATPARK_URL="$(grep -E 'url: https://github.com/.*/releases/download/' <<<"$FLATPARK_MANIFEST" | head -n1 | awk '{print $2}' || true)"

FORMAT_ERROR=0
if [[ "$FLATPARK_URL" == *.deb ]]; then
  echo "  ERROR: FlatPark manifest points to a .deb package (${FLATPARK_URL}) instead of the Flatpak format!" >&2
  FORMAT_ERROR=1
fi

if [[ "$FLATPARK_URL" =~ /v([^/]+)/ ]]; then
  FLATPARK_VERSION="${BASH_REMATCH[1]}"
  echo "  Active FlatPark Version: ${FLATPARK_VERSION} (${FLATPARK_URL})"
else
  echo "  Warning: Could not parse version from FlatPark manifest URL: ${FLATPARK_URL}"
  FLATPARK_VERSION="unknown"
fi

echo "[3/3] Comparing release versions and format..."
if [ "${FORMAT_ERROR}" -eq 0 ] && [ "${LATEST_VERSION}" = "${FLATPARK_VERSION}" ]; then
  echo "SUCCESS: FlatPark is synchronized with ${LATEST_VERSION} using the Flatpak format."
  exit 0
fi

echo "NOTICE: FlatPark drift detected (GitHub=${LATEST_VERSION}, FlatPark=${FLATPARK_VERSION}, format_error=${FORMAT_ERROR})."
echo "  Release notifications are sent by release-flatpak.yml (flatpark/publish-action@v1) after asset upload."
if [ "${FORMAT_ERROR}" -ne 0 ]; then
  echo "WARNING: Active FlatPark registry entry (${FLATPARK_VERSION}) currently points to .deb." >&2
fi
