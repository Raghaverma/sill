#if DEBUG
import SwiftUI

/// Runs the real modules for a few seconds and checks them against this Mac. Uses a temporary folder, and leaves the
/// clipboard, the Mac's Dock and every permission alone. scripts/selftest.sh provides the fake player, repository and server.
@MainActor
enum SelfTest {
    private static var failures = 0
    private static func check(_ name: String, _ ok: Bool, _ detail: String = "") { print(ok ? "ok  " : "FAIL", name, detail); if !ok { failures += 1 } }
    private static func wait(_ s: Double, until done: () -> Bool = { false }) { let end = Date() + s; while Date() < end, !done() { RunLoop.main.run(until: Date() + 0.05) } }
    /// The same, but passing on the mouse and the keyboard as well, as a running app does.
    private static func live(_ s: Double) { let end = Date() + s; while Date() < end { if let e = NSApp.nextEvent(matching: .any, until: min(end, Date() + 0.05), inMode: .default, dequeue: true) { NSApp.sendEvent(e) } } }
    private static func cpuSeconds() -> Double { var u = rusage(); getrusage(RUSAGE_SELF, &u); return Double(u.ru_utime.tv_sec + u.ru_stime.tv_sec) + Double(u.ru_utime.tv_usec + u.ru_stime.tv_usec) / 1e6 }

    /// Opens each reading's card on real figures, and checks that closing it stops the measuring.
    private static func cards() {
        let mac = SystemMonitor.shared, before = mac.readers
        // At the edge of the screen, and only for as long as it takes to measure.
        let area = NSScreen.screens[0].frame, anchor = NSRect(x: area.maxX - 60, y: area.maxY - 30, width: 40, height: 24)
        for k in [MenuBarItem.cpu, .memory, .network, .disk, .temperature, .battery] {
            guard let card = k.card else { continue }
            let top = TopApps.using(k == .memory ? .memory : k == .network ? .network : .processor)
            CardPanel.shared.show("test-" + k.rawValue, anchor: anchor, below: true, quietly: true) { MenuBarCard(card: card) }
            wait(k.title == "Network" ? 7 : 5) { k == .disk ? mac.diskReadHistory.contains { $0 > 0 } : [.temperature, .battery].contains(k) || top.isMeasured }
            wait(0.2)
            let window = NSApp.windows.first { $0.isVisible && $0.level == .popUpMenu }, size = window?.contentView?.fittingSize ?? .zero
            let list = [.cpu, .memory, .network].contains(k) ? top.apps : []
            var ok = window != nil && abs(size.height - (window?.frame.height ?? 0)) < 1 && size.height > 150
            if [.cpu, .memory].contains(k) { ok = ok && list.count == 5 && list[0].value > 0 }
            if k == .cpu { ok = ok && list.reduce(0) { $0 + $1.value } <= 1.05 }
            check("\(k.title) has its own card", ok, "\(Int(size.width)) x \(Int(size.height))" + (list.isEmpty ? "" : ", most used by an app: " + (k == .cpu ? Figure.share(list[0].value) : k == .memory ? Figure.memory(UInt64(list[0].value)) : Figure.speed(list[0].value))))
        }
        let m = mac.memoryParts
        check("memory adds up", m.used > 0 && m.used + m.cached <= mac.memoryTotal && m.app > 0 && m.wired > 0, "\(Figure.memory(m.used)) used, \(Figure.memory(m.cached)) cached, \(Figure.memory(mac.swapUsed)) swapped, pressure \(mac.pressure)")
        check("knows the connection", Connection.now()?.address?.contains(".") ?? true, Connection.now()?.kind ?? "offline")
        CardPanel.shared.close(); wait(0.5)
        check("closing a card stops its measuring", !TopApps.Kind.allCases.contains { TopApps.using($0).isShown } && mac.readers == before, "still reading: " + mac.readers.sorted().joined(separator: ", "))
    }

