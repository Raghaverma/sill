#if DEBUG
import SwiftUI

/// Draws every surface with made-up data and saves pictures of Sill's own windows. They sit behind the desktop, so nothing shows on screen.
@MainActor
enum Snapshots {
    static func run(to folder: URL) -> Never {
        Disk.folder = FileManager.default.temporaryDirectory.appendingPathComponent("sill-snapshots-\(ProcessInfo.processInfo.processIdentifier)")
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        app.finishLaunching()

        SystemMonitor.shared.fake(); NowPlaying.shared.fake(); Agenda.shared.fake(); DevTools.shared.fake(); ClipHistory.shared.fake(); AIUsage.shared.fake(); Temperature.shared.fake()
        Permissions.shared.fake(true)
        SharedStore.shared.note = "Paint for the hall, two litres.\nAsk Anu about Thursday."
        SharedStore.shared.todos = [Todo(text: "Book the hall"), Todo(text: "Send the invitations"), Todo(text: "Order flowers", done: true)]
        TimerCenter.shared.start(minutes: 25, label: "Focus")
        Prefs.shared.enabled = Set(ModuleID.allCases)

        let notch = CGSize(width: 184, height: 32)
        func island(_ open: Bool, _ tab: IslandTab = .home, notch has: Bool = true) -> some View {
            let m = IslandModel()
            m.place = IslandPlace(hasNotch: has, notch: has ? notch : CGSize(width: 72, height: 24))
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
        shoot("island-pill", island(false, notch: false), 460, 60, folder)
        IslandTerminal.shared.start(["/bin/sh", "-c", "printf '\\033[1;36m~/Desktop/garden\\033[0m on \\033[1;35m\u{e0a0} main\\033[0m\\n\\033[1;32m➜\\033[0m ls -l\\n'; ls -lG /System/Applications | head -12; printf '\\033[31mred \\033[32mgreen \\033[33myellow \\033[34mblue \\033[35mmagenta \\033[36mcyan \\033[90mgrey\\033[0m\\n\\033[1;32m➜\\033[0m '; sleep 40"])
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
        let cards: [(String, AnyView)] = [("nowplaying", .init(NowPlayingCard())), ("timer", .init(TimerCard())), ("activity", .init(ActivityCard())), ("battery", .init(BatteryCard())), ("month", .init(MonthCard())),
                                          ("todos", .init(TodoCard())), ("note", .init(NoteCard())), ("git", .init(GitCard())), ("servers", .init(ServersCard())), ("temperature", .init(TemperatureCard()))]
        for (n, c) in cards { shoot("card-" + n, c.modifier(CardChrome()), 360, 380, folder, dark: n != "month") }
        shoot("pad-draw", PadView(model: pad).frame(width: 260, height: 170), 320, 230, folder)
        shoot("pad-slide", PadView(model: slide).frame(width: 260, height: 170), 320, 230, folder)
        shoot("snap", SnapPreview(title: "Left half").frame(width: 380, height: 260), 420, 300, folder)
        shoot("grid", GridView(state: GridState()) { _ in }, 720, 460, folder)
        shoot("settings-home", SettingsView(), 860, 760, folder, plain: true)
        shoot("settings-home-light", SettingsView(), 860, 760, folder, dark: false, plain: true)
        for m in ModuleID.allCases { shoot("settings-" + m.rawValue, SettingsView(page: m), 860, 760, folder, plain: true) }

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
        let backdrop = LinearGradient(colors: dark ? [Color(red: 0.13, green: 0.17, blue: 0.29), Color(red: 0.42, green: 0.30, blue: 0.40), Color(red: 0.80, green: 0.50, blue: 0.34)]
                                      : [Color(red: 0.74, green: 0.84, blue: 0.93), Color(red: 0.96, green: 0.88, blue: 0.80)], startPoint: .topLeading, endPoint: .bottomTrailing)
        window.contentView = NSHostingView(rootView: ZStack { if !plain { backdrop }; view }.frame(width: w, height: h))
        window.orderFrontRegardless()
        RunLoop.main.run(until: Date().addingTimeInterval(0.35))
        typealias Capture = @convention(c) (CGRect, UInt32, UInt32, UInt32) -> Unmanaged<CGImage>?
        if let f = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGWindowListCreateImage"),
           let image = unsafeBitCast(f, to: Capture.self)(.null, CGWindowListOption.optionIncludingWindow.rawValue, UInt32(window.windowNumber), CGWindowImageOption.boundsIgnoreFraming.rawValue | CGWindowImageOption.bestResolution.rawValue)?.takeRetainedValue() {
            try? NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])?.write(to: folder.appendingPathComponent(name + ".png"))
            print(name, image.width, image.height)
        } else { print(name, "failed") }
        window.orderOut(nil)
    }
}
#endif
