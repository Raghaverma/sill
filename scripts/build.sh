#!/bin/zsh
# Builds Sill. With "install", also copies it to ~/Applications.
set -e
cd "${0:A:h}/.."
export DEVELOPER_DIR=${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}
mkdir -p build
xcodegen generate --quiet
# SwiftTerm has a build step that writes its own version into its code. Xcode would otherwise stop to ask about it.
# ADHOC=1 is for building without an Apple certificate. It signs Sill for this Mac only, so macOS asks for its permissions again after each build.
[[ -n $ADHOC ]] && sign=(CODE_SIGN_IDENTITY=- DEVELOPMENT_TEAM=)
# The architecture is set here because the project's own setting doesn't reach packages, and Intel would double the work.
nice xcodebuild -project Sill.xcodeproj -scheme Sill -configuration ${CONFIG:-Release} -derivedDataPath build/dd -skipPackagePluginValidation -jobs ${JOBS:-4} ARCHS=arm64 ONLY_ACTIVE_ARCH=YES $sign -quiet build
app=build/dd/Build/Products/${CONFIG:-Release}/Sill.app
echo "Built $app"
if [[ $1 == install ]]; then
  if pgrep -xq Sill; then echo "Quit Sill first, then run this again."; exit 1; fi
  mkdir -p ~/Applications
  ditto $app ~/Applications/Sill.app
  echo "Installed ~/Applications/Sill.app"
fi
