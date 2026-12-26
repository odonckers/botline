#!/bin/sh
set -eu
# Use only the pinned presentation types, key and preview helper from #13.
stage=$1
rev=df0a2fce46875537ea59c475e00e01267a4093e2
source="$stage/../index-${stage##*/}"
if git cat-file -e "$rev^{commit}" 2>/dev/null; then
    source=.
else
    git init -q "$source"
    git -C "$source" fetch -q --no-tags --depth=1 https://github.com/odonckers/oxi.git "$rev"
fi
git -C "$source" show "$rev:apps/oxi/apple/live/conversations.blood" | sed '/^fn catalog_rows/,$d' > "$stage/contact.blood"
grep -q '^fn preview_line' "$stage/contact.blood"
