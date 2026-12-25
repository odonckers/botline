#!/bin/sh
set -eu
cd "$(dirname "$0")"
blood -V | grep '^blood 0\.0\.22 '
mkdir -p .build
stage=$(mktemp -d "$PWD/.build/archive.XXXXXXXX")
cp package.blood package.lock mount.blood smoke.blood phone.blood "$stage/"
cp projection.blood "$stage/"
display=${OXI_DISPLAY:-../shared/display.blood}
if [ ! -f "$display" ] && [ -z "${OXI_DISPLAY:-}" ]; then
    echo "Isolated simulator fixture only. Shared display.blood unavailable." >&2
    display=tests/display.fixture
fi
cp "$display" "$stage/display.blood"
cd "$stage"
cp package.lock expected.lock
blood pkg fetch
cmp expected.lock package.lock
blood pkg fetch --frozen
blood test --engine native
blood build oxi --frozen --emit staticlib --target "${1:-ios-sim-arm64}" \
    --emit-header Oxi.h -o libOxi.a
printf '%s\n' "$stage"
