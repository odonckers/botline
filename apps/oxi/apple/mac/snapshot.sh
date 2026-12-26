#!/bin/sh
set -eu
if [ "$#" -ne 1 ] || [ -z "$1" ]; then
    echo "Usage: $0 OUTPUT_DIRECTORY" >&2
    exit 64
fi
test "$(uname -sm)" = "Darwin arm64"
mkdir -p "$1"
out=$(cd "$1" && pwd -P)
cd "$(dirname "$0")"
export OXI_ART="${OXI_ART:-$PWD/../art}"
blood -V | grep '^blood 0\.0\.22 '
mkdir -p .blood
blood build --dev -o .blood/OxiProbe
for mode in light dark; do
    .blood/OxiProbe "--$mode" --snapshot-dir "$out"
    test -s "$out/mac-$mode.png"
    .blood/OxiProbe "--$mode" --compact --snapshot-dir "$out"
    test -s "$out/compact-$mode.png"
done
for mode in light dark; do
    .blood/OxiProbe "--$mode" --empty --snapshot-dir "$out"
    test -s "$out/empty-$mode.png"
done
