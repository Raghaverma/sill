# Sill

One Mac app for the edges of the screen: an island at the notch, a glass Dock with widgets, a clipboard history, window snapping, menu bar figures and a trackpad control pad. Written from scratch in Swift for macOS 26. No account, and it never goes online.

## Build

```
scripts/build.sh install   # release build, copied to ~/Applications
```

Needs Xcode and XcodeGen. It's signed with the personal Apple Development certificate, so macOS remembers the Accessibility permission between builds.

## Modules

| Module | What it does | Needs |
|---|---|---|
| Island | Now playing, timers, next events, a file shelf, clipboard, a note and stats. A pill on screens without a notch. | Calendar, only for Up Next |
| Dock | Apps, unread badges and 11 widgets. Click for the quick job, press and hold to open. Hides when a window needs the room. | Accessibility, only for badges |
| Clipboard | Double-tap ⌘ or press ⌃⌘V. Typo-tolerant search, pins, ⌘1 to ⌘9, ⇧↩ for plain text, ⌘K to change a copy first. | Accessibility, for the double tap and pasting |
| Tiles | 42 places by shortcut or a drag to an edge, and a size grid on ⌃⌥Space. | Accessibility |
| Menu Bar | 17 small items, from processor to Git and dev servers. | Nothing |
| Trackpad | Hold right ⌘: slide the edges, tap along the top, draw in the middle. Layouts per app. | Accessibility |

Timers, the note, to-dos, the shelf, colours and pins are the same everywhere.

## Things to know

- The Dock module hides the Mac's own Dock with a very long auto-hide delay. The old settings are saved first and put back on quit. After a crash, opening Sill again fixes it, or run `scripts/restore-dock.sh`.
- Clipboard history is encrypted with a key in the login keychain. Copies marked private and password apps are skipped. Card numbers, keys and six-digit codes are hidden, never saved, and forgotten after ten minutes.
- These use private macOS frameworks, so a macOS update can break them: now playing (MediaRemote, through `osascript`), raw touches (MultitouchSupport), brightness (DisplayServices), light or dark (SkyLight) and lock (login). Each does nothing if its framework changes.
- Data lives in `~/Library/Application Support/Sill`. Set `SILL_FOLDER` to use another folder.

## Check

```
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
xcodegen generate
xcodebuild -project Sill.xcodeproj -scheme Sill -derivedDataPath build/dd test
scripts/selftest.sh        # live check against a fake player, repository and server, about 25 seconds
build/dd/Build/Products/Debug/Sill.app/Contents/MacOS/Sill --snapshots <folder>  # pictures of every screen, with made-up data
```
