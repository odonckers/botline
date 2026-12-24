#!/bin/sh
set -eu
cd "$(dirname "$0")"
mkdir -p .blood
out=$(mktemp -d "$PWD/.blood/review.XXXXXXXX")
cp package.lock "$out/expected.lock"
blood pkg fetch
cmp "$out/expected.lock" package.lock
blood pkg fetch --frozen
blood test --engine native
blood build oxi.check.main --dev -o "$out/check-window"
for name in offline review revoked; do
    OXI_FRAME="$name" "$out/check-window" --headless-render "$out/$name.png" --frames 1
    test -s "$out/$name.png"
    sips -g pixelWidth -g pixelHeight "$out/$name.png"
done
printf '%s\n' "$out"
