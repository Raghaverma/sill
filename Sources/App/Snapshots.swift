#if DEBUG
import SwiftUI

/// Draws every surface with made-up data and saves pictures of Sill's own windows. They sit behind the desktop, so nothing shows on screen.
@MainActor
enum Snapshots {
    /// Made-up data for everything, kept away from the user's own.
    static func prepare(_ folder: URL) {
        Disk.folder = FileManager.default.temporaryDirectory.appendingPathComponent("sill-snapshots-\(ProcessInfo.processInfo.processIdentifier)")
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        app.finishLaunching()

        SystemMonitor.shared.fake(); NowPlaying.shared.fake(); Agenda.shared.fake(); DevTools.shared.fake(); ClipHistory.shared.fake(); AIUsage.shared.fake(); Temperature.shared.fake(); TopApps.fake()
        Permissions.shared.fake(true)
        SharedStore.shared.note = "Paint for the hall, two litres.\nAsk Anu about Thursday."
        SharedStore.shared.todos = [Todo(text: "Book the hall"), Todo(text: "Send the invitations"), Todo(text: "Order flowers", done: true)]
        TimerCenter.shared.start(minutes: 25, label: "Focus")
        Prefs.shared.enabled = Set(ModuleID.allCases)
        let prompt = "\\033[1;36m~/Desktop/garden\\033[0m on \\033[1;35m\u{e0a0} main\\033[0m\\n\\033[1;32m➜\\033[0m "
        IslandTerminal.shared.start(["/bin/sh", "-c", "printf '" + prompt + "git status --short\\n\\033[32mM\\033[0m  beds/tomatoes.md\\n \\033[31mM\\033[0m notes.md\\n\\033[31m??\\033[0m seeds/basil.md\\n\\n"
            + prompt + "npm test\\n\\n  \\033[32m✓\\033[0m waters the beds \\033[90m(12 ms)\\033[0m\\n  \\033[32m✓\\033[0m keeps the slugs out \\033[90m(31 ms)\\033[0m\\n  \\033[32m✓\\033[0m picks only the ripe ones \\033[90m(8 ms)\\033[0m\\n\\n  \\033[1;32m3 passing\\033[0m \\033[90m(51 ms)\\033[0m\\n\\n"
            + prompt + "'; sleep 60"])
    }