    /// The island's shell and keyboard. While a window here has the keyboard, only a note or `cat` is behind it, in case the user is typing.
    private static func terminal(_ island: IslandUnit, folder: String?) {
        let t = IslandTerminal.shared, out = (folder ?? NSTemporaryDirectory()) + "/../shell.txt"
        island.open(.terminal); wait(8) { t.text.contains { !$0.isWhitespace } }; wait(1.5)
        t.type("[[ -o login ]] && print -r -- \"sill-$((40 + 2)) $TERM_PROGRAM $PWD\" > '\(out)'\n")
        func said() -> String { ((try? String(contentsOfFile: out, encoding: .utf8)) ?? "").trimmingCharacters(in: .whitespacesAndNewlines) }
        wait(6) { !said().isEmpty }
        check("the shell runs commands as a login shell", said() == "sill-42 Sill " + FileManager.default.homeDirectoryForCurrentUser.path, said())
        let shell = t.view
        island.close(); wait(0.8); island.open(); wait(0.6)
        check("the shell outlives a closed island", t.view === shell && !t.hasEnded && t.text.contains("sill-"))
        try? FileManager.default.removeItem(atPath: out)

        // Taking the keyboard for a moment would swallow what the user types, so wait for a pause.
        let quiet = { CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: .keyDown) > 4 }
        wait(15, until: quiet)
        guard quiet() else { print("info keyboard checks skipped, the user is typing"); island.close(); return }
        // As with a second display: opening one island closes the other, and the terminal goes along.
        Modules.shared.island.addTwin(); let twin = Modules.shared.island.all.last!
        island.open(.terminal); wait(0.7)
        let first = t.view?.window === island.panel
        twin.open(.terminal); wait(0.9)
        check("the terminal moves to the island that's open", first && t.view?.window === twin.panel && !island.model.isOpen && t.view?.superview?.window != nil && t.text.contains("sill-"))
        island.open(.terminal); wait(0.9)
        check("and back again", t.view?.window === island.panel && !twin.model.isOpen)
        Modules.shared.island.removeTwin(); wait(0.3)

        let panel = island.panel
        t.start(["/bin/cat"]); wait(0.4)
        check("opening doesn't take the keyboard", !panel.isKeyWindow)
        if let v = t.view, let e = NSEvent.mouseEvent(with: .leftMouseDown, location: v.convert(NSPoint(x: v.bounds.midX, y: v.bounds.midY), to: nil), modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                                      windowNumber: panel.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1) { panel.sendEvent(e) }
        wait(0.2)
        check("a click in the terminal gives it the keyboard", panel.isKeyWindow && panel.firstResponder === t.view)
        island.close(); wait(0.3)
        check("closing gives the keyboard back", !panel.isKeyWindow && panel.isVisible)
        island.open(.terminal); island.model.onSelect?(.terminal); wait(0.6)
        check("choosing the tab gives it the keyboard too", panel.isKeyWindow && panel.firstResponder === t.view)
        island.close(); wait(0.3)

