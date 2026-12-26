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
if [ -z "${OXI_ART:-}" ]; then
    OXI_ART="$tmp"
    for file in Oxi.png header.png; do
        git -C "$live" show "863963516b90dc4e3eb5eadc5fbf59f80e9f15ae:apps/oxi/apple/art/$file" > "$tmp/$file"
    done
fi
export OXI_ART
mkdir empty request changes split review
python3 -B -Es "$here/qa-frames.py" "$tmp" "$live/.blood/oxi-fixture" "$tmp/qa-capture"
