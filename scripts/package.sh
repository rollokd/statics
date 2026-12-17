#!/bin/bash
# Builds the Release app and puts it in build/statics.dmg.
# The result isn't notarized, so other Macs will refuse to open it until signing is set up.
set -euo pipefail
cd "$(dirname "$0")/.."
xcodebuild -project statics.xcodeproj -scheme statics -configuration Release -derivedDataPath build -quiet build
app=build/Build/Products/Release/statics.app
codesign --verify --strict "$app"
folder=$(mktemp -d)
trap 'rm -rf "$folder"' EXIT
cp -R "$app" "$folder/"
ln -s /Applications "$folder/Applications"
hdiutil create -quiet -volname statics -srcfolder "$folder" -format ULFO -ov build/statics.dmg
echo "build/statics.dmg"
