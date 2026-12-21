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
xcodebuild -derivedDataPath "${TMPDIR:-/tmp}/botd-ios-derived" -scheme Botd -destination "${1:-platform=iOS Simulator,name=iPhone 17 Pro,OS=26.1}" -parallel-testing-enabled NO test "${@:2}"

if grep -q '^unexpected-' "$log"; then
    echo "Fixture detected a forbidden write or inventory request" >&2
    exit 1
fi
echo "No observer writes, settings changes or inventory subscriptions."
