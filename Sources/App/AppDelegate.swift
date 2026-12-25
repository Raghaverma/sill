import ServiceManagement
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private var status: NSStatusItem?
    private var signals: [DispatchSourceSignal] = []
    private var testing: Bool { ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil || ProcessInfo.processInfo.environment["XCTestBundlePath"] != nil }

    func applicationDidFinishLaunching(_ n: Notification) {
        guard !testing else { return }
        // A second copy would fight the first over the Dock and the shortcuts. One with its own data folder is a test.
        if ProcessInfo.processInfo.environment["SILL_FOLDER"] == nil, let id = Bundle.main.bundleIdentifier, let other = NSRunningApplication.runningApplications(withBundleIdentifier: id).first(where: { $0 != .current }) {
            other.activate()
            exit(0)
        }
        Updater.shared.finishLastUpdate()
        // By then it's clear this version works, and won't be swapped back for one that needs the key where it was.
        DispatchQueue.main.asyncAfter(deadline: .now() + 8) { Vault.settle() }
        #if DEBUG
        // For scripts/updatetest.sh: macOS asking for a password holds everything up from here on.
        if FileManager.default.fileExists(atPath: Disk.url("test-wait").path) { Thread.sleep(forTimeInterval: 60) }
        #endif
        // If the last run crashed with the Mac's Dock hidden, give it back before anything else.
        if !Prefs.shared.enabled.contains(.dock) { MacDock.restore() }
        if !Prefs.shared.enabled.contains(.tiles) { MacTiling.restore() }

        NSApp.mainMenu = Self.keyMenu()
        makeMenu()
        Prefs.shared.onChange = { Modules.shared.apply() }
        Permissions.shared.onChange = { Modules.shared.restartForPermission() }
        Permissions.shared.watch()
        wireSigns()
        Modules.shared.apply()
        #if DEBUG
        if FileManager.default.fileExists(atPath: Disk.url("test-clip").path) { ClipHistory.shared.rehearse() }
        #endif
        Updater.shared.start()

        // Quit cleanly when told to from outside too, so the Mac's Dock always comes back.
        for s in [SIGTERM, SIGINT, SIGHUP] {
            signal(s, SIG_IGN)
            let source = DispatchSource.makeSignalSource(signal: s, queue: .main)
            source.setEventHandler { MainActor.assumeIsolated { NSApp.terminate(nil) } }
            source.resume()
            signals.append(source)
        }
        if !CommandLine.arguments.contains("--quiet"), !UserDefaults.standard.bool(forKey: "welcomed") {
            UserDefaults.standard.set(true, forKey: "welcomed")
            SettingsWindow.shared.show()
        }
    }

    func applicationWillTerminate(_ n: Notification) {
        guard !testing else { return }
        Prefs.shared.save()
        Updater.shared.quitting()
        if !Updater.shared.isLeaving { Vault.settle() }
        Modules.shared.stopAll()
        NowPlaying.shared.stop()
        KeepAwake.shared.off()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool { SettingsWindow.shared.show(); return false }

    /// The short messages in the island.
    private func wireSigns() {
        TimerCenter.shared.onRing = { Signs.shared.post(Sign(symbol: "bell.fill", text: $0.label), seconds: 6) }
        SystemMonitor.shared.onPower = { Signs.shared.post(Sign(symbol: $0.pluggedIn ? "bolt.fill" : "battery.75percent", text: "\($0.level)%")) }
        Volume.watch(level: {
            let muted = Volume.muted, v = Double(Volume.level ?? 0)
            Signs.shared.post(Sign(symbol: muted || v == 0 ? "speaker.slash.fill" : v < 0.5 ? "speaker.wave.1.fill" : "speaker.wave.3.fill", text: "Volume", level: muted ? 0 : v))
        }, device: { Signs.shared.post(Sign(symbol: "hifispeaker.fill", text: Volume.deviceName)) })
    }

    /// Never seen, because Sill has no menu bar of its own, but ⌘C, ⌘V, ⌘A and the rest only reach a text field through one.
    /// ⌘Q isn't here: with the keyboard in the island it would quit Sill when you meant the app in front.
    static func keyMenu() -> NSMenu {
        let bar = NSMenu()
        func add(_ title: String, _ items: [(String, Selector, String, NSEvent.ModifierFlags)]) {
            let menu = NSMenu(title: title), holder = NSMenuItem()
            for (name, action, key, flags) in items {
                let i = NSMenuItem(title: name, action: action, keyEquivalent: key)
                i.keyEquivalentModifierMask = flags
                menu.addItem(i)
            }
            holder.submenu = menu
            bar.addItem(holder)
        }
        add("Sill", [("Settings…", #selector(openSettings), ",", .command)])
        add("Edit", [("Undo", Selector(("undo:")), "z", .command), ("Redo", Selector(("redo:")), "z", [.command, .shift]), ("Cut", #selector(NSText.cut(_:)), "x", .command),
                     ("Copy", #selector(NSText.copy(_:)), "c", .command), ("Paste", #selector(NSText.paste(_:)), "v", .command), ("Select All", #selector(NSText.selectAll(_:)), "a", .command)])
        add("Window", [("Close", #selector(NSWindow.performClose(_:)), "w", .command), ("Minimise", #selector(NSWindow.performMiniaturize(_:)), "m", .command)])
        return bar
    }

    private func makeMenu() {
        let s = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        s.autosaveName = "sill-main"
        s.button?.image = SillMark.menuBar
        s.button?.setAccessibilityLabel("Sill")
        let menu = NSMenu()
        menu.delegate = self
        s.menu = menu
        status = s
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        for id in ModuleID.allCases {
            let i = NSMenuItem(title: id.title, action: #selector(toggleModule(_:)), keyEquivalent: "")
            i.target = self
            i.representedObject = id.rawValue
            i.state = Prefs.shared.enabled.contains(id) ? .on : .off
            menu.addItem(i)
        }
        menu.addItem(.separator())
        let update: String? = switch Updater.shared.state { case .available(let r): "Get Sill \(r.version)…"; case .ready(let r): "Restart to Update to \(r.version)"; default: nil }
        if let update {
            let i = NSMenuItem(title: update, action: #selector(getUpdate), keyEquivalent: "")
            i.target = self
            menu.addItem(i)
            menu.addItem(.separator())
        }
        if Prefs.shared.enabled.contains(.clipboard) {
            let paused = ClipHistory.shared.pausedUntil != nil
            let i = NSMenuItem(title: paused ? "Resume Clipboard" : "Pause Clipboard for an Hour", action: #selector(pauseClipboard), keyEquivalent: "")
            i.target = self
            menu.addItem(i)
            menu.addItem(.separator())
        }
        let settings = NSMenuItem(title: "Settings…", action: #selector(openSettings), keyEquivalent: ",")
        settings.target = self
        menu.addItem(settings)
        menu.addItem(NSMenuItem(title: "Quit Sill", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
    }

    @objc private func toggleModule(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let id = ModuleID(rawValue: raw) else { return }
        Prefs.shared.enabled.formSymmetricDifference([id])
    }
    @objc private func pauseClipboard() { ClipHistory.shared.pausedUntil == nil ? ClipHistory.shared.pause(for: 3600) : ClipHistory.shared.resume() }
    @objc private func openSettings() { SettingsWindow.shared.show() }
    @objc private func getUpdate() { if case .ready = Updater.shared.state { Updater.shared.install() } else { SettingsWindow.shared.show() } }
}

/// Sill's mark: a window with the sun low over its ledge.
enum SillMark {
    static let menuBar: NSImage = {
        let i = NSImage(size: NSSize(width: 18, height: 16), flipped: false) { _ in
            NSColor.black.setStroke()
            NSColor.black.setFill()
            let frame = NSBezierPath(roundedRect: NSRect(x: 3.25, y: 4, width: 11.5, height: 11), xRadius: 2.6, yRadius: 2.6)
            frame.lineWidth = 1.5
            frame.stroke()
            let sun = NSBezierPath()
            sun.appendArc(withCenter: NSPoint(x: 9, y: 4), radius: 3.4, startAngle: 0, endAngle: 180)
            sun.close()
            sun.fill()
            NSBezierPath(roundedRect: NSRect(x: 1, y: 1.5, width: 16, height: 2), xRadius: 1, yRadius: 1).fill()
            return true
        }
        i.isTemplate = true
        return i
    }()
}
