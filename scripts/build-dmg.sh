#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."

version="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' Config/Info.plist)"
stage="$(mktemp -d "${TMPDIR:-/tmp/}appstarter-dmg.XXXXXX")"
trap 'rm -rf "$stage"' EXIT
app="$stage/AppStarter.app"

for arch in arm64 x86_64; do
    triple="$arch-apple-macosx14.0"
    swift build -c release --triple "$triple"
    bin_dir="$(swift build -c release --triple "$triple" --show-bin-path)"
    install -m 755 "$bin_dir/AppStarter" "$stage/AppStarter-$arch"
done

mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
lipo -create "$stage/AppStarter-arm64" "$stage/AppStarter-x86_64" -output "$app/Contents/MacOS/AppStarter"
install -m 644 Config/Info.plist "$app/Contents/Info.plist"
install -m 644 Config/AppIcon.icns "$app/Contents/Resources/AppIcon.icns"
lipo "$app/Contents/MacOS/AppStarter" -verify_arch arm64 x86_64
codesign --force --sign - "$app"
codesign --verify --strict --all-architectures "$app"

mkdir -p "$stage/image" dist
mv "$app" "$stage/image/"
ln -s /Applications "$stage/image/Applications"
image_name="AppStarter-${version}-macOS-universal.dmg"
hdiutil create -ov -volname "AppStarter" -srcfolder "$stage/image" -fs HFS+ -format UDZO "dist/$image_name"
hdiutil verify "dist/$image_name"
(
    cd dist
    shasum -a 256 "$image_name" > "$image_name.sha256"
)
