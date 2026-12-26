#!/bin/sh
set -eu
cd "$(dirname "$0")"
mkdir -p .blood
root=$(mktemp -d "$PWD/.blood/native.XXXXXXXX")
app="$root/Oxi.app"
res="$app/Contents/Resources"
icons="$root/Oxi.iconset"
host="$root/mac"
mkdir -p "$app/Contents/MacOS" "$res" "$icons" "$host"

# Use the reviewed host and only change resource lookup in its staged copy.
mac=56954a3880e2371d133ccea3118c256b3ece9cb3
art=863963516b90dc4e3eb5eadc5fbf59f80e9f15ae
require_commit() {
    if ! git cat-file -e "$1^{commit}" 2>/dev/null; then git fetch origin "$1"; fi
}
require_commit "$art"
if [ -n "${OXI_MAC:-}" ]; then
    local_host=$(cd "$OXI_MAC" && pwd -P)
    cp "$local_host/host.m" "$local_host"/*.h "$host/"
    printf 'Local test override (unpinned): %s\n' "$local_host" > "$root/host-source.txt"
else
    require_commit "$mac"
    for file in $(git ls-tree --full-tree --name-only "$mac:apps/oxi/apple/mac"); do
        case "$file" in
            *.h|host.m) git show "$mac:apps/oxi/apple/mac/$file" > "$host/$file" ;;
        esac
    done
    printf 'Pinned Mac host: %s\n' "$mac" > "$root/host-source.txt"
fi
cat "$root/host-source.txt" >&2
sed 's/NSProcessInfo.processInfo.environment\[@"OXI_ART"\]/NSBundle.mainBundle.resourcePath/' "$host/scene.h" > "$root/scene.h"
grep -Fq '[NSBundle.mainBundle.resourcePath stringByAppendingPathComponent:filename]' "$root/scene.h"
mv "$root/scene.h" "$host/scene.h"
(cd "$host" && shasum -a 256 host.m ./*.h) >> "$root/host-source.txt"

for file in Oxi.png header.png beacon-0.png beacon-1.png beacon-2.png beacon-3.png; do
    if [ -n "${OXI_ART:-}" ]; then
        cp "$OXI_ART/$file" "$res/$file"
    else
        git show "$art:apps/oxi/apple/art/$file" > "$res/$file"
    fi
done
git show "$art:apps/oxi/apple/art/SHA256SUMS" > "$root/SHA256SUMS"
(cd "$res" && shasum -a 256 -c "$root/SHA256SUMS")
id=sh.botd.oxi.nativepreview
sed "s|<string>sh.botd.oxi</string>|<string>$id</string>|" ../../Info.plist > "$app/Contents/Info.plist"
if [ "${1:-}" = --check-inputs ]; then printf '%s\n' "$root"; exit 0; fi
test "$#" = 0
test "$(uname -sm)" = "Darwin arm64"
plutil -lint "$app/Contents/Info.plist" preview.entitlements
test "$(plutil -extract CFBundleIdentifier raw "$app/Contents/Info.plist")" = "$id"
for size in 16 32 128 256 512; do
    for scale in 1 2; do
        pixels=$((size * scale))
        suffix=
        if [ "$scale" = 2 ]; then suffix=@2x; fi
        sips -s format png -z "$pixels" "$pixels" "$res/header.png" \
            --out "$icons/icon_${size}x${size}${suffix}.png" >/dev/null
    done
done
iconutil -c icns "$icons" -o "$res/Oxi.icns"
OXI_MAC="$host" ./stage.sh mac
cp .blood/oxi-mac "$app/Contents/MacOS/Oxi"
lipo -verify_arch arm64 "$app/Contents/MacOS/Oxi"
codesign --force --sign - --timestamp=none --entitlements preview.entitlements "$app"
codesign --verify --strict --verbose=2 "$app"
codesign --display --entitlements - --xml "$app" > "$root/signed.plist"
test "$(/usr/libexec/PlistBuddy -c "Print :com.apple.security.get-task-allow" "$root/signed.plist")" = false
printf '%s\n' "$app"
