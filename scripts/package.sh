#!/bin/bash
# Builds the Release app and puts it in build/Statics.dmg.
# The result isn't notarized, so other Macs ask for "Open Anyway" in System Settings the first time.
set -euo pipefail
cd "$(dirname "$0")/.."
xcodebuild -project statics.xcodeproj -scheme statics -configuration Release -packageAuthorizationProvider netrc -derivedDataPath build -quiet build
app=build/Build/Products/Release/Statics.app
codesign --verify --strict "$app"
folder=$(mktemp -d)
trap 'rm -rf "$folder"' EXIT
cp -R "$app" "$folder/"
ln -s /Applications "$folder/Applications"
hdiutil create -quiet -volname Statics -srcfolder "$folder" -format ULFO -ov build/Statics.dmg
echo "build/Statics.dmg"
