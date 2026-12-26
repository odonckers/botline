#!/bin/sh
# Use a fresh output directory and the already built #13 fixture.
set -eu
here=$(cd "$(dirname "$0")" && pwd)
live=$(cd "$1" && pwd)
test -x "$live/.blood/oxi-fixture"
mkdir "$2"
cd "$2"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
source=qa-capture.m
peer=c436bb06453de069c42a51e11c8da4f5292a0992
case "${OXI_SIDEBAR_QA:-}" in
    '') ;;
    A|app)
        source=qa-sidebar.m
        peer=c3ac1cc50b21535859543480e7730e4ac6e15bfc
        if grep -Eiq 'NSShadow|shadowOpacity|shadowBlurRadius|shadowOffset' "$here/navigator.h" "$here/rail.h"; then
            echo "Unexpected sidebar shadow" >&2; exit 1
        fi ;;
    *) echo 'Use OXI_SIDEBAR_QA=A or app' >&2; exit 64 ;;
esac
for file in qa_peer.py check.py; do
    git -C "$live" show "$peer:apps/oxi/apple/live/$file" > "$tmp/$file"
done
if [ -z "${OXI_ART:-}" ]; then
    OXI_ART="$tmp"
    for file in Oxi.png header.png; do
        git -C "$live" show "863963516b90dc4e3eb5eadc5fbf59f80e9f15ae:apps/oxi/apple/art/$file" > "$tmp/$file"
    done
fi
export OXI_ART
if [ "${OXI_SIDEBAR_QA:-}" = app ]; then
    app="$PWD/Oxi Sidebar QA.app"
    res="$app/Contents/Resources"
    mkdir -p "$app/Contents/MacOS" "$res"
    cp "$OXI_ART/Oxi.png" "$OXI_ART/header.png" "$res/"
    python3 -B -Es "$here/qa-frames.py" "$tmp" "$live/.blood/oxi-fixture" "$res/fixture.json"
    xcrun clang -fobjc-arc -framework AppKit -framework QuartzCore "$here/qa-key.m" -o "$app/Contents/MacOS/OxiSidebarQA"
    cat > "$app/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>sh.botd.oxi.sidebarqa</string>
<key>CFBundleName</key><string>Oxi Sidebar QA</string>
<key>CFBundleDisplayName</key><string>Oxi Sidebar QA</string>
<key>CFBundleExecutable</key><string>OxiSidebarQA</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleVersion</key><string>1</string>
<key>NSHighResolutionCapable</key><true/>
</dict></plist>
PLIST
    codesign --force --sign - --timestamp=none "$app"
    codesign --verify --strict "$app"
    open -n "$app"
    exit 0
fi
xcrun clang -fobjc-arc -framework AppKit -framework QuartzCore "$here/$source" -o "$tmp/qa-capture"
if [ -z "${OXI_SIDEBAR_QA:-}" ]; then mkdir empty request changes split review; fi
python3 -B -Es "$here/qa-frames.py" "$tmp" "$live/.blood/oxi-fixture" "$tmp/qa-capture"