    static func run(to folder: URL) -> Never {
        prepare(folder)
        let notch = CGSize(width: 184, height: 32)
        func island(_ open: Bool, _ tab: IslandTab = .home, notch has: Bool = true, narrow: Bool = false) -> some View {
            let m = IslandModel()
            m.place = IslandPlace(hasNotch: has, notch: has ? notch : CGSize(width: 0, height: 30))
            m.place.isNarrow = narrow
            m.isOpen = open; m.tab = tab
            // The real notch hides whatever is behind it, so draw it: anything it covers here is covered on the Mac too.
            return IslandView(model: m).overlay(alignment: .top) { if has { NotchShape(flare: 0, radius: 9).fill(Color(white: 0.24)).frame(width: notch.width, height: notch.height) } }
        }
        func dock(_ change: (inout DockPrefs) -> Void = { _ in }) -> some View {
            var p = DockPrefs()
            p.widgets = [.nowPlaying, .timer, .activity, .battery, .ai, .todos, .keepAwake, .downloads]
            p.apps = ["/System/Applications/Mail.app", "/System/Applications/Notes.app", "/System/Applications/Music.app", "/System/Applications/Maps.app", "/System/Applications/Calendar.app"]
            change(&p)
            Prefs.shared.dock = p
            let m = DockModel(); m.refresh(); m.width = 1280; m.badges = ["/System/Applications/Mail.app": "3"]
            return DockView(model: m)
        }
        let clip = ClipPanelModel(); clip.reset(); clip.selected = ClipHistory.shared.items[2].id
        let link = ClipPanelModel(); link.reset(); link.selected = ClipHistory.shared.items[1].id
        let change = ClipPanelModel(); change.reset(); change.changing = true
        let pad = PadModel(); pad.zone = .draw; pad.path = StrokeMatcher.circle.prefix(33).map { CGPoint(x: $0.x * 0.9 + 0.33, y: $0.y * 0.9 + 0.05) }
        let slide = PadModel(); slide.zone = .slider(.right); slide.level = 0.62

        shoot("island-closed", island(false), 460, 60, folder)
        let timers = TimerCenter.shared.timers
        shoot("glass-both", island(false, notch: false), 460, 44, folder)
        Prefs.shared.island.showTimers = false
        shoot("glass-music", island(false, notch: false), 460, 44, folder); shoot("glass-music-light", island(false, notch: false), 460, 44, folder, dark: false)
        Prefs.shared.island.showTimers = true; Prefs.shared.island.showMusic = false
        shoot("glass-timer", island(false, notch: false), 460, 44, folder)
        shoot("glass-narrow-timer", island(false, notch: false, narrow: true), 460, 44, folder)
        Prefs.shared.island.showMusic = true; shoot("glass-narrow-both", island(false, notch: false, narrow: true), 460, 44, folder); Prefs.shared.island.showMusic = false
        Prefs.shared.island.showTimers = false
        shoot("glass-idle", island(false, notch: false), 460, 44, folder); shoot("glass-idle-light", island(false, notch: false), 460, 44, folder, dark: false)
        Signs.shared.post(Sign(symbol: "speaker.wave.2.fill", text: "Volume", level: 0.6), seconds: 60); shoot("glass-volume", island(false, notch: false), 460, 44, folder)
        Signs.shared.post(Sign(symbol: "checkmark.circle.fill", text: "Updated to 1.4"), seconds: 60); shoot("glass-sign", island(false, notch: false), 460, 44, folder)
        Signs.shared.post(Sign(symbol: "circle", text: ""), seconds: 0); RunLoop.main.run(until: Date() + 0.1)
        Prefs.shared.island.showTimers = true; Prefs.shared.island.showMusic = true
        _ = timers
        for t in [IslandTab.home, .timers, .terminal, .ai, .clipboard] { shoot("glass-" + t.rawValue, island(true, t, notch: false), 720, t.height + 130, folder) }
        for t in [IslandTab.home, .ai] { shoot("glass-" + t.rawValue + "-light", island(true, t, notch: false), 720, t.height + 130, folder, dark: false) }
        for laptop in [true, false] { shoot(laptop ? "map-laptop" : "map-desktop", ScreenMap(hover: .constant(nil), isLaptop: laptop) { _ in }.frame(width: 520, height: 330), 580, 380, folder) }
        let next = Release(version: "1.4.0", minimumSystem: "26.0", url: URL(string: "https://example.com")!, size: 1, sha256: "", notes: ["Song lyrics in the island.", "Fixes a timer that rang twice."])
        for (n, s) in [("ready", Updater.State.ready(next)), ("downloading", .downloading(next, 0.4)), ("today", .upToDate), ("failed", .failed(UpdateError.cantMove.localizedDescription))] { Updater.shared.fake(s); shoot("update-" + n, UpdateBox().frame(width: 560), 620, 230, folder) }
        Updater.shared.fake(.idle)
        for t in IslandTab.allCases { shoot("island-" + t.rawValue, island(true, t), 720, t.height + 80, folder) }
        shoot("card-ai", AIUsageView().modifier(CardChrome()), 360, 560, folder)
        shoot("card-ai-light", AIUsageView().modifier(CardChrome()), 360, 560, folder, dark: false)
        AIUsage.shared.fake(limits: [.init(id: "a", name: "5-hour limit", used: 0.18, resets: Date() - 9000), .init(id: "b", name: "Weekly limit", used: 0.94, resets: Date() + 90_000)], asOf: Date() - 16_000)
        shoot("card-ai-stale", AIUsageView().modifier(CardChrome()), 360, 520, folder)
        AIUsage.shared.fake()
        shoot("dock", dock(), 1280, 170, folder)
        shoot("dock-one-light", dock { $0.onePiece = true }, 1280, 170, folder, dark: false)
        shoot("clipboard", ClipPanelView(model: clip), 880, 580, folder)
        shoot("clipboard-link-light", ClipPanelView(model: link), 880, 580, folder, dark: false)
        shoot("clipboard-change", ClipPanelView(model: change), 880, 580, folder)
        let cards: [(String, AnyView)] = [("nowplaying", .init(NowPlayingCard())), ("timer", .init(TimerCard())), ("activity", .init(ActivityCard())), ("processor", .init(ProcessorCard())), ("memory", .init(MemoryCard())), ("network", .init(NetworkCard())), ("disk", .init(DiskCard())), ("battery", .init(BatteryCard())), ("month", .init(MonthCard())),
                                          ("todos", .init(TodoCard())), ("note", .init(NoteCard())), ("git", .init(GitCard())), ("servers", .init(ServersCard())), ("temperature", .init(TemperatureCard()))]
        for (n, c) in cards { shoot("card-" + n, c.modifier(CardChrome()), 340, 610, folder, dark: n != "month") }
        shoot("card-memory-light", MemoryCard().modifier(CardChrome()), 340, 610, folder, dark: false)
        shoot("pad-draw", PadView(model: pad).frame(width: 260, height: 170), 320, 230, folder)
        shoot("pad-slide", PadView(model: slide).frame(width: 260, height: 170), 320, 230, folder)
        shoot("snap", SnapPreview(title: "Left half").frame(width: 380, height: 260), 420, 300, folder)
        shoot("grid", GridView(state: GridState()) { _ in }, 720, 460, folder)
        shoot("settings-home", SettingsView(), 860, 760, folder, plain: true)
        shoot("settings-home-light", SettingsView(), 860, 760, folder, dark: false, plain: true)
        for m in ModuleID.allCases { shoot("settings-" + m.rawValue, SettingsView(page: m), 860, 760, folder, plain: true) }
        ClipHistory.shared.fake(locked: true); shoot("settings-clipboard-locked", SettingsView(page: .clipboard), 860, 760, folder, plain: true); ClipHistory.shared.fake()

        // The menu bar's own drawings, enlarged.
        let faces = MenuBarItem.allCases.map { MenuBarFace($0, style: .both) }
        shoot("menubar", HStack(spacing: 14) { ForEach(Array(faces.enumerated()), id: \.offset) { _, f in HStack(spacing: 3) { if let i = f.image { Image(nsImage: i) }; Text(f.text).font(.system(size: 12, weight: .medium)).monospacedDigit() } } }.padding(8), 1280, 40, folder)
        let small = MenuBarItem.allCases.filter { $0.shortName != nil }.map { MenuBarFace($0, style: .compact) }
        for dark in [true, false] {
            shoot(dark ? "menubar-compact" : "menubar-compact-light", HStack(spacing: 16) { ForEach(Array(small.enumerated()), id: \.offset) { _, f in if let i = f.image { Image(nsImage: i).border(.red.opacity(0.25), width: 0.5) } } }.padding(8), 460, 36, folder, dark: dark)
        }
        try? FileManager.default.removeItem(at: Disk.folder)
        exit(0)
    }

