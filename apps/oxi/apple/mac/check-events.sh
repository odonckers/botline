#!/bin/sh
set -eu
cd "$(dirname "$0")"
test "$(uname -s)" = Darwin
mkdir -p .build
xcrun clang -fobjc-arc -framework Foundation events-test.m -o .build/check-events
.build/check-events
