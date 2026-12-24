#!/bin/sh
set -eu
cd "$(dirname "$0")"
test "$(uname -sm)" = "Darwin arm64"
blood -V | grep '^blood 0\.0\.22 '
mkdir -p .blood
stage=$(mktemp -d "$PWD/.blood/build.XXXXXXXX")
cp package.lock "$stage/expected.lock"
blood pkg fetch
cmp "$stage/expected.lock" package.lock
blood pkg fetch --frozen
app="$stage/Oxi.app"
icons="$stage/Oxi.iconset"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources" "$icons"
cp Info.plist "$app/Contents/"
plutil -lint "$app/Contents/Info.plist"
src=../macos/Assets.xcassets/AppIcon.appiconset
for n in 16 32 128 256 512; do
    cp "$src/Botline-$n@1x.png" "$icons/icon_${n}x${n}.png"
    retina="$src/Botline-$n@2x.png"
    if [ "$n" = 512 ]; then retina="$src/Botline-square.png"; fi
    cp "$retina" "$icons/icon_${n}x${n}@2x.png"
done
iconutil -c icns "$icons" -o "$app/Contents/Resources/Oxi.icns"
blood build --dev -o "$app/Contents/MacOS/Oxi"
lipo -verify_arch arm64 "$app/Contents/MacOS/Oxi"
codesign --force --sign - --timestamp=none "$app"
codesign --verify --strict --verbose=2 "$app"
printf '%s\n' "$app"
