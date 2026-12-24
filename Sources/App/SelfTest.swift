#if DEBUG
import SwiftUI

/// Runs the real modules for a few seconds and checks them against this Mac. Uses a temporary folder, and leaves the
/// clipboard, the Mac's Dock and every permission alone. scripts/selftest.sh provides the fake player, repository and server.
@MainActor
enum SelfTest {
    private static var failures = 0
    private static func check(_ name: String, _ ok: Bool, _ detail: String = "") { print(ok ? "ok  " : "FAIL", name, detail); if !ok { failures += 1 } }
    private static func wait(_ s: Double, until done: () -> Bool = { false }) { let end = Date() + s; while Date() < end, !done() { RunLoop.main.run(until: Date() + 0.05) } }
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
    private static func terminal(_ island: IslandController, folder: String?) {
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
        guard let panel = NSApp.windows.first(where: { $0.isVisible && $0.level.rawValue == Int(CGWindowLevelForKey(.mainMenuWindow)) + 3 }) else { check("the island has a window", false); return }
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

    static func run() -> Never {
        setvbuf(stdout, nil, _IOLBF, 0)
        Disk.folder = FileManager.default.temporaryDirectory.appendingPathComponent("sill-selftest-\(getpid())")
        let env = ProcessInfo.processInfo.environment
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        app.finishLaunching()
        app.mainMenu = AppDelegate.keyMenu()
        let p = Prefs.shared, m = Modules.shared
        p.dock.hideMacDock = false
        p.dock.hiding = .never
        p.menubar = MenuBarPrefs(items: [.overview, .cpu, .temperature, .ai, .git, .servers], repos: [env["SILL_REPO"]].compactMap { $0 })
        p.general.freshLimits = false
        p.enabled = [.island, .dock, .tiles, .menubar]
        m.apply()
        wait(2.5)

        let windows = NSApp.windows.filter(\.isVisible)
        let screen = NSScreen.screens[0], home = NSScreen.screens.first { $0.safeAreaInsets.top > 0 } ?? screen
        let island = windows.first { $0.level.rawValue == Int(CGWindowLevelForKey(.mainMenuWindow)) + 3 }
        check("island is at the top centre", island.map { abs($0.frame.midX - home.frame.midX) <= 1 && $0.frame.maxY == home.frame.maxY } ?? false, "\(island?.frame ?? .zero) notch \(m.island.model.place.hasNotch)")
        let shut = island?.frame.width ?? 0
        m.island.open(.stats); wait(0.6)
        check("island opens", (island?.frame.width ?? 0) > 560, "\(island?.frame.size ?? .zero)")
        m.island.model.isOpen = false; wait(1)
        check("island closes and gives the menu bar back", abs((island?.frame.width ?? 0) - shut) < 160, "\(island?.frame.size ?? .zero)")

        let bar = m.dock.barFrame ?? .zero
        check("dock fits the screen", bar.width > 200 && bar.width <= screen.frame.width && abs(bar.midX - screen.frame.midX) < 2, "\(bar) \(m.dock.model.apps.count) apps")
        check("dock lets clicks through away from the bar", windows.first { $0.level.rawValue == Int(CGWindowLevelForKey(.dockWindow)) }?.ignoresMouseEvents == !bar.contains(NSEvent.mouseLocation))
        check("tiles stay above the dock", TilesController.area(screen).maxY <= screen.frame.height - bar.height + 1)
        check("shortcuts registered", m.tiles.taken.isEmpty, "taken: " + m.tiles.taken.map(\.label).joined(separator: " "))

        wait(3) { NowPlaying.shared.track != nil }
        check("reads the playing track", NowPlaying.shared.track?.title == "Probe Song", NowPlaying.shared.track?.title ?? "nothing")
        // Only ever skip the fake player's track, never something the user is listening to.
        if NowPlaying.shared.track?.title == "Probe Song" { NowPlaying.shared.next(); wait(0.4) }

        let places = m.menubar.places
        check("menu bar items are on screen", places.count == 6 && places.values.allSatisfy { r in r.width > 10 && NSScreen.screens.contains { $0.frame.intersects(r) } }, places.values.map { "\(Int($0.minX)),\(Int($0.minY)) \(Int($0.width)) wide" }.sorted().joined(separator: " · "))
        wait(8) { Temperature.shared.processor != nil }
        check("reads temperatures", Temperature.shared.processor != nil, "\(Temperature.text(Temperature.shared.processor)) \(Temperature.text(Temperature.shared.graphics))")

        let began = Date()
        check("limits don't wait for the logs", AIUsage.shared.asOf != nil || !AIUsage.shared.isHere, AIUsage.shared.summary == nil ? "the logs are still being counted" : "the logs were quicker")
        wait(60) { AIUsage.shared.summary != nil }
        if let s = AIUsage.shared.summary {
            check("counts Claude Code's replies", true, String(format: "in %.1f s or less", Date().timeIntervalSince(began) + 2.5))
            for x in s.models { print("info usage", x.name, x.totals.written, x.totals.read, x.totals.replies) }
            print("info limits", AIUsage.shared.limits.map { "\($0.name) \(Figure.percent($0.used))" }.joined(separator: ", "))
        } else { check("counts Claude Code's replies", !AIUsage.shared.isHere) }

        cards()
        terminal(m.island, folder: env["SILL_REPO"])

        let g = DevTools.shared.repos.first
        check("reads git", g?.changes == 1 && g?.branch == "trunk", "\(g?.branch ?? "none") \(g?.changes ?? -1)")
        let port = env["SILL_PORT"].flatMap(Int.init)
        wait(10) { DevTools.shared.servers.contains { $0.port == port } }
        check("finds a dev server", DevTools.shared.servers.contains { $0.port == port }, DevTools.shared.servers.map { "\($0.port) \($0.name)" }.joined(separator: ", "))
        check("reads the volume", Volume.level != nil, "\(Volume.level ?? -1) \(Volume.deviceName)")
        print("info", "brightness", Brightness.level.map { "\($0)" } ?? "unavailable")

        let service = "in.raghav.sill.selftest"
        let sealed = Vault(service: service)?.seal(Data("x".utf8))
        check("keychain key survives", sealed.flatMap { Vault(service: service)?.open($0) } == Data("x".utf8))
        SecItemDelete([kSecClass: kSecClassGenericPassword, kSecAttrService: service] as CFDictionary)

        // The AI check runs twice a minute and would land in some of these windows and not in others, so it's measured by itself.
        p.menubar.items.removeAll { $0 == .ai }; m.apply(); wait(1.5)
        var moves = 0
        let counter = NSEvent.addGlobalMonitorForEvents(matching: [.mouseMoved, .leftMouseDragged]) { _ in moves += 1 }
        var c = cpuSeconds(); wait(8)
        if let counter { NSEvent.removeMonitor(counter) }
        let share = (cpuSeconds() - c) / 8
        // This build isn't optimised, and uses about twice what the real one does. The point is to catch work that never stops.
        check("idle processor use is under 4%", share < 0.04, String(format: "%.2f%% of a core, with %d mouse moves", share * 100, moves))
        let ai = AIUsage.shared
        for name in ["first, with what's new since", "second, with nothing new"] {
            c = cpuSeconds(); ai.looked(); wait(20) { !ai.isReadingLogs }; wait(0.2)
            print("info", name + ":", String(format: "one AI usage check takes %.0f ms of processor time", max(0, cpuSeconds() - c - share * 0.3) * 1000))
        }

        // Last, because the bell keeps macOS's audio engine busy for a few seconds and would count as idle use.
        var rang = false
        TimerCenter.shared.onRing = { _ in rang = true }
        TimerCenter.shared.start(minutes: 1.0 / 60); wait(2.5) { rang }
        check("a timer rings", rang)

        m.stopAll(); NowPlaying.shared.stop()
        check("everything is put away", !NSApp.windows.contains { $0.isVisible && $0 is FloatingPanel })
        try? FileManager.default.removeItem(at: Disk.folder)
        print(failures == 0 ? "PASS" : "\(failures) FAILED")
        exit(failures == 0 ? 0 : 1)
    }
}
#endif