    private static func shoot<V: View>(_ name: String, _ view: V, _ w: CGFloat, _ h: CGFloat, _ folder: URL, dark: Bool = true, plain: Bool = false) {
        let window = NSWindow(contentRect: NSRect(x: 60, y: 60, width: w, height: h), styleMask: plain ? [.titled, .fullSizeContentView] : [.borderless], backing: .buffered, defer: false)
        window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        window.level = NSWindow.Level(Int(CGWindowLevelForKey(.desktopWindow)) - 1)
        window.isReleasedWhenClosed = false
        window.ignoresMouseEvents = true
        let backdrop = LinearGradient(colors: dark ? [Color(red: 0.13, green: 0.17, blue: 0.29), Color(red: 0.42, green: 0.30, blue: 0.40), Color(red: 0.80, green: 0.50, blue: 0.34)]
                                      : [Color(red: 0.74, green: 0.84, blue: 0.93), Color(red: 0.96, green: 0.88, blue: 0.80)], startPoint: .topLeading, endPoint: .bottomTrailing)
        window.contentView = NSHostingView(rootView: ZStack { if !plain { backdrop }; view }.frame(width: w, height: h))
        window.orderFrontRegardless()
        RunLoop.main.run(until: Date().addingTimeInterval(0.35))
        save(window, as: name, in: folder)
        window.orderOut(nil)
    }

    /// A program may always take pictures of its own windows, so this needs no permission.
    /// On a busy Mac macOS sometimes hands back a tiny, faint one, so each is checked and taken again if need be.
    static func save(_ window: NSWindow, as name: String, in folder: URL) {
        typealias Capture = @convention(c) (CGRect, UInt32, UInt32, UInt32) -> Unmanaged<CGImage>?
        guard let f = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGWindowListCreateImage") else { print(name, "failed"); return }
        for _ in 0..<6 {
            let image = unsafeBitCast(f, to: Capture.self)(.null, CGWindowListOption.optionIncludingWindow.rawValue, UInt32(window.windowNumber), CGWindowImageOption.boundsIgnoreFraming.rawValue | CGWindowImageOption.bestResolution.rawValue)?.takeRetainedValue()
            if let image, CGFloat(image.width) >= window.frame.width, let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]) {
                try? png.write(to: folder.appendingPathComponent(name + ".png"))
                print(name, image.width, image.height)
                return
            }
            RunLoop.main.run(until: Date().addingTimeInterval(0.5))
        }
        print(name, "failed")
    }
}
#endif
