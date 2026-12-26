#!/bin/sh
set -eu
cd "$(dirname "$0")"
test "$(uname -sm)" = "Darwin arm64"
export OXI_ART="${OXI_ART:-$PWD/../art}"
mkdir -p .blood
blood -V | grep '^blood 0\.0\.22 '
blood build --dev -o .blood/OxiProbe
output=$(mktemp -d "$PWD/.blood/captures.XXXXXXXX")
pid=
stop() {
    if [ -n "$pid" ]; then
        kill "$pid" 2>/dev/null || :
        wait "$pid" 2>/dev/null || :
        pid=
    fi
}
trap stop EXIT
trap 'exit 1' INT TERM
capture() {
    name=$1
    shift
    .blood/OxiProbe --capture "$@" > "$output/$name.id" &
    pid=$!
    tries=0
    while ! grep -Eq '^[1-9][0-9]*$' "$output/$name.id" 2>/dev/null; do
        kill -0 "$pid" || exit 1
        tries=$((tries+1))
        test "$tries" -lt 100 || exit 1
        sleep 0.1
    done
    id=$(grep -E '^[1-9][0-9]*$' "$output/$name.id" | head -1)
    kill -0 "$pid"
    /usr/sbin/screencapture -x -o -l "$id" "$output/$name.png"
    test -s "$output/$name.png"
    printf '%s\n' "$output/$name.png"
    stop
}
capture mac-light --light
capture mac-dark --dark
if [ -f "$OXI_ART/Oxi.png" ]; then
    capture empty-light --light --empty
    capture empty-dark --dark --empty
else
    echo 'No Oxi.png. Set OXI_ART to the official art directory for empty captures.' >&2
fi
