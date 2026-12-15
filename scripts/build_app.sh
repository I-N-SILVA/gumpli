#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
export VERSION="${VERSION:-0.1.0}"
export BUILD="${BUILD:-1}"
CONFIGURATION="${CONFIGURATION:-debug}"
APP="packaging/Gumpli.app"
args=(-c "$CONFIGURATION" --product Gumpli -j "${JOBS:-4}")
if [[ "${UNIVERSAL:-0}" == 1 ]]; then args+=(--arch arm64 --arch x86_64); fi
swift build "${args[@]}"
BIN="$(swift build "${args[@]}" --show-bin-path)/Gumpli"
"$BIN" --render-icons packaging/Gumpli.iconset
iconutil -c icns packaging/Gumpli.iconset -o packaging/Gumpli.icns
if [[ -d "$APP" ]]; then chmod -R u+w "$APP"; rm -rf "$APP"; fi
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/Gumpli"
cp packaging/Gumpli.icns "$APP/Contents/Resources/Gumpli.icns"
cp LICENSE THIRD_PARTY_NOTICES.md "$APP/Contents/Resources/"
cp THIRD_PARTY_LICENSES/GRDB.txt "$APP/Contents/Resources/GRDB-LICENSE.txt"
for resource in .build/*/"$CONFIGURATION"/GRDB_GRDB.bundle; do
  if [[ -d "$resource" ]]; then cp -R "$resource" "$APP/Contents/Resources/"; fi
done
cp -R packaging/Resources/*.lproj "$APP/Contents/Resources/"
export GUMPLI_APP_DEST="$APP"
python3 - <<'PLIST'
import os, plistlib
from pathlib import Path
with open('packaging/Info.plist','rb') as source: info=plistlib.load(source)
info['CFBundleShortVersionString']=os.environ['VERSION']
info['CFBundleVersion']=os.environ['BUILD']
info['CFBundleIdentifier']=os.environ.get('GUMPLI_MAC_BUNDLE_ID','dev.gumpli.mac')
info['GumpliCloudEnabled']=os.environ.get('GUMPLI_CLOUD_ENABLED','NO').upper()=='YES'
info['GumpliCloudContainer']=os.environ.get('GUMPLI_CLOUD_CONTAINER','iCloud.dev.gumpli')
with open(Path(os.environ['GUMPLI_APP_DEST'])/'Contents/Info.plist','wb') as target: plistlib.dump(info,target)
PLIST
printf 'APPL????' > "$APP/Contents/PkgInfo"
codesign --force --sign - --identifier "${GUMPLI_MAC_BUNDLE_ID:-dev.gumpli.mac}" "$APP"
echo "Built $APP (local ad hoc signature; not a notarized release)"
