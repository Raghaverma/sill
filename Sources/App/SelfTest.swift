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

    static func run() -> Never {
        setvbuf(stdout, nil, _IOLBF, 0)
        Disk.folder = FileManager.default.temporaryDirectory.appendingPathComponent("sill-selftest-\(getpid())")
        let env = ProcessInfo.processInfo.environment
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        app.finishLaunching()
        let p = Prefs.shared, m = Modules.shared
        p.dock.hideMacDock = false
        p.dock.hiding = .never
        p.menubar = MenuBarPrefs(items: [.overview, .cpu, .git, .servers], repos: [env["SILL_REPO"]].compactMap { $0 })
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
        NowPlaying.shared.next(); wait(0.4)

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

        var moves = 0
        let counter = NSEvent.addGlobalMonitorForEvents(matching: [.mouseMoved, .leftMouseDragged]) { _ in moves += 1 }
        let c = cpuSeconds(); wait(8)
        if let counter { NSEvent.removeMonitor(counter) }
        let share = (cpuSeconds() - c) / 8
        check("idle processor use is under 3%", share < 0.03, String(format: "%.2f%% of a core, with %d mouse moves", share * 100, moves))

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
