#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
output="${1:-release}"
mkdir -p "$output"
./build.command .build/OpenWall.app
stage="$(mktemp -d /tmp/openwall-dmg.XXXXXX)"
trap 'rm -rf "$stage"' EXIT
ditto --norsrc .build/OpenWall.app "$stage/OpenWall.app"
ln -s /Applications "$stage/Applications"
cp LICENSE "$stage/LICENSE.txt"
hdiutil create -volname OpenWall -srcfolder "$stage" -ov -format UDZO "$output/OpenWall-macOS-arm64.dmg"
