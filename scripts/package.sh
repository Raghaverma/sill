#!/bin/zsh
# Makes everything a release needs, in build/release: Sill.dmg to download, and Sill.zip and update.json for copies that update themselves.
# It's signed with Sill's own key from the keychain. Otherwise macOS would take every version for a new app and forget its permissions.
set -e
cd "${0:A:h}/.."
export DEVELOPER_DIR=${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}
key() { security find-generic-password -s "Sill release keys" -a $1 -w 2>/dev/null }
key updates > /dev/null || { echo "Sill's release keys aren't on this Mac. See scripts/keys.sh."; exit 1; }
ADHOC=1 scripts/build.sh
app=build/dd/Build/Products/Release/Sill.app
out=build/release
version=$(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' $app/Contents/Info.plist)
minimum=$(/usr/libexec/PlistBuddy -c 'Print LSMinimumSystemVersion' $app/Contents/Info.plist)
rm -rf $out && mkdir -p $out

# The debugging entries hold the path of every source file on this Mac, and make up half of the program.
xcrun strip -Sx $app/Contents/MacOS/Sill 2>/dev/null
xcrun swiftc -suppress-warnings scripts/sign.swift -o build/sign
key app | build/sign app $app
# The same test a copy of Sill puts an update to.
rule=$(sed -n 's/.*static let requirement = "\(.*\)"$/\1/p' Sources/Core/Updater.swift | sed 's/\\"/"/g')
codesign --verify --strict -R="$rule" $app || { echo "It isn't signed with the key that Sill looks for."; exit 1; }
[[ $(codesign -dvv $app 2>&1) != *@* ]] || { echo "There's an email address in the signature."; exit 1; }
! grep -raq "$HOME" $app || { echo "There are paths from this Mac in the app."; exit 1; }
[[ -f $app/Contents/Resources/Licences.txt ]] || { echo "The licences are missing."; exit 1; }

# What's new, from the changelog's entry for this version.
awk -v v="## $version" '$0 == v {on = 1; next} /^## / {on = 0} on' CHANGELOG.md > $out/notes.md
grep -q '^- ' $out/notes.md || { echo "CHANGELOG.md says nothing about $version."; exit 1; }

stage=$(mktemp -d)
trap 'rm -rf $stage' EXIT
ditto $app $stage/Sill.app
ln -s /Applications $stage/Applications
hdiutil create -volname Sill -srcfolder $stage -format UDZO -quiet $out/Sill.dmg
ditto -c -k --keepParent $app $out/Sill.zip
key updates | build/sign feed $out/Sill.zip $version $minimum "https://github.com/Raghaverma/sill/releases/download/v$version/Sill.zip" $out/notes.md $out/update.json
echo "Made Sill $version in $out"
