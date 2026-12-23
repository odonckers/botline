#!/bin/bash
set -eu
cd "$(dirname "$0")/.."
target="$(uname -m)-apple-ios17.0-simulator"
device=${1:-booted}
Fixture/contact-checks.sh "$device"
for item in Field Icon; do
    output="$PWD/.build/check-$item"
    xcrun --sdk iphonesimulator swiftc -sdk "$(xcrun --sdk iphonesimulator --show-sdk-path)" \
        -target "$target" -module-cache-path .build/ModuleCache \
        "Fixture/${item}Checks.swift" Sources/BotField.swift Sources/StillIcon.swift -o "$output"
    xcrun simctl spawn "$device" "$output" "$PWD/Fixture/bot-editor-v1.json"
done
