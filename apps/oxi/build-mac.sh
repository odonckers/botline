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
blood build oxi.icon.main --dev -o "$stage/make-icon"
"$stage/make-icon" "$stage/Oxi.bmp"
for n in 16 32 128 256 512; do
    sips -s format png -z "$n" "$n" "$stage/Oxi.bmp" --out "$icons/icon_${n}x${n}.png"
    n2=$((n * 2))
    sips -s format png -z "$n2" "$n2" "$stage/Oxi.bmp" --out "$icons/icon_${n}x${n}@2x.png"
done
iconutil -c icns "$icons" -o "$app/Contents/Resources/Oxi.icns"
blood build --dev -o "$app/Contents/MacOS/Oxi"
lipo -verify_arch arm64 "$app/Contents/MacOS/Oxi"
codesign --force --sign - --timestamp=none "$app"
codesign --verify --strict --verbose=2 "$app"
printf '%s\n' "$app"
