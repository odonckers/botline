#!/bin/sh
set -eu
test "$#" = 1 && test -n "$1" || exit 64
test "$(uname -sm)" = "Darwin arm64"
mkdir -p "$1"
out=$(cd "$1" && pwd -P)
cd "$(dirname "$0")"
export OXI_ART="${OXI_ART:-$PWD/../art}"
blood -V | grep '^blood 0\.0\.22 '
mkdir -p .blood
blood build --dev -o .blood/OxiProbe
for mode in dark light; do
    .blood/OxiProbe "--$mode" --changes --snapshot-dir "$out"
    test -s "$out/chat-diff-$mode.png"
done
