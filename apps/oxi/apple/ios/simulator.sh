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
inspect() {
    if [[ -d "$(xcode-select -p)/Applications/Simulator.app" ]]; then
        open "$(xcode-select -p)/Applications/Simulator.app" --args -CurrentDeviceUDID "$id" || true
    fi
    echo "Select Oxi smoke $$ ($id) in Xcode Device Hub or Simulator. $1"
    echo "Return to continue, or Ctrl-C to clean up."
    read -r
}
capture() {
    local run=$1 scene=$2 name=$3 draft=${4:-0}
    xcrun simctl launch --terminate-running-process "$id" "$bundle" -OxiRun "$run" -OxiSidebarQA "${OXI_SIDEBAR_QA:-0}" -OxiSceneIndex "$scene" -OxiCaptureDraft "$draft" -OxiDetailQA "${OXI_DETAIL_QA:-0}"
    for ((i=0; i<120; i++)); do
        if [[ -f "$data/tmp/mounted-$run" && $(cat "$data/tmp/mounted-$run") == ok ]]; then
            if [[ ${OXI_SIDEBAR_QA:-0} == 1 && $scene == 3 ]]; then
                local base="$data/tmp/sidebar-$run"
                if [[ ! -s "$base" ]]; then sleep 0.25; continue; fi
                echo "$name $(cat "$base")"
                grep -q '^PASS ' "$base" || exit 1
                local frame
                for frame in "$base"-*.png; do
                    cp "$frame" "$stage/$name-${frame##*-}"
                done
                return
            fi
            if [[ "$draft" == 1 && ! -s "$data/tmp/draft-$run" ]]; then
                sleep 0.25
                continue
            fi
            if [[ ${OXI_DETAIL_QA:-0} == 1 && ( $scene == 5 || $scene == 6 ) ]]; then
                local report="$data/tmp/ax-$run"
                if [[ ! -s "$report" ]]; then sleep 0.25; continue; fi
                cp "$report" "$stage/$name-ax.txt"
                cat "$report"
                grep -qx PASS "$report" || exit 1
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
if [[ ${OXI_SIDEBAR_QA:-0} == 1 ]]; then
    run=30
    for size in large accessibility-extra-extra-extra-large; do
        xcrun simctl ui "$id" content_size "$size"
        for theme in light dark; do
            xcrun simctl ui "$id" appearance "$theme"
            run=$((run + 1))
            capture "$run" 3 "sidebar-$theme-$size"
        done
    done
    if [[ ${OXI_INSPECT:-0} == 1 ]]; then inspect "Check disclosure, preview, scrolling and Back."; fi
    echo "PASS sidebar $stage"
    exit 0
fi
if [[ ${OXI_FINAL_QA:-0} == 1 ]]; then
    OXI_DETAIL_QA=1
    capture 1 0 phone-light
    capture 14 0 draft 1
    echo "Draft capture state $(cat "$data/tmp/draft-14")"
    if [[ ${OXI_INSPECT:-0} == 1 ]]; then
        inspect "Check the title, local draft and keyboard while scrolling."
        xcrun simctl io "$id" screenshot "$stage/keyboard-inspection.png"
    fi
    capture 8 5 request
    xcrun simctl ui "$id" appearance dark
    xcrun simctl ui "$id" content_size accessibility-extra-extra-extra-large
    capture 13 6 changes-large
    if [[ ${OXI_INSPECT:-0} == 1 ]]; then inspect "Check hunk markers and code wrapping."; fi
    capture 10 3 machines-large
    if [[ ${OXI_INSPECT:-0} == 1 ]]; then inspect "Check preview and checklist independently."; fi
    echo "PASS focused iPhone frames $stage"
    exit 0
fi
if [[ ${OXI_DETAIL_QA:-0} == 1 ]]; then
    capture 11 6 changes-light
    if [[ ${OXI_INSPECT:-0} == 1 ]]; then inspect "Check Changes focus order against $stage/changes-light-ax.txt"; fi
    capture 8 5 request
    if [[ ${OXI_INSPECT:-0} == 1 ]]; then inspect "Check Request focus order against $stage/request-ax.txt"; fi
    echo "PASS mounted detail cells $stage"
    exit 0
fi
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
    inspect "Check scrolling and interactive keyboard dismissal."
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
