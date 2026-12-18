#!/bin/bash
# Builds a release and its signed update feed in build/release.
# Add --publish to upload both to GitHub, once this commit is pushed. Installed copies will then offer the update.
# They look at the latest release, which GitHub never takes from pre-releases, so even a beta is a normal release.
# Before each release, raise MARKETING_VERSION and CURRENT_PROJECT_VERSION, and write docs/releases/<version>.md.
set -euo pipefail
cd "$(dirname "$0")/.."
repository=rollokd/statics
tools=build/SourcePackages/artifacts/sparkle/Sparkle/bin
folder=build/release

scripts/package.sh
plist=build/Build/Products/Release/Statics.app/Contents/Info.plist
version=$(plutil -extract CFBundleShortVersionString raw "$plist")
notes=docs/releases/$version.md
[ -f "$notes" ] || { echo "Write $notes first."; exit 1; }
# An app with another key could never update again.
key=$("$tools/generate_keys" --account statics -p)
[ "$(plutil -extract SUPublicEDKey raw "$plist")" = "$key" ] || { echo "The app's update key isn't the one in this keychain."; exit 1; }

rm -rf "$folder"
mkdir -p "$folder"
cp build/Statics.dmg "$folder/Statics.dmg"
cp "$notes" "$folder/Statics.md"
"$tools/generate_appcast" --account statics --embed-release-notes \
    --download-url-prefix "https://github.com/$repository/releases/download/v$version/" "$folder"
echo "Statics $version is in $folder"

if [ "${1:-}" = --publish ]; then
    [ -z "$(git status --porcelain)" ] || { echo "Commit your changes first."; exit 1; }
    gh release create "v$version" "$folder/Statics.dmg" "$folder/appcast.xml" --repo "$repository" --target "$(git rev-parse HEAD)" --title "Statics $version" --notes-file "$notes"
fi
