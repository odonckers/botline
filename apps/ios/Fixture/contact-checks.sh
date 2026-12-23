#!/bin/bash
set -eu
cd "$(dirname "$0")/.."
target="$(uname -m)-apple-ios17.0-simulator"
products="${TMPDIR:-/tmp}/botd-ios-derived/Build/Products/Debug-iphonesimulator"
check="$PWD/.build/contact-checks"
xcrun --sdk iphonesimulator swiftc -sdk "$(xcrun --sdk iphonesimulator --show-sdk-path)" \
    -target "$target" -module-cache-path .build/ModuleCache \
    -I "$products" "$products/BotdClient.o" Fixture/ContactChecks.swift -o "$check"
xcrun simctl spawn "${1:-booted}" "$check"

task_check="$PWD/.build/task-checks"
python3 -B -c 'import json, runpy; print(json.dumps(runpy.run_path("Fixture/server.py")["task_frames"]()))' > .build/task-frames.json
xcrun --sdk iphonesimulator swiftc -sdk "$(xcrun --sdk iphonesimulator --show-sdk-path)" \
    -target "$target" -module-cache-path .build/ModuleCache \
    -I "$products" "$products/BotdClient.o" Sources/TaskBoard.swift Fixture/TaskChecks.swift -o "$task_check"
xcrun simctl spawn "${1:-booted}" "$task_check" "$PWD/.build/task-frames.json"
