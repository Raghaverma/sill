#!/bin/zsh
# If Sill was ever removed while the Mac's Dock was hidden, this brings the Dock back.
defaults delete com.apple.dock autohide-delay 2>/dev/null
defaults delete com.apple.dock autohide-time-modifier 2>/dev/null
rm -f ~/Library/Application\ Support/Sill/macdock.json
killall Dock
