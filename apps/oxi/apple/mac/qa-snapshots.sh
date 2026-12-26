#!/bin/sh
# Use a fresh output directory and the already built #13 fixture.
set -eu
here=$(cd "$(dirname "$0")" && pwd)
live=$(cd "$1" && pwd)
test -x "$live/.blood/oxi-fixture"
mkdir "$2"
cd "$2"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
for file in qa_peer.py check.py; do
    git -C "$live" show "c436bb06453de069c42a51e11c8da4f5292a0992:apps/oxi/apple/live/$file" > "$tmp/$file"
done
xcrun clang -fobjc-arc -framework AppKit -framework QuartzCore "$here/qa-capture.m" -o "$tmp/qa-capture"
export OXI_ART="${OXI_ART:-$here/../art}"
mkdir empty request changes split review
python3 -B -Es "$here/qa-frames.py" "$tmp" "$live/.blood/oxi-fixture" "$tmp/qa-capture"
