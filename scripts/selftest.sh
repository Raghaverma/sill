#!/bin/zsh
# Runs the debug build's modules for about half a minute against a fake player, a small repository and a local server.
# There are two halves, side by side: "windows" has the screen and the keyboard, and "figures" only reads. Name one to run it alone.
cd "${0:A:h}/.."
export DEVELOPER_DIR=${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}
tmp=$(mktemp -d)
# Whatever happens, leave nothing running.
trap 'kill $player $server $halves 2>/dev/null; rm -rf $tmp' EXIT
trap 'exit 130' INT TERM HUP PIPE
fake=$tmp/Fake.app/Contents; mkdir -p $fake/MacOS $tmp/repo $tmp/web
print '<?xml version="1.0" encoding="UTF-8"?><plist version="1.0"><dict><key>CFBundleIdentifier</key><string>in.raghav.sill.fakeplayer</string><key>CFBundleExecutable</key><string>fake</string><key>CFBundlePackageType</key><string>APPL</string><key>LSUIElement</key><true/></dict></plist>' > $fake/Info.plist
xcrun swiftc -target arm64-apple-macos26.0 scripts/fakeplayer.swift -o $fake/MacOS/fake && codesign -s - -f $tmp/Fake.app 2>/dev/null
: > $tmp/log
$fake/MacOS/fake $tmp/log & player=$!
git -C $tmp/repo init -q -b trunk && touch $tmp/repo/new.txt
port=48213
(cd $tmp/web && exec python3 -m http.server $port --bind 127.0.0.1 >/dev/null 2>&1) & server=$!
halves=() result=0
[[ $# -gt 0 ]] || set -- windows figures
for h in "$@"; do
  SILL_REPO=$tmp/repo SILL_PORT=$port build/dd/Build/Products/Debug/Sill.app/Contents/MacOS/Sill --selftest $h > $tmp/$h.txt 2>&1 & halves+=($!)
done
for p in $halves; do wait $p || result=1; done
cat $tmp/*.txt
if [[ -f $tmp/windows.txt ]]; then grep -q next $tmp/log && echo "ok   the player got next" || { echo "FAIL the player got no command"; result=1; }; fi
exit $result
