#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
[[ $(uname -sm) == 'Darwin arm64' ]] || { echo 'Requires Apple silicon and Xcode' >&2; exit 1; }
sdk=$(xcrun --sdk iphonesimulator --show-sdk-path)
export BLOOD_IOS_SIMULATOR_SDK="$sdk"
stage=$(sh archive.sh | tee /dev/stderr | tail -1)
app="$stage/Oxi.app"
mkdir "$app"
cp Info.plist "$app/"
plutil -lint "$app/Info.plist"
xcrun --sdk iphonesimulator clang -isysroot "$sdk" -target arm64-apple-ios17.0-simulator \
    -fobjc-arc -I "$stage" Host.m "$stage/libOxi.a" -framework UIKit -framework Foundation \
    -framework Security -o "$app/Oxi"
xcrun vtool -show-build "$app/Oxi" | grep IOSSIMULATOR
codesign --force --sign - --timestamp=none "$app"
codesign --verify --strict "$app"
echo "$app"
[[ $# -gt 0 ]] || exit 0
id=$(xcrun simctl create "Oxi smoke $$" com.apple.CoreSimulator.SimDeviceType.iPhone-17 "$1")
[[ -n "$id" ]]
trap 'xcrun simctl shutdown "$id" || true; xcrun simctl delete "$id"' EXIT
xcrun simctl boot "$id"
xcrun simctl bootstatus "$id" -b
bundle=$(plutil -extract CFBundleIdentifier raw "$app/Info.plist")
xcrun simctl install "$id" "$app"
data=$(xcrun simctl get_app_container "$id" "$bundle" data)
xcrun simctl launch "$id" "$bundle"
for ((i=0; i<120; i++)); do
    if [[ -f "$data/tmp/mounted" && $(cat "$data/tmp/mounted") == ok ]]; then
        xcrun simctl io "$id" screenshot "$stage/smoke.png"
        echo "PASS $stage/smoke.png"
        exit 0
    fi
    sleep 0.25
done
echo 'Blood mount was not confirmed in the active scene' >&2
exit 1
