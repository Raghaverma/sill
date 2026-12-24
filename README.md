# Sill

One Mac app for the edges of the screen: an island at the notch, a glass Dock with widgets, a clipboard history, window snapping, menu bar figures and a trackpad control pad. Written in Swift for macOS 26. The Terminal tab uses [SwiftTerm](https://github.com/migueldeicaza/SwiftTerm) (MIT licence). Everything else is Sill's own.

There's no account, and Sill itself never goes online. The one thing that can is AI Usage, which may run your own `claude` tool to refresh its limits. You can turn that off in Settings, Island.

## Build

```
scripts/build.sh install   # release build, copied to ~/Applications
```

Needs Xcode and XcodeGen. The first build takes a few minutes because of SwiftTerm. Set `JOBS=2` to go easier on a Mac that's short of memory. To build your own copy, put your team ID in `project.yml`, under `DEVELOPMENT_TEAM`. Signing with the same certificate each time lets macOS remember the Accessibility permission between builds.

## Modules

| Module | What it does | Needs |
|---|---|---|
| Island | Now playing, timers, next events, a file shelf, clipboard, a note, a terminal, AI usage and stats. A pill on screens without a notch. | Calendar, only for Up Next |
| Dock | Apps, unread badges and 12 widgets. Click for the quick job, press and hold to open. Hides when a window needs the room. | Accessibility, only for badges |
| Clipboard | Double-tap ⌘ or press ⌃⌘V. Typo-tolerant search, pins, ⌘1 to ⌘9, ⇧↩ for plain text, ⌘K to change a copy first. | Accessibility, for the double tap and pasting |
| Tiles | 42 places by shortcut or a drag to an edge, and a size grid on ⌃⌥Space. | Accessibility |
| Menu Bar | 19 small items, from processor and temperature to Git, dev servers and AI usage. | Nothing |
| Trackpad | Hold right ⌘: slide the edges, tap along the top, draw in the middle. Layouts per app. | Accessibility |

Timers, the note, to-dos, the shelf, colours and pins are the same everywhere.

## Things to know

- **Terminal.** It runs your own login shell, starts the first time you open its tab, and keeps going while the island is closed. Click in it to type. The island then stays open until you click somewhere else or press ⌘W. Commands have whatever permissions you've given Sill. Programs can put text on your clipboard but can't read it, not even over SSH.
- **AI Usage.** It covers Claude Code. The limits come from `~/.claude.json` and the token counts from the logs in `~/.claude/projects`. Sill keeps sums, times, and hashes of reply and file names, never a prompt or an answer. When you open it and the limits are over ten minutes old, it runs `claude -p /usage`, which uses no tokens. A limit whose window has ended shows a dash until there's a fresh figure.
- **Dock.** The module hides the Mac's own Dock with a very long auto-hide delay. The old settings are saved first and put back on quit. After a crash, opening Sill again fixes it, or run `scripts/restore-dock.sh`.
- **Clipboard.** History is encrypted with a key in the login keychain. Copies marked private and password apps are skipped. Card numbers, keys and six-digit codes are hidden, never saved, and forgotten after ten minutes.
- **Menu bar on a notch.** macOS drops items that don't fit beside the notch. The compact style is the narrowest.
- **Private parts of macOS.** An update can break these: now playing (MediaRemote, through `osascript`), raw touches (MultitouchSupport), brightness (DisplayServices), light or dark (SkyLight), lock (login) and temperatures (AppleSMC). Each does nothing if macOS changes it.
- Data lives in `~/Library/Application Support/Sill`. Set `SILL_FOLDER` to use another folder.

## Check

```
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
xcodegen generate
xcodebuild -project Sill.xcodeproj -scheme Sill -derivedDataPath build/dd -skipPackagePluginValidation test
scripts/selftest.sh        # live check against a fake player, repository, server and shell, about 45 seconds
build/dd/Build/Products/Debug/Sill.app/Contents/MacOS/Sill --snapshots <folder>  # pictures of every screen, with made-up data
```

`-skipPackagePluginValidation` lets SwiftTerm's build step run without asking. All it does is write the library's version into its code.

## Licence

[MIT](LICENSE). SwiftTerm is a separate project under its own MIT licence.
