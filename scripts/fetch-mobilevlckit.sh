#!/usr/bin/env bash
# Downloads the official MobileVLCKit binary, verifies its SHA-256 and installs
# Frameworks/MobileVLCKit.xcframework (a dynamic framework, embedded by project.yml).
#
# Usage: scripts/fetch-mobilevlckit.sh [--force]
set -euo pipefail

VERSION="3.7.5"
URL="https://download.videolan.org/pub/cocoapods/prod/MobileVLCKit-3.7.5-a213fd11-6de05adc.tar.xz"
SHA256="a76f7a6cfcde4209b56f943e6e18400659d8a7a93ff482f8b1d059468d11e6be"

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
DEST_DIR="$ROOT/Frameworks"
DEST="$DEST_DIR/MobileVLCKit.xcframework"

if [[ "${1:-}" != "--force" && -f "$DEST/Info.plist" ]]; then
  echo "MobileVLCKit.xcframework already present at $DEST (use --force to refetch)"
  exit 0
fi

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
ARCHIVE="$WORK/MobileVLCKit.tar.xz"

echo "Downloading MobileVLCKit $VERSION..."
curl --fail --location --silent --show-error --retry 3 --output "$ARCHIVE" "$URL"

if command -v shasum >/dev/null 2>&1; then
  ACTUAL="$(shasum -a 256 "$ARCHIVE" | awk '{print $1}')"
else
  ACTUAL="$(sha256sum "$ARCHIVE" | awk '{print $1}')"
fi
if [[ "$ACTUAL" != "$SHA256" ]]; then
  echo "error: SHA-256 mismatch for MobileVLCKit archive" >&2
  echo "  expected $SHA256" >&2
  echo "  actual   $ACTUAL" >&2
  exit 1
fi
echo "SHA-256 verified."

mkdir -p "$WORK/extract"
tar -xJf "$ARCHIVE" -C "$WORK/extract"
SRC="$WORK/extract/MobileVLCKit-binary/MobileVLCKit.xcframework"
if [[ ! -f "$SRC/Info.plist" ]]; then
  echo "error: MobileVLCKit-binary/MobileVLCKit.xcframework not found in archive" >&2
  exit 1
fi

mkdir -p "$DEST_DIR"
rm -rf "$DEST"
mv "$SRC" "$DEST"
echo "Installed $DEST"
