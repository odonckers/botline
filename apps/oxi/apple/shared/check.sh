#!/bin/sh
set -eu
cd "$(dirname "$0")"
blood -V | grep '^blood 0\.0\.22 '
mkdir -p .build
root=$(mktemp -d "$PWD/.build/display.XXXXXXXX")
stage() (
    mkdir "$root/$1"
    cp display.blood ../../review.blood package.lock "$root/$1/"
    if [ "$1" = test ]; then
        cp test/fixture.blood test/display_tests.blood "$root/$1/"
    fi
    cd "$root/$1"
    sed "s/\"oxi_display_utf8\"/\"oxi_display_utf8\"$2/" ../../../package.blood >package.blood
    cp package.lock expected.lock
    blood pkg fetch
    cmp expected.lock package.lock
    blood pkg fetch --frozen
    blood check
)

cmp package.lock ../ios/package.lock
stage test ', "oxi_display_test"'
stage production ''
(cd "$root/test" && blood test --engine native -k display)
for kind in test production; do
    (
        cd "$root/$kind"
        blood build oxi --frozen --emit staticlib --emit-header Oxi.h -o libOxi.a
        flag=-DPRODUCTION
        if [ "$kind" = test ]; then flag=-DTEST; fi
        cc "$flag" -I. ../../../test/host.c libOxi.a -lm -lpthread -ldl -o check-host
        ./check-host
    )
done
cd "$root/production"
for target do
    blood build oxi --frozen --emit staticlib --target "$target" \
        --emit-header "Oxi-$target.h" -o "libOxi-$target.a"
done
printf '%s\n' "$PWD"