        SharedStore.shared.note = "one two three"
        island.open(.notes); wait(0.6)
        func find(_ v: NSView?) -> NSTextView? { v.flatMap { $0 as? NSTextView ?? $0.subviews.lazy.compactMap(find).first } }
        guard let text = find(panel.contentView) else { check("the note has a text field", false); return }
        panel.makeKey(); panel.makeFirstResponder(text)
        func selectAll() -> Int {
            text.setSelectedRange(NSRange(location: 0, length: 0))
            if let e = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: .command, timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: panel.windowNumber, context: nil,
                                        characters: "a", charactersIgnoringModifiers: "a", isARepeat: false, keyCode: 0) { NSApp.sendEvent(e) }
            return text.selectedRange().length
        }
        let menu = NSApp.mainMenu
        NSApp.mainMenu = nil
        let without = selectAll()
        NSApp.mainMenu = menu
        let with = selectAll()
        check("⌘A works in a text field", with == 13, "\(with) of 13 letters; without the Edit menu, \(without)")
        island.close(); wait(0.3)
        check("and the keyboard is back again", !panel.isKeyWindow)
    }

    /// Refreshes the limits once through the user's own claude tool, and says whether that worked.
    static func ask() -> Never {
        setvbuf(stdout, nil, _IOLBF, 0)
        Disk.folder = FileManager.default.temporaryDirectory.appendingPathComponent("sill-ask-\(getpid())")
        try? FileManager.default.createDirectory(at: Disk.folder, withIntermediateDirectories: true)
        Prefs.shared.general.freshLimits = false
        let ai = AIUsage.shared
        ai.want("ask"); wait(10) { ai.asOf != nil }
        let before = ai.asOf, began = Date()
        ai.ask(); wait(50) { !ai.isAsking }
        let took = Date().timeIntervalSince(began)
        wait(10) { ai.asOf != before }
        print("tool", AIUsage.tool ?? "none", "| before", before.map { "\($0)" } ?? "nothing", "| after", ai.asOf.map { "\($0)" } ?? "nothing", String(format: "| %.1f s |", took), ai.problem ?? "no problem")
        for l in ai.limits { print("  ", l.name, Figure.percent(l.used), l.resets.map { LimitMeters.when($0) } ?? "", l.hasEnded(at: Date()) ? "ended" : "") }
        try? FileManager.default.removeItem(at: Disk.folder)
        exit(ai.asOf != before ? 0 : 1)
    }

    /// The island on the main display, in whichever design it has.
    private static func design(_ m: Modules) {
        let unit = m.island.main!, island = unit.panel, isGlass = !unit.model.place.hasNotch
        let home = NSScreen.screens.first { $0.frame.minX <= island.frame.midX && $0.frame.maxX >= island.frame.midX && $0.frame.maxY == island.frame.maxY } ?? NSScreen.screens[0]
        let menuBar = max(home.frame.maxY - home.visibleFrame.maxY, 24), name = isGlass ? "glass island: " : "notch island: "
        /// What a click there would land on, the way macOS decides it: see-through parts of a window don't count.
        func lands(_ x: CGFloat, _ y: CGFloat) -> Bool { NSWindow.windowNumber(at: NSPoint(x: home.frame.midX + x, y: home.frame.maxY - y), belowWindowWithWindowNumber: 0) == island.windowNumber }
        check(name + "at the top centre of every display", m.island.all.count == NSScreen.screens.count && abs(island.frame.midX - home.frame.midX) <= 1 && island.frame.maxY == home.frame.maxY, "\(island.frame), \(NSScreen.screens.count) displays")
        if isGlass {
            unit.model.place.isNarrow = true; wait(0.6)
            check(name + "on a small screen the capsule leaves out the words", unit.model.line?.text == nil && unit.model.size.width < 80 && !lands(50, menuBar / 2), "\(unit.model.size)")
            unit.model.place.isNarrow = false; wait(0.6)
            let line = unit.model.line
            check(name + "on others it names the song and fits the menu bar", line?.text == "Probe Song" && line?.detail == "Probe Artist" && unit.model.size.height < menuBar && lands(-80, menuBar / 2), "\(unit.model.size) in \(menuBar)")
        }
        let shut = island.frame.width
        unit.open(.stats); wait(0.8)
        check(name + "opens", island.frame.width > 600 && m.island.isOpen, "\(island.frame.size)")
        if isGlass { check(name + "the open card hangs below the menu bar", unit.model.top >= menuBar + 4, "\(unit.model.top) under \(menuBar)") }
        check(name + "a click on it lands on it", lands(-200, unit.model.top + 100))
        check(name + "menus beside it still get their clicks", !lands(-350, menuBar / 2) && !lands(350, menuBar / 2) && (!isGlass || !lands(-250, menuBar / 2)))
        unit.close(); wait(0.9)
        check(name + "closes and gives the menu bar back", abs(island.frame.width - shut) < 160 && !m.island.isOpen, "\(island.frame.size)")
        guard isGlass else { return }

        // With nothing to say it's a handle, and clicks around it are the menu bar's.
        Prefs.shared.island.showMusic = false; wait(0.9)
        check(name + "with nothing to say it's only a handle", unit.model.size == IslandPlace.handle && lands(0, 4) && !lands(60, 4), "\(island.frame.size)")
        let board = NSPasteboard(name: .init("sill-selftest-\(getpid())"))
        board.clearContents(); board.setString("words", forType: .string); m.island.dragged(ended: false, board)
        let words = unit.model.live
        board.clearContents(); board.writeObjects([URL(fileURLWithPath: "/etc/hosts") as NSURL]); m.island.dragged(ended: false, board); wait(0.8)
        check(name + "a dragged file brings out somewhere to drop it, and dragged words don't", words == .none && unit.model.live == .file && unit.model.size.width > 100 && lands(0, menuBar / 2), "\(unit.model.size)")
        m.island.dragged(ended: true, board); board.releaseGlobally(); wait(0.8)
        check(name + "and it goes when the file does", unit.model.live == .none)

        // The pointer is the user's, so it's only borrowed when they've been away for a moment.
        let any = CGEventType(rawValue: ~0)!
        guard CGEventSource.secondsSinceLastEventType(.hidSystemState, eventType: any) > 10, let was = CGEvent(source: nil)?.location else { print("info pointer checks skipped, the user is here"); Prefs.shared.island.showMusic = true; return }
        let top = NSScreen.screens[0].frame.maxY - home.frame.maxY
        CGWarpMouseCursorPosition(CGPoint(x: home.frame.midX + 300, y: top + 200)); live(0.2)
        CGWarpMouseCursorPosition(CGPoint(x: home.frame.midX + 70, y: top + 1)); live(0.1)
        let early = unit.model.isOpen
        live(0.9)
        check(name + "opens when the pointer rests at the top edge near it", !early && unit.model.isOpen)
        CGWarpMouseCursorPosition(CGPoint(x: home.frame.midX, y: top + 500)); live(1)
        check(name + "and closes when it leaves", !unit.model.isOpen)
        CGWarpMouseCursorPosition(was); CGAssociateMouseAndMouseCursorPosition(1)
        Prefs.shared.island.showMusic = true; wait(0.5)
    }

    /// Everything on the screen, and the keyboard.
    private static func windows(_ env: [String: String]) {
        let p = Prefs.shared, m = Modules.shared
        // Not the AI reading: counting Claude's logs takes a while, and would still be going on while this measures idle use. The other half has it.
        p.menubar = MenuBarPrefs(items: [.overview, .cpu, .temperature, .network, .git, .servers], repos: [env["SILL_REPO"]].compactMap { $0 })
        p.enabled = [.island, .dock, .tiles, .menubar]
        m.apply()
        wait(2.5)
        wait(3) { NowPlaying.shared.track != nil }; wait(0.8)
        design(m)
        if m.island.main?.model.place.hasNotch == true { ThisMac.actsAsDesktop = true; m.island.stop(); m.island.start(); wait(0.8); design(m); ThisMac.actsAsDesktop = false; m.island.stop(); m.island.start(); wait(0.5) }

        let windows = NSApp.windows.filter(\.isVisible), screen = NSScreen.screens[0]
        let bar = m.dock.barFrame ?? .zero
        check("dock fits the screen", bar.width > 200 && bar.width <= screen.frame.width && abs(bar.midX - screen.frame.midX) < 2, "\(bar) \(m.dock.model.apps.count) apps")
        check("dock lets clicks through away from the bar", windows.first { $0.level.rawValue == Int(CGWindowLevelForKey(.dockWindow)) }?.ignoresMouseEvents == !bar.contains(NSEvent.mouseLocation))
        check("tiles stay above the dock", TilesController.area(screen).maxY <= screen.frame.height - bar.height + 1)
        check("shortcuts registered", m.tiles.taken.isEmpty, "taken: " + m.tiles.taken.map(\.label).joined(separator: " "))

        check("reads the playing track", NowPlaying.shared.track?.title == "Probe Song", NowPlaying.shared.track?.title ?? "nothing")
        // Only ever skip the fake player's track, never something the user is listening to.
        if NowPlaying.shared.track?.title == "Probe Song" { NowPlaying.shared.next(); wait(0.4) }

        let places = m.menubar.places
        check("menu bar items are on screen", places.count == 6 && places.values.allSatisfy { r in r.width > 10 && NSScreen.screens.contains { $0.frame.intersects(r) } }, places.values.map { "\(Int($0.minX)),\(Int($0.minY)) \(Int($0.width)) wide" }.sorted().joined(separator: " · "))
        terminal(m.island.main!, folder: env["SILL_REPO"])

        wait(1.5)
        var moves = 0
        let counter = NSEvent.addGlobalMonitorForEvents(matching: [.mouseMoved, .leftMouseDragged]) { _ in moves += 1 }
        let c = cpuSeconds(); live(8)
        if let counter { NSEvent.removeMonitor(counter) }
        let share = (cpuSeconds() - c) / 8
        // This build isn't optimised, and uses about twice what the real one does. The point is to catch work that never stops.
        check("idle processor use is under 4%", share < 0.04, String(format: "%.2f%% of a core, with %d mouse moves", share * 100, moves))
        if share >= 0.04 {
            // It may not happen again, so say what it was busy with while it lasts.
            let file = NSTemporaryDirectory() + "sill-busy.txt", look = Process()
            look.executableURL = URL(fileURLWithPath: "/usr/bin/sample"); look.arguments = ["\(getpid())", "3", "-file", file]; look.standardOutput = FileHandle.nullDevice; look.standardError = FileHandle.nullDevice
            let c = cpuSeconds(); try? look.run(); live(3.5); print("info", String(format: "%.2f%% while looking.", (cpuSeconds() - c) / 3.5 * 100), "What it was doing is in", file)
        }
    }

    /// Everything Sill reads, with only two readings on the screen.
    private static func figures(_ env: [String: String]) {
        let p = Prefs.shared, m = Modules.shared
        p.menubar = MenuBarPrefs(items: [.git, .servers], repos: [env["SILL_REPO"]].compactMap { $0 })
        p.enabled = [.menubar]
        m.apply()
        Temperature.shared.want("test"); AIUsage.shared.want("test")
        wait(8) { Temperature.shared.processor != nil }
        check("reads temperatures", Temperature.shared.processor != nil, "\(Temperature.text(Temperature.shared.processor)) \(Temperature.text(Temperature.shared.graphics))")

        let began = Date()
        check("limits don't wait for the logs", AIUsage.shared.asOf != nil || !AIUsage.shared.isHere, AIUsage.shared.summary == nil ? "the logs are still being counted" : "the logs were quicker")
        wait(60) { AIUsage.shared.summary != nil }
        if let s = AIUsage.shared.summary {
            check("counts Claude Code's replies", true, String(format: "in %.1f s or less", Date().timeIntervalSince(began) ))
            for x in s.models { print("info usage", x.name, x.totals.written, x.totals.read, x.totals.replies) }
            print("info limits", AIUsage.shared.limits.map { "\($0.name) \(Figure.percent($0.used))" }.joined(separator: ", "))
        } else { check("counts Claude Code's replies", !AIUsage.shared.isHere) }

        cards()

        let g = DevTools.shared.repos.first
        check("reads git", g?.changes == 1 && g?.branch == "trunk", "\(g?.branch ?? "none") \(g?.changes ?? -1)")
        let port = env["SILL_PORT"].flatMap(Int.init)
        wait(10) { DevTools.shared.servers.contains { $0.port == port } }
        check("finds a dev server", DevTools.shared.servers.contains { $0.port == port }, DevTools.shared.servers.map { "\($0.port) \($0.name)" }.joined(separator: ", "))
        check("reads the volume", Volume.level != nil, "\(Volume.level ?? -1) \(Volume.deviceName)")
        print("info", "brightness", Brightness.level.map { "\($0)" } ?? "unavailable")

        let service = "in.raghav.sill.selftest"
        let sealed = Vault.find(service)?.seal(Data("x".utf8)), file = Disk.url("clipboard/handover").path
        func readable() -> Bool { sealed.flatMap { Vault.find(service)?.open($0) } == Data("x".utf8) }
        check("keychain key survives", readable() && !FileManager.default.fileExists(atPath: file))
        Vault.handOver(nil, service)
        let mode = (try? FileManager.default.attributesOfItem(atPath: file))?[.posixPermissions] as? Int
        SecItemDelete([kSecClass: kSecClassGenericPassword, kSecAttrService: service] as CFDictionary)
        let without = readable()
        Vault.settle(service)
        check("the next version is handed the key, then the file goes", mode == 0o600 && without && readable() && !FileManager.default.fileExists(atPath: file))
        SecItemDelete([kSecClass: kSecClassGenericPassword, kSecAttrService: service] as CFDictionary)

        wait(2)
        let ai = AIUsage.shared
        for name in ["first, with what's new since", "second, with nothing new"] {
            let c = cpuSeconds(); ai.looked(); wait(20) { !ai.isReadingLogs }; wait(0.2)
            print("info", name + ":", String(format: "one AI usage check takes %.0f ms of processor time", max(0, cpuSeconds() - c) * 1000))
        }


        // Last, because the bell keeps macOS's audio engine busy for a few seconds.
        var rang = false
        TimerCenter.shared.onRing = { _ in rang = true }
        TimerCenter.shared.start(minutes: 1.0 / 60); wait(2.5) { rang }
        check("a timer rings", rang)
        Temperature.shared.drop("test"); AIUsage.shared.drop("test")
    }

    /// Two halves, so scripts/selftest.sh can run them side by side: "windows" has the screen and the keyboard, and "figures" only reads.
    static func run(_ part: String) -> Never {
        setvbuf(stdout, nil, _IOLBF, 0)
        Disk.folder = FileManager.default.temporaryDirectory.appendingPathComponent("sill-selftest-\(getpid())")
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        app.finishLaunching()
        app.mainMenu = AppDelegate.keyMenu()
        let p = Prefs.shared
        p.dock.hideMacDock = false
        p.dock.hiding = .never
        p.general.freshLimits = false
        part == "figures" ? figures(ProcessInfo.processInfo.environment) : windows(ProcessInfo.processInfo.environment)

        Modules.shared.stopAll(); NowPlaying.shared.stop()
        check(part + ": everything is put away", !NSApp.windows.contains { $0.isVisible && $0 is FloatingPanel })
        try? FileManager.default.removeItem(at: Disk.folder)
        print(failures == 0 ? "PASS" : "\(failures) FAILED", part)
        exit(failures == 0 ? 0 : 1)
    }
}
#endif
