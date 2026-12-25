#!/bin/sh
set -eu
cd "$(dirname "$0")"
blood -V | grep '^blood 0\.0\.22 '
case "${1:-}" in
    fixture|mac-fixture) ;;
    mac) test "$(uname -s)" = Darwin ;;
    *) echo "usage: $0 fixture|mac-fixture|mac" >&2; exit 64 ;;
esac
mkdir -p .blood
stage=$(mktemp -d "$PWD/.blood/live.XXXXXXXX")
cp ../../link.blood ../../session_state.blood ../../review.blood ../../package.lock bridge.blood conversations.blood "$stage/"
sed '/^pub fn main(/,$d' ../../main.blood > "$stage/handlers.blood"

# Keep the projector pure. Its separate callback and legacy confirm entry are excluded.
require_commit() {
    if ! git cat-file -e "$1^{commit}" 2>/dev/null; then git fetch origin "$1"; fi
}
display=72b5cc68187d72b24e966e5c749fec83b1172e30
require_commit "$display"
git show "$display:apps/oxi/apple/shared/display.blood" > "$stage/display.src"
sed -e '/^fn display_confirm(/,/^}/d' -e '/^extern service DisplayHost/,$d' "$stage/display.src" > "$stage/display.blood"

source=fixture.c
flags=''
adapter=bytes
symbols='"oxi_live_present", "oxi_live_next"'
if [ "$1" != mac ]; then
    cp live.h fixture.c live_tests.blood "$stage/"
fi
if [ "$1" != fixture ]; then
    host=56954a3880e2371d133ccea3118c256b3ece9cb3
    if [ "$1" = mac-fixture ] || [ -z "${OXI_MAC:-}" ]; then require_commit "$host"; fi
    adapter=mac
    symbols='"oxi_mac_receive", "oxi_mac_take"'
    if [ "$1" = mac-fixture ]; then
        git show "$host:apps/oxi/apple/mac/mac-host.h" > "$stage/mac-host.h"
        flags='c_flags: ["-DMAC_FIXTURE"]'
    else
        if [ -n "${OXI_MAC:-}" ]; then
            cp "$OXI_MAC"/*.h "$OXI_MAC/host.m" "$stage/"
        else
            for file in $(git ls-tree --full-tree --name-only "$host:apps/oxi/apple/mac"); do
                case "$file" in
                    *.h|host.m) git show "$host:apps/oxi/apple/mac/$file" > "$stage/$file" ;;
                esac
            done
        fi
        source=host.m
        flags='c_flags: ["-fobjc-arc"], frameworks: ["AppKit", "QuartzCore"]'
    fi
fi
cp "$adapter.in" "$stage/transport.blood"
link="Link { c_sources: [\"$source\"], $flags }"
platforms="macos: $link"
if [ "$1" != mac ]; then platforms="$platforms, linux: $link"; fi
sed "s/Ffi {}/Ffi { symbols: [$symbols], $platforms }/" ../../package.blood > "$stage/package.blood"
out="$PWD/.blood/oxi-$1"
cd "$stage"
blood pkg fetch
cmp ../../../../package.lock package.lock
blood pkg fetch --frozen
db="$stage/.blood/store-main"
blood check --db "$db"
if [ "$1" != mac ]; then blood test --db "$db" --engine native; fi
blood build oxi.main --db "$db" --dev -o "$out"
