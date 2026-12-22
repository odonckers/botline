#!/bin/bash
set -eu
cd "$(dirname "$0")/.."
xcodegen generate
log=$(mktemp)
python3 Fixture/server.py > "$log" &
pid=$!
cleanup() {
    kill "$pid" 2>/dev/null || true
    wait "$pid" 2>/dev/null || true
    printf 'let fixturePin = ""\n' > UITests/Pin.swift
    unlink "$log"
}
trap cleanup EXIT
for i in {1..100}; do
    [ -s "$log" ] && break
    kill -0 "$pid"
    sleep .1
done
pin=$(cat "$log")
[ "${#pin}" = 64 ]
printf 'let fixturePin = "%s"\n' "$pin" > UITests/Pin.swift
if [ "$#" -eq 0 ]; then
    set -- "platform=iOS Simulator,name=iPhone 17 Pro,OS=26.1"
fi
# Only the focused operator and observer run has this exact test count.
if [ "${BOTLINE_FOCUSED_UI:-}" = 1 ]; then
    results=$(mktemp -d)/Botline.xcresult
    set -- "$@" -resultBundlePath "$results"
fi
xcodebuild -derivedDataPath "${TMPDIR:-/tmp}/botd-ios-derived" -scheme Botd -destination "$1" -parallel-testing-enabled NO test "${@:2}"

if grep -q '^unexpected-' "$log"; then
    echo "Fixture detected a forbidden write or inventory request" >&2
    exit 1
fi
if [ "${BOTLINE_FOCUSED_UI:-}" = 1 ]; then
    set -o pipefail
    xcrun xcresulttool get test-results summary --path "$results" | python3 -c '
import json, sys
summary = json.load(sys.stdin)
for key, expected in (("totalTestCount", 2), ("passedTests", 2), ("failedTests", 0), ("skippedTests", 0)):
    if summary.get(key) != expected:
        sys.exit(f"Expected {key} = {expected}, received {summary.get(key)}")
'
    if [ "$(grep -cx 'accepted-worker-denial' "$log")" != 1 ]; then
        echo "Expected exactly one worker denial" >&2
        exit 1
    fi
    echo "Both selected UI tests passed with exactly one worker denial."
fi
echo "No unexpected writes or inventory subscriptions."
