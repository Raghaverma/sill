#!/bin/zsh
# Publishes the version in project.yml. Before running it: raise both version numbers there, say what's new in CHANGELOG.md, and commit.
# Within six hours or so, every copy of Sill has updated itself to it.
set -e
cd "${0:A:h}/.."
owner=$(git remote get-url origin | sed -E 's#.*[:/]([^/]+)/[^/]+$#\1#')
version=$(sed -n 's/.*MARKETING_VERSION: "\(.*\)"/\1/p' project.yml)
publish() { GH_TOKEN=$(gh auth token --user $owner 2>/dev/null || gh auth token) gh "$@"; }
[[ -z $(git status --porcelain) ]] || { echo "Commit your changes first."; exit 1; }
publish release view v$version --repo $owner/sill > /dev/null 2>&1 && { echo "$version is out already. Raise the version in project.yml."; exit 1; }
scripts/package.sh
out=build/release
{
  cat $out/notes.md
  print '\n## Install\n\nYou need a Mac with Apple silicon and macOS 26 or later. Open **Sill.dmg**, drag **Sill** into **Applications**, then paste this into Terminal once, because Sill isn'"'"'t notarized by Apple:\n'
  print '```sh\nxattr -dr com.apple.quarantine /Applications/Sill.app\n```\n'
  print "There's more in the [install guide](https://github.com/$owner/sill#-install). If you have 1.3 or later, Sill updates itself."
  print "\n<sub>SHA-256 of Sill.dmg: \`$(shasum -a 256 $out/Sill.dmg | cut -d' ' -f1)\`</sub>"
} > build/release-page.md
git push -q origin HEAD
publish release create v$version $out/Sill.dmg $out/Sill.zip $out/update.json $out/update.json.sig --repo $owner/sill --target $(git rev-parse HEAD) --title "Sill ${version%.0}" --notes-file build/release-page.md --latest
