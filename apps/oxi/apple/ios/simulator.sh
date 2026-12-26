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
sh bundle-art.sh "$app"
plutil -lint "$app/Info.plist"
xcrun --sdk iphonesimulator clang -isysroot "$sdk" -target arm64-apple-ios17.0-simulator \
    -fobjc-arc -I "$stage" Host.m Controls.m Navigator.m Artwork.m tests/NativeChecks.m "$stage/libOxi.a" -framework UIKit -framework Foundation \
    -framework CoreGraphics -framework QuartzCore -framework Security -o "$app/Oxi"
xcrun vtool -show-build "$app/Oxi" | grep IOSSIMULATOR
codesign --force --sign - --timestamp=none "$app"
codesign --verify --strict "$app"
echo "$app"
[[ $# -gt 0 ]] || exit 0
id=$(xcrun simctl create "Oxi smoke $$" "${OXI_DEVICE:-com.apple.CoreSimulator.SimDeviceType.iPhone-17}" "$1")
[[ -n "$id" ]]
trap 'xcrun simctl shutdown "$id" || true; xcrun simctl delete "$id"' EXIT
xcrun simctl boot "$id"
xcrun simctl bootstatus "$id" -b
bundle=$(plutil -extract CFBundleIdentifier raw "$app/Info.plist")
xcrun simctl install "$id" "$app"
data=$(xcrun simctl get_app_container "$id" "$bundle" data)
capture() {
    local run=$1 scene=$2 name=$3 draft=${4:-0}
    xcrun simctl launch --terminate-running-process "$id" "$bundle" -OxiRun "$run" -OxiSceneIndex "$scene" -OxiCaptureDraft "$draft"
    for ((i=0; i<120; i++)); do
        if [[ -f "$data/tmp/mounted-$run" && $(cat "$data/tmp/mounted-$run") == ok ]]; then
            if [[ "$draft" == 1 && ! -s "$data/tmp/draft-$run" ]]; then
                sleep 0.25
                continue
            fi
            sleep 1
            xcrun simctl io "$id" screenshot "$stage/$name.png"
            test -s "$stage/$name.png"
            return
        fi
        sleep 0.25
    done
    echo "No verified mount for $name" >&2
    exit 1
}
xcrun simctl ui "$id" appearance light
capture 1 0 phone-light
capture 11 6 changes-light
# Give first-boot setup banners time to disappear.
sleep 6
capture 6 3 machines
capture 7 4 activity
capture 8 5 request
capture 14 0 draft 1
if [[ $(cat "$data/tmp/draft-14") == keyboard ]]; then
    cp "$stage/draft.png" "$stage/draft-keyboard.png"
else
    echo "Draft focused, software keyboard not shown. Keyboard evidence skipped." >&2
fi
if [[ ${OXI_INSPECT:-0} == 1 ]]; then
    open -a Simulator --args -CurrentDeviceUDID "$id"
    echo "Disposable Oxi smoke $$ ($id). Check scrolling and interactive keyboard dismissal."
    echo "Return to capture the current screen and continue, or Ctrl-C to clean up."
    read -r
    xcrun simctl io "$id" screenshot "$stage/inspection.png"
fi
capture 2 1 empty-light
xcrun simctl ui "$id" appearance dark
capture 3 0 phone-dark
capture 12 6 changes-dark
capture 9 3 machines-dark
capture 4 2 beacon-ended
xcrun simctl ui "$id" content_size accessibility-extra-extra-extra-large
capture 5 0 phone-large
capture 13 6 changes-large
capture 10 3 machines-large
echo "PASS $stage"
