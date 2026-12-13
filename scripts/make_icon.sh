#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
swift build --product Gumpli -j "${JOBS:-4}"
BIN="$(swift build --show-bin-path)/Gumpli"
"$BIN" --render-icons packaging/Gumpli.iconset
iconutil -c icns packaging/Gumpli.iconset -o packaging/Gumpli.icns
mkdir -p iOS/Assets.xcassets/AppIcon.appiconset
cp packaging/Gumpli.iconset/icon_512x512@2x.png iOS/Assets.xcassets/AppIcon.appiconset/Gumpli.png
