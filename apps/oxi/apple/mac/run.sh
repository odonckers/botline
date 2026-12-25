#!/bin/sh
set -eu
cd "$(dirname "$0")"
test "$(uname -sm)" = "Darwin arm64"
blood -V | grep '^blood 0\.0\.22 '
mkdir -p .blood
blood check
blood build --dev -o .blood/OxiProbe
export OXI_ART="${OXI_ART:-$PWD/../art}"
exec .blood/OxiProbe "$@"
