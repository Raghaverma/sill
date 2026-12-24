#!/bin/zsh
# Builds Sill. With "install", also copies it to ~/Applications.
set -e
cd "${0:A:h}/.."
export DEVELOPER_DIR=${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}
mkdir -p build
xcodegen generate --quiet
xcodebuild -project Sill.xcodeproj -scheme Sill -configuration ${CONFIG:-Release} -derivedDataPath build/dd -quiet build
app=build/dd/Build/Products/${CONFIG:-Release}/Sill.app
echo "Built $app"
if [[ $1 == install ]]; then
  if pgrep -xq Sill; then echo "Quit Sill first, then run this again."; exit 1; fi
  mkdir -p ~/Applications
  ditto $app ~/Applications/Sill.app
  echo "Installed ~/Applications/Sill.app"
fi
