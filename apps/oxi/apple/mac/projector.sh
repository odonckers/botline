#!/bin/sh
# Standalone projector smoke build. No transport or preview session code.
set -eu
cd "$(dirname "$0")"
blood -V | grep '^blood 0\.0\.22 '
shared=${OXI_SHARED:-$PWD/../shared}
mkdir -p .build
stage=$(mktemp -d "$PWD/.build/projector.XXXXXXXX")
cp "$shared/display.blood" "$shared/package.lock" "$shared/../../review.blood" "$stage/"
cp ./*.h host.m fixture.c "$stage/"
sed -e 's/name: "lookout"/name: "oxi"/' -e 's/"lookout.main"/"oxi.main"/' \
    -e 's/"oxi_display_utf8"/"oxi_display_utf8", "oxi_display_initial"/' \
    -e '/^    entry:/a\
    deps: [Dep { name: "botlib", allow_ffi: true, source: .Git { url: "https:\/\/github.com\/odonckers\/botlib.git", rev: "5b728f38171bedb7a7a38d5408e177248924e066", path: "blood" } }]
' package.blood > "$stage/package.blood"
cp projector.in "$stage/main.blood"
export OXI_ART="${OXI_ART:-$PWD/../art}"
cd "$stage"
cp package.lock expected.lock
blood pkg fetch
cmp expected.lock package.lock
blood pkg fetch --frozen
blood check
blood build --dev -o OxiProjector
exec ./OxiProjector "$@"
