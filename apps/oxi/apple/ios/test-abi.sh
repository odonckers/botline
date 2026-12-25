#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
case "$(uname -sm)" in
  'Linux x86_64') target=linux-x64 ;;
  'Darwin arm64') target=macos-arm64 ;;
  *) exit 2 ;;
esac
stage=$(./archive.sh "$target" | tee /dev/stderr | tail -1)
flags=(-lm -lpthread -ldl)
if [[ $target == macos-arm64 ]]; then flags=(-framework Foundation -framework Security); fi
clang tests/probe.c -I "$stage" "$stage/libOxi.a" -o "$stage/probe" "${flags[@]}"
"$stage/probe" > "$stage/output.json"
python3 tests/check.py "$stage/output.json"
