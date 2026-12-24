#!/bin/zsh
# Makes the download for a release: build/Sill.dmg, with the app and a shortcut to Applications.
# It's signed without a certificate, because one would put its owner's name and email in every copy.
set -e
cd "${0:A:h}/.."
ADHOC=1 scripts/build.sh
app=build/dd/Build/Products/Release/Sill.app
info=$(codesign -dvv $app 2>&1)
[[ $info == *"Signature=adhoc"* && $info != *"Authority="* ]] || { echo "This copy is signed with a certificate, so it shouldn't go out."; exit 1; }
[[ -f $app/Contents/Resources/Licences.txt ]] || { echo "The licences are missing."; exit 1; }
stage=$(mktemp -d)
trap 'rm -rf $stage' EXIT
ditto $app $stage/Sill.app
ln -s /Applications $stage/Applications
rm -f build/Sill.dmg
hdiutil create -volname Sill -srcfolder $stage -format UDZO -quiet build/Sill.dmg
echo "Made build/Sill.dmg, version $(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' $app/Contents/Info.plist)"
shasum -a 256 build/Sill.dmg
