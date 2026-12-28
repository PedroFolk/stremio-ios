#!/usr/bin/env bash
# Builds Frameworks/TorrentEngine.xcframework (static, module TorrentEngine) for iOS.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"
MOBILE_VERSION="v0.0.0-20261210021432-8278c22f72ca"

export PATH="$(go env GOPATH)/bin:${PATH}"

if ! command -v gomobile >/dev/null 2>&1; then
	go install "golang.org/x/mobile/cmd/gomobile@${MOBILE_VERSION}"
fi
if ! command -v gobind >/dev/null 2>&1; then
	go install "golang.org/x/mobile/cmd/gobind@${MOBILE_VERSION}"
fi

mkdir -p "${ROOT}/Frameworks"
rm -rf "${ROOT}/Frameworks/TorrentEngine.xcframework"

cd "${SCRIPT_DIR}"
gomobile bind \
	-target=ios \
	-iosversion=18.0 \
	-tags nosqlite,nowebtorrent,purego_utp \
	-trimpath \
	-ldflags='-s -w' \
	-o "${ROOT}/Frameworks/TorrentEngine.xcframework" \
	.

echo "Built ${ROOT}/Frameworks/TorrentEngine.xcframework"
