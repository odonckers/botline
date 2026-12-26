#!/bin/sh
set -eu
cd "$(dirname "$0")"
blood -V | grep '^blood 0\.0\.22 '
mkdir -p .build
stage=$(mktemp -d "$PWD/.build/archive.XXXXXXXX")
sh stage-index.sh "$stage"
cp package.blood package.lock mount.blood navigator.blood patch.blood smoke.blood phone.blood "$stage/"
cp projection.blood tests/events.blood "$stage/"
cp ../../review.blood "$stage/"
display=${OXI_DISPLAY:-../shared/display.blood}
if [ ! -f "$display" ] && [ -z "${OXI_DISPLAY:-}" ]; then
    rev=72b5cc68187d72b24e966e5c749fec83b1172e30
    src="$stage/../projector-${stage##*/}"
    git init -q "$src"
    git -C "$src" fetch -q --no-tags --depth=1 https://github.com/odonckers/oxi.git "$rev"
    git -C "$src" show "$rev:apps/oxi/apple/shared/display.blood" > "$stage/display.blood"
else
    cp "$display" "$stage/display.blood"
fi
cd "$stage"
cp package.lock expected.lock
blood pkg fetch
cmp expected.lock package.lock
blood pkg fetch --frozen
blood test --engine native
blood build oxi --frozen --emit staticlib --target "${1:-ios-sim-arm64}" \
    --emit-header Oxi.h -o libOxi.a
printf '%s\n' "$stage"
