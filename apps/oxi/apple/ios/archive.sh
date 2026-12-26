#!/bin/sh
set -eu
cd "$(dirname "$0")"
blood -V | grep '^blood 0\.0\.22 '
mkdir -p .build
stage=$(mktemp -d "$PWD/.build/archive.XXXXXXXX")
# Compile the same review guard as the desktop app without its window host.
cp package.blood package.lock mount.blood smoke.blood ../../review.blood "$stage/"
cd "$stage"
cp package.lock expected.lock
blood pkg fetch
cmp expected.lock package.lock
blood pkg fetch --frozen
blood test --engine native -k 'synthetic Oxi'
blood build oxi --frozen --emit staticlib --target "${1:-ios-sim-arm64}" \
    --emit-header Oxi.h -o libOxi.a
printf '%s\n' "$stage"
