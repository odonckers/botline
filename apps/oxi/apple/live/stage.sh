#!/bin/sh
set -eu
cd "$(dirname "$0")"
blood -V | grep '^blood 0\.0\.22 '
case "${1:-}" in
    fixture|mac) ;;
    *) echo "usage: $0 fixture|mac" >&2; exit 64 ;;
esac
mkdir -p .blood
stage=$(mktemp -d "$PWD/.blood/live.XXXXXXXX")
cp ../../link.blood ../../session_state.blood ../../review.blood ../../package.lock live.h "$stage/"
sed '/^pub fn main(/,$d' ../../main.blood > "$stage/handlers.blood"
case "${1:-}" in
    fixture)
        cp fixture.c "$stage/"
        source=fixture.c
        flags=''
        ;;
    mac)
        test "$(uname -s)" = Darwin
        mac=${OXI_MAC:-../mac}
        cp "$mac"/*.h "$stage/"
        cp "$mac/host.m" "$stage/"
        source=host.m
        flags='c_flags: ["-fobjc-arc"], frameworks: ["AppKit", "QuartzCore"]'
        ;;
esac
sed -e "s/Ffi {}/Ffi { symbols: [\"oxi_live_present\", \"oxi_live_next\"], macos: Link { c_sources: [\"$source\"], $flags }, linux: Link { c_sources: [\"$source\"] } }/" ../../package.blood > "$stage/package.blood"
# Stage the pure projector. Its standalone callback and legacy confirm entry are not linked.
rev=72b5cc68187d72b24e966e5c749fec83b1172e30
if ! git cat-file -e "$rev^{commit}" 2>/dev/null; then git fetch origin "$rev"; fi
git show "$rev:apps/oxi/apple/shared/display.blood" > "$stage/display.src"
sed -e '/^fn display_confirm(/,/^}/d' -e '/^extern service DisplayHost/,$d' "$stage/display.src" > "$stage/display.blood"
cp bridge.blood "$stage/"
if [ "$1" = fixture ]; then cp live_tests.blood "$stage/"; fi
out="$PWD/.blood/oxi-$1"
cd "$stage"
blood pkg fetch
cmp ../../../../package.lock package.lock
blood pkg fetch --frozen
blood check --db "$stage/.blood/store-main"
if [ "$1" = fixture ]; then blood test --db "$stage/.blood/store-main" --engine native; fi
blood build oxi.main --db "$stage/.blood/store-main" --dev -o "$out"
