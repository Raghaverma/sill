<div align="center">

<img src="docs/icon.png" width="112" alt="Sill's icon: the sun going down behind a window ledge">

# Sill

**Say hello to Sill, the app that puts the empty edges of your Mac to work!**

Your notch does nothing. Your Dock opens apps and stops there. Your trackpad moves a pointer. With Sill, you point at the notch for music, files, your Claude limits and a real terminal. You double-tap ⌘ for everything you've copied, and drag a window to an edge to snap it into place. It's one free app in six parts, and every part has its own switch.

[![Licence: MIT](https://img.shields.io/github/license/Raghaverma/sill?label=licence&color=f29933)](LICENSE)
[![macOS 26 or later](https://img.shields.io/badge/macOS-26%20or%20later-2b2733?logo=apple&logoColor=white)](#-install)
[![Apple silicon](https://img.shields.io/badge/Apple-silicon-2b2733)](#-install)
[![Made with Swift](https://img.shields.io/badge/made%20with-Swift-f05138?logo=swift&logoColor=white)](#-build-and-test)
[![Latest release](https://img.shields.io/github/v/release/Raghaverma/sill?label=latest&color=f29933)](https://github.com/Raghaverma/sill/releases/latest)

---

[What's inside](#-whats-inside) · [Install](#-install) · [Shortcuts](#-shortcuts) · [Privacy](#-privacy) · [Good to know](#-good-to-know) · [Build and test](#-build-and-test)

<img src="docs/pictures/hero.webp" width="960" alt="A Mac at sunset with Sill running: the notch opened into a music player, a searchable clipboard, a card with Claude's limits, and a glass Dock with live widgets">

</div>

## ✨ What's inside

### 🏝️ Island

*Rest the pointer on the notch and it opens.*

<table>
<tr>
<td width="50%"><img src="docs/pictures/island-terminal.webp" alt="A terminal inside the notch, showing a Git status and a passing test run"></td>
<td width="50%"><img src="docs/pictures/island-ai.webp" alt="Claude's 5-hour and weekly limits in the notch, with tokens by day and by model"></td>
</tr>
</table>

- 🎵 **What's playing**, from Music, Spotify or a browser tab, with a scrubber and controls
- 💻 **A real terminal.** It's your own shell, and it's still running when you come back
- 🤖 **Claude limits.** How much is gone, when it starts over, and your tokens by day and model
- 📥 **A shelf.** Drop files on the notch now, drag them out later
- ⏳ **Timers** that count down beside the notch, plus your next events, a note, recent copies and live stats

No notch? You get a small pill at the top of the screen instead.

### 🧊 Dock

*A glass Dock where the widgets do things.*

<img src="docs/pictures/dock.webp" alt="Sill's Dock with an app icon raised under the pointer and the music widget opened into a card">

- **12 live widgets** beside your apps, from music and timers to downloads and to-dos
- **Click** one for its quick job, or **press and hold** to open it into a card
- It steps aside when a window needs the room
- Quit Sill and your own Dock is back exactly as it was

### 📋 Clipboard

*Double-tap ⌘. There's everything you copied.*

<img src="docs/pictures/clipboard.webp" width="820" alt="The clipboard panel: a search field, a list of copied text, links, code and colours, and a big preview">

- Search forgives typos and understands words like "yesterday"
- **⌘K changes a copy before you paste it**, 19 different ways: tidy JSON, a link without its tracking, a colour as OKLCH
- Pin what you use often, and paste any of the last nine with ⌘1 to ⌘9
- Card numbers, keys and one-time codes are blurred, never saved, and gone in ten minutes

### 🪟 Tiles

*Drag a window to an edge, or press a shortcut.*

<img src="docs/pictures/tiles.webp" width="820" alt="A window being dragged to the left edge of the screen, with a glass preview that says Left half">

- **42 places**: halves, thirds, fourths, sixths, corners and more
- Press the same shortcut again and a half becomes two thirds, then a third
- ⌃⌥Space lays a grid over the screen, for any size you like
- ⌃⌥⌫ puts a window back the way it was

### 📊 Menu Bar

*Small readings. Click one to see what's behind it.*

<img src="docs/pictures/menubar.webp" alt="Sill's menu bar readings: processor, memory, temperature, network, battery, AI usage, Git, dev servers, a timer and to-dos">

<img src="docs/pictures/cards.webp" alt="Three cards: the processor by core, memory split into its parts, and network speeds, each with the apps using the most">

- **Find the culprit.** See which app is eating your memory, busying your processor or using your network
- **19 readings to choose from**, narrow enough to fit beside a notch
- For developers: Git branches, dev servers by port, and how close you are to a Claude limit

### 🖐️ Trackpad

*While you hold right ⌘, your trackpad is a control panel.*

<img src="docs/pictures/trackpad.webp" alt="The trackpad pad three ways: sliding an edge for volume, tapping play along the top, and drawing a circle in the middle">

- Slide the edges for brightness and volume, tap along the top for music, draw a circle for Mission Control
- Teach it shapes of your own, and give any app its own layout
- Let go and it's a trackpad again. Two fingers always belong to macOS

> [!TIP]
> **It all works as one.** Start a timer in the Dock and it finishes beside the notch. There's one note, one shelf, one to-do list and one set of pins, wherever you look for them.

## 🚀 Install

**You'll need** a Mac with Apple silicon and macOS 26 or later.

1. Download **[Sill.dmg](https://github.com/Raghaverma/sill/releases/latest/download/Sill.dmg)**.
2. Open it and drag **Sill** into **Applications**.
3. Get it past macOS, using either way below. You do this once for each version.

> [!IMPORTANT]
> Sill isn't notarized by Apple, because that takes a paid developer account. So the first time, macOS says it can't check Sill for malware and won't open it. That's expected. If you'd rather not take our word for it, all the code is here to read, and you can [build it yourself](#build-it-yourself).

**The quick way.** Paste this into Terminal, then open Sill as usual. It takes off the mark macOS puts on downloads:

```sh
xattr -dr com.apple.quarantine /Applications/Sill.app
```

**The other way.** Try to open Sill and close the warning. Then go to **System Settings › Privacy & Security**, scroll down to the message about Sill, and click **Open Anyway**.

### Updating

Sill doesn't update itself yet. Quit it, download the new version and drag it over the old one. Your settings stay. Without an Apple certificate, macOS takes each version for a new app, so it asks for Accessibility again. It may also ask for your password so Sill can reach the key to your clipboard history. Choose **Always Allow**.

### Build it yourself

You'll also need Xcode 26 or later and [Homebrew](https://brew.sh). Then it's a few lines to paste, and a few minutes the first time. Go and make some tea. 🍵

```sh
brew install xcodegen
git clone https://github.com/Raghaverma/sill.git
cd sill
ADHOC=1 scripts/build.sh install
open ~/Applications/Sill.app
```

> [!NOTE]
> `ADHOC=1` signs Sill for your Mac only, so you don't need an Apple developer account. Got an Apple certificate? Put your team ID in `project.yml` under `DEVELOPMENT_TEAM`, leave out `ADHOC=1`, and macOS remembers Sill's permissions between builds.

### Your first minute

1. **Pick your parts.** Sill opens its settings, where you can switch any part on or off. All but the Dock start on, because the Dock takes the place of your Mac's own.
2. **Allow Accessibility.** macOS needs it before any app can move windows, notice a double tap, paste for you or listen to the trackpad.
3. **Point at the notch.** That's it, you're in.

<div align="center">
<img src="docs/pictures/map.webp" width="620" alt="Sill's settings show a small Mac where each part lights up when it's on">
</div>

## 🎹 Shortcuts

| To do this | Press |
|---|---|
| Open the clipboard | Double-tap <kbd>⌘</kbd>, or <kbd>⌃</kbd><kbd>⌘</kbd><kbd>V</kbd> |
| Paste as plain text | <kbd>⇧</kbd><kbd>↩</kbd> |
| Change a copy, then paste | <kbd>⌘</kbd><kbd>K</kbd> |
| Snap to a half | <kbd>⌃</kbd><kbd>⌥</kbd> and an arrow key |
| Snap to a corner | <kbd>⌃</kbd><kbd>⌥</kbd> and <kbd>U</kbd> <kbd>I</kbd> <kbd>J</kbd> <kbd>K</kbd> |
| Snap to a third | <kbd>⌃</kbd><kbd>⌥</kbd> and <kbd>D</kbd> <kbd>F</kbd> <kbd>G</kbd> |
| Snap to two thirds | <kbd>⌃</kbd><kbd>⌥</kbd> and <kbd>E</kbd> <kbd>R</kbd> <kbd>T</kbd> |
| Fill the screen, centre, or put back | <kbd>⌃</kbd><kbd>⌥</kbd> and <kbd>↩</kbd> <kbd>C</kbd> <kbd>⌫</kbd> |
| Pick any size on a grid | <kbd>⌃</kbd><kbd>⌥</kbd><kbd>Space</kbd> |
| Send a window to another display | <kbd>⌃</kbd><kbd>⌥</kbd><kbd>⌘</kbd> and <kbd>←</kbd> <kbd>→</kbd> |
| Use the trackpad's controls | Hold right <kbd>⌘</kbd> |
| Close the island | Click elsewhere, or <kbd>⌘</kbd><kbd>W</kbd> |

You can change every window shortcut, the double-tap key and the trackpad key in Settings.

## 🔒 Privacy

**No account. No analytics. No network code of its own.** What Sill knows about you stays on your Mac.

- **Your clipboard** is encrypted with a key in your keychain. Sill skips password managers and anything an app marks as private.
- **AI Usage** reads limits, times and token counts from what Claude Code keeps on your Mac. It never keeps a prompt or an answer, and never sees your sign-in.
- **The one exception:** if those limits are over ten minutes old when you look, Sill runs your own `claude` tool to refresh them. That goes online and uses no tokens. You can switch it off in Settings, under Island.
- **The terminal** says no when a server you're connected to asks it for your clipboard.

Sill asks for a permission only when something needs it:

| Permission | What it's for | If you say no |
|---|---|---|
| Accessibility | Moving windows, the ⌘ double tap, pasting for you, the trackpad, unread badges | The island, Dock and menu bar still work, and ⌃⌘V still opens the clipboard |
| Paste from Other Apps | Keeping your clipboard history | macOS may ask you each time you copy |
| Calendar | Your next events | Up Next stays empty |
| Downloads folder | The Downloads widget | That widget stays empty |

## 🪶 Light on its feet

Measured on a MacBook Air with an M2 and 8 GB of memory:

| | Memory | Processor |
|---|---|---|
| Just opened, sitting idle | 15 MB | 0.6% of one core |
| After an hour of real use, with five parts on | 44 MB | About 2% of one core |

## 💬 Good to know

<details>
<summary><b>My Dock has disappeared!</b></summary>
<br>

Sill's Dock hides your Mac's own while it's on. Turn off the Dock part or quit Sill, and yours comes back as you left it. If Sill was removed while its Dock was on, run `scripts/restore-dock.sh`.
</details>

<details>
<summary><b>Windows won't snap, or double-tap ⌘ does nothing</b></summary>
<br>

Both need Accessibility. Open **System Settings › Privacy & Security › Accessibility** and turn Sill on. If it's already on and you've just updated or rebuilt Sill, remove it from that list and add it again.
</details>

<details>
<summary><b>One of my menu bar readings is missing</b></summary>
<br>

macOS hides whatever doesn't fit beside the notch. Turn off a reading you don't need, or use the compact style.
</details>

<details>
<summary><b>AI Usage shows a dash instead of a number</b></summary>
<br>

That limit has started over since Claude Code last checked, so the old figure means nothing. Press Refresh for a new one. AI Usage only covers Claude Code for now.
</details>

<details>
<summary><b>Will it run on macOS 15, or on an Intel Mac?</b></summary>
<br>

No. Sill is built around the glass that arrived in macOS 26, and only builds for Apple silicon.
</details>

<details>
<summary><b>Could a macOS update break it?</b></summary>
<br>

Parts of it, yes. Some things here have no official way in, so Sill uses private parts of macOS: what's playing (MediaRemote), raw touches (MultitouchSupport), brightness (DisplayServices), light and dark (SkyLight), locking the screen (login) and temperatures (AppleSMC). If one of them changes, that feature stops and the rest carries on. It's also why Sill can't be on the App Store.
</details>

## 🔧 Build and test

```sh
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
xcodegen generate

# Unit tests
xcodebuild -project Sill.xcodeproj -scheme Sill -derivedDataPath build/dd \
  -skipPackagePluginValidation ARCHS=arm64 ONLY_ACTIVE_ARCH=YES test

# A live check of the real thing, with a pretend music player, repository, server and shell
scripts/selftest.sh

# Redraw the pictures on this page
build/dd/Build/Products/Debug/Sill.app/Contents/MacOS/Sill --pictures <folder>
```

`-skipPackagePluginValidation` lets SwiftTerm's build step run without asking. All it does is write the library's version into its code. On a Mac that's short of memory, `JOBS=2 scripts/build.sh` goes easier on it. `scripts/package.sh` makes the download for a release.

| Where | What |
|---|---|
| `Sources/Island`, `Dock`, `Clipboard`, `Tiles`, `MenuBar`, `Trackpad` | The six parts |
| `Sources/Core` | What they share: readings, timers, now playing, shortcuts, permissions |
| `Sources/Cards` | The cards that open from the Dock and the menu bar |
| `~/Library/Application Support/Sill` | Your settings and data. Set `SILL_FOLDER` to use another folder |

## 🤝 Contributing

Found a bug, or have an idea? Open an issue or send a pull request, both are very welcome. Please run the unit tests and `scripts/selftest.sh` first.

**Not here yet:** updating itself, song lyrics, saved window layouts, and AI tools other than Claude Code. Any of them would make a great first pull request.

## 🙏 Thanks

- [SwiftTerm](https://github.com/migueldeicaza/SwiftTerm) by Miguel de Icaza, the terminal in the notch
- [XcodeGen](https://github.com/yonaskolb/XcodeGen) by Yonas Kolb, which keeps the Xcode project out of the repo
- You, for reading this far down 🌅

## 📄 Licence

[MIT](LICENSE). Use it, change it, share it. SwiftTerm has an MIT licence of its own, which comes [inside the app](Resources/Licences.txt).

<sub>Sill is an independent project, not made or endorsed by Apple or Anthropic. The pictures show Sill's real interface with made-up data.</sub>
