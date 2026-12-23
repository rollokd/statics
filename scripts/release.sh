#!/bin/bash
# Builds a release and its signed update feed in build/release.
# Add --publish to upload both to GitHub, once this commit is pushed. Installed copies will then offer the update.
# They look at the latest release, which GitHub never takes from pre-releases, so even a beta is a normal release.
# Before each release, raise MARKETING_VERSION and CURRENT_PROJECT_VERSION, and write docs/releases/<version>.md.
# It signs with the key in this Mac's keychain, or with SPARKLE_PRIVATE_KEY when that is set, as on GitHub.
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
if [ -n "${SPARKLE_PRIVATE_KEY:-}" ]; then
    # The exported key is the 32-byte Ed25519 seed. Wrapped as PKCS#8, openssl gives its public key.
    key=$( { printf 302e020100300506032b657004220420 | xxd -r -p; printf %s "$SPARKLE_PRIVATE_KEY" | base64 -d; } |
        openssl pkey -inform DER -pubout -outform DER | tail -c 32 | base64)
    signing=(--ed-key-file -)
else
    key=$("$tools/generate_keys" --account statics -p)
    signing=(--account statics)
fi
[ "$(plutil -extract SUPublicEDKey raw "$plist")" = "$key" ] || { echo "The app's update key doesn't match the signing key."; exit 1; }

rm -rf "$folder"
mkdir -p "$folder"
cp build/Statics.dmg "$folder/Statics.dmg"
cp "$notes" "$folder/Statics.md"
printf %s "${SPARKLE_PRIVATE_KEY:-}" | "$tools/generate_appcast" "${signing[@]}" --embed-release-notes \
    --download-url-prefix "https://github.com/$repository/releases/download/v$version/" "$folder"
echo "Statics $version is in $folder"

if [ "${1:-}" = --publish ]; then
    [ -z "$(git status --porcelain)" ] || { echo "Commit your changes first."; exit 1; }
    gh release create "v$version" "$folder/Statics.dmg" "$folder/appcast.xml" --repo "$repository" --target "$(git rev-parse HEAD)" --title "Statics $version" --notes-file "$notes"
fi
