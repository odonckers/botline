#!/bin/sh
set -eu
out=$1
art=../art
# Until the art branch lands, stage its exact public commit in the build folder.
if ! test -d "$art"; then
    rev=863963516b90dc4e3eb5eadc5fbf59f80e9f15ae
    src="$out/../art-source"
    git init -q "$src"
    git -C "$src" fetch -q --no-tags --depth=1 https://github.com/odonckers/oxi.git "$rev"
    git -C "$src" checkout -q "$rev" -- apps/oxi/apple/art
    art="$src/apps/oxi/apple/art"
fi
(cd "$art" && shasum -a 256 -c SHA256SUMS)
cp "$art/Oxi.png" "$art/header.png" "$art"/beacon-[0-3].png "$out/"
