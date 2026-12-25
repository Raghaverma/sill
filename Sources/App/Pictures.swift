#if DEBUG
import SwiftUI

/// Draws the README's pictures: Sill's real views with made-up data, over a wallpaper of its own.
/// Run the debug build with --pictures <folder>. Nothing shows on screen, because the windows sit behind the desktop.
/// The clock in them is the real one, so set TZ to somewhere the sun is going down, such as Etc/GMT+3.
@MainActor
enum Pictures {
    static func run(to folder: URL) -> Never {
        Snapshots.prepare(folder)
        let notch = CGSize(width: 184, height: 32)
        func island(_ tab: IslandTab) -> some View {
            let m = IslandModel()
            m.place = IslandPlace(hasNotch: true, notch: notch)
            m.isOpen = true; m.tab = tab
            return IslandView(model: m)
        }
        var look = DockPrefs()
        look.iconSize = 54
        look.widgets = [.nowPlaying, .timer, .activity, .battery, .ai, .todos, .downloads]
        Prefs.shared.dock = look
        /// Only apps every Mac has, so nobody's own Dock ends up in a picture.
        func dock(_ width: CGFloat) -> DockModel {
            let m = DockModel()
            let names = ["/System/Library/CoreServices/Finder", "/System/Applications/Mail", "/System/Applications/Calendar", "/System/Applications/Notes", "/System/Applications/Music", "/System/Applications/Photos", "/System/Applications/Maps"]
            m.apps = names.enumerated().map { i, p in DockApp(path: p + ".app", name: (p as NSString).lastPathComponent, bundleID: nil, kept: true, running: [0, 1, 3, 4].contains(i)) }
            m.badges = ["/System/Applications/Mail.app": "3"]
            m.width = width
            return m
        }

        let clips = ClipPanelModel()
        clips.reset(); clips.selected = ClipHistory.shared.items[2].id

        take("hero", 1440, 850, folder) {
            ZStack {
                // The sun sits in the gap, because glass turns it muddy.
                Dusk(sun: 0.586)
                ClipPanelView(model: clips).frame(width: 860, height: 560).scaleEffect(0.76).position(x: 366, y: 510)
                AIUsageView().modifier(CardChrome()).scaleEffect(0.92).position(x: 1166, y: 500)
                DockView(model: dock(1440))
                VStack(spacing: 0) { MenuStrip(); Spacer() }
                island(.home)
            }
        }
        for (name, tab, height) in [("island-music", .home, 300), ("island-terminal", .terminal, 410), ("island-ai", .ai, 410)] as [(String, IslandTab, CGFloat)] {
            take(name, 760, height, folder) { ZStack { Dusk(); island(tab) } }
        }

        // The same evening on a Mac mini: nothing to hide, so the island is glass. Closed above, open below.
        ThisMac.actsAsDesktop = true
        take("desktop", 1240, 408, folder) {
            let shut = IslandModel(), open = IslandModel()
            let _ = [shut, open].forEach { $0.place = IslandPlace(hasNotch: false, notch: CGSize(width: 0, height: 32)) }
            let _ = (open.isOpen = true, open.tab = .home)
            VStack(spacing: 18) {
                ForEach([shut, open], id: \.isOpen) { m in
                    ZStack(alignment: .top) { Dusk(sun: nil).frame(height: 700).frame(height: m.isOpen ? 326 : 64, alignment: .top); MenuStrip(battery: false); IslandView(model: m) }
                        .frame(height: m.isOpen ? 326 : 64).clipShape(.rect(cornerRadius: 22))
                }
            }
        }
        ThisMac.actsAsDesktop = false

        let hovered = dock(1240)
        take("dock", 1240, 400, folder, then: {
            // As if the pointer were on Notes.
            if let f = hovered.frames["/System/Applications/Notes.app"] { hovered.pointer = CGPoint(x: f.midX, y: f.midY) }
        }) {
            ZStack {
                Dusk()
                NowPlayingCard().modifier(CardChrome()).position(x: 722, y: 172)
                DockView(model: hovered)
            }
        }
        take("clipboard", 900, 580, folder) { ZStack { Dusk(sun: nil); ClipPanelView(model: clips) } }

        take("tiles", 1000, 560, folder) {
            ZStack(alignment: .topLeading) {
                Dusk(sun: nil)
                Page(tint: Color(white: 0.97), lines: [0.9, 0.7, 0.84, 0.5, 0.92, 0.76, 0.6, 0.88, 0.4]).frame(width: 488, height: 536).offset(x: 500, y: 12)
                SnapPreview(title: "Left half").frame(width: 488, height: 536).offset(x: 6, y: 12)
                Page(tint: Color(white: 0.14), lines: [0.5, 0.8, 0.66, 0.74, 0.55], isDark: true).frame(width: 340, height: 214).shadow(color: .black.opacity(0.45), radius: 26, y: 14).offset(x: -120, y: 326)
                Image(systemName: "cursorarrow").font(.system(size: 24)).foregroundStyle(.black).shadow(color: .white, radius: 1).offset(x: 6, y: 340)
            }
        }

        let items: [(MenuBarItem, MenuBarStyle)] = [(.cpu, .compact), (.memory, .compact), (.temperature, .compact), (.network, .compact), (.battery, .compact), (.ai, .compact), (.network, .graph), (.git, .figure), (.servers, .figure), (.timers, .figure), (.todos, .figure), (.keepAwake, .figure)]
        take("menubar", 1000, 92, folder, radius: 16) {
            ZStack {
                Dusk(sun: nil)
                Rectangle().fill(.black.opacity(0.28))
                HStack(spacing: 24) { ForEach(Array(items.enumerated()), id: \.offset) { _, i in Reading(face: MenuBarFace(i.0, style: i.1), scale: 1.7) } }
            }
        }

        take("cards", 1000, 560, folder) {
            ZStack {
                Dusk(sun: nil)
                HStack(alignment: .top, spacing: 20) { ProcessorCard().modifier(CardChrome()); MemoryCard().modifier(CardChrome()); NetworkCard().modifier(CardChrome()) }
            }
        }

        let draw = PadModel(), slide = PadModel(), press = PadModel()
        draw.zone = .draw; draw.path = StrokeMatcher.circle.prefix(35).map { CGPoint(x: $0.x * 0.9 + 0.33, y: $0.y * 0.9 + 0.05) }
        slide.zone = .slider(.right); slide.level = 0.62
        press.zone = .button(1)
        take("trackpad", 1000, 270, folder) {
            ZStack {
                Dusk(sun: nil)
                HStack(spacing: 28) {
                    ForEach(Array(zip([slide, press, draw], ["Slide an edge", "Tap along the top", "Draw in the middle"]).enumerated()), id: \.offset) { _, p in
                        VStack(spacing: 12) { PadView(model: p.0).frame(width: 282, height: 186); Text(p.1).font(.system(size: 14, weight: .semibold)).foregroundStyle(.white) }
                    }
                }
            }
        }
        take("map", 760, 470, folder) {
            ZStack { Color(red: 0.10, green: 0.10, blue: 0.13); ScreenMap(hover: .constant(nil)) { _ in }.frame(width: 640, height: 400) }
        }
        try? FileManager.default.removeItem(at: Disk.folder)
        exit(0)
    }

    private static func take<V: View>(_ name: String, _ w: CGFloat, _ h: CGFloat, _ folder: URL, radius: CGFloat = 22, then: (() -> Void)? = nil, @ViewBuilder _ view: () -> V) {
        // Whichever screen is sharpest, for pictures at twice the size.
        let origin = NSScreen.screens.max { $0.backingScaleFactor < $1.backingScaleFactor }?.frame.origin ?? .zero
        let window = NSWindow(contentRect: NSRect(x: origin.x + 10, y: origin.y + 10, width: w, height: h), styleMask: .borderless, backing: .buffered, defer: false)
        window.appearance = NSAppearance(named: .darkAqua)
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = false
        // The real pointer passes over these too.
        window.ignoresMouseEvents = true
        window.level = NSWindow.Level(Int(CGWindowLevelForKey(.desktopWindow)) - 1)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: view().frame(width: w, height: h).clipShape(.rect(cornerRadius: radius)))
        window.orderFrontRegardless()
        RunLoop.main.run(until: Date().addingTimeInterval(0.7))
        if let then { then(); RunLoop.main.run(until: Date().addingTimeInterval(0.7)) }
        Snapshots.save(window, as: name, in: folder)
        window.orderOut(nil)
    }
}

/// Sill's name in a picture: the sun going down behind some hills.
private struct Dusk: View {
    /// How far across the sun is. Nil when it has already set.
    var sun: CGFloat? = 0.5
    var body: some View {
        let across = sun
        Canvas { ctx, size in
            func c(_ r: Double, _ g: Double, _ b: Double, _ a: Double = 1) -> Color { Color(.sRGB, red: r, green: g, blue: b, opacity: a) }
            let w = size.width, h = size.height, all = Path(CGRect(origin: .zero, size: size))
            ctx.fill(all, with: .linearGradient(Gradient(stops: [.init(color: c(0.07, 0.10, 0.22), location: 0), .init(color: c(0.23, 0.19, 0.37), location: 0.4), .init(color: c(0.66, 0.36, 0.37), location: 0.72), .init(color: c(0.98, 0.68, 0.40), location: 1)]),
                                                  startPoint: .zero, endPoint: CGPoint(x: 0, y: h)))
            let sun = CGPoint(x: w * (across ?? 0.5), y: h * 0.80), r = min(h * 0.17, w * 0.1)
            ctx.fill(all, with: .radialGradient(Gradient(colors: [c(1, 0.80, 0.50, 0.75), c(1, 0.66, 0.40, 0)]), center: sun, startRadius: 0, endRadius: max(w * 0.34, h * 0.5)))
            if across != nil { ctx.fill(Path(ellipseIn: CGRect(x: sun.x - r, y: sun.y - r, width: r * 2, height: r * 2)), with: .color(c(1, 0.93, 0.76))) }
            for (level, wave, shade) in [(0.80, 0.035, c(0.45, 0.24, 0.36)), (0.87, 0.045, c(0.28, 0.16, 0.30)), (0.94, 0.03, c(0.15, 0.10, 0.22))] {
                var hill = Path()
                hill.move(to: CGPoint(x: 0, y: h))
                for x in stride(from: 0, through: w + 6, by: 6) {
                    let t = Double(x / w)
                    let swell: Double = sin(t * 5.2 + level * 21) + 0.45 * sin(t * 11.4 + level * 37)
                    hill.addLine(to: CGPoint(x: x, y: h * (level + wave * swell)))
                }
                hill.addLine(to: CGPoint(x: w + 6, y: h))
                ctx.fill(hill, with: .color(shade))
            }
        }
    }
}

/// A menu bar with Sill's readings on the right.
private struct MenuStrip: View {
    var battery = true
    var body: some View {
        HStack(spacing: 18) {
            Image(nsImage: SillMark.menuBar)
            ForEach(["Notes", "File", "Edit", "View"], id: \.self) { Text($0).font(.system(size: 13, weight: $0 == "Notes" ? .bold : .medium)) }
            Spacer()
            ForEach([MenuBarItem.cpu, .memory, .temperature, .network, .battery].filter { battery || $0 != .battery }) { Reading(face: MenuBarFace($0, style: .compact), scale: 1) }
            Text(Date(), format: .dateTime.hour().minute()).font(.system(size: 13, weight: .medium)).monospacedDigit()
        }
        .foregroundStyle(.white).padding(.horizontal, 18).frame(height: 32).background(.black.opacity(0.18))
    }
}

private struct Reading: View {
    var face: MenuBarFace
    var scale: CGFloat
    var body: some View {
        HStack(spacing: 4 * scale) {
            if let i = face.image { Image(nsImage: i).resizable().frame(width: i.size.width * scale, height: i.size.height * scale) }
            if !face.text.isEmpty { Text(face.text.trimmingCharacters(in: ["\u{2007}"])).font(.system(size: 12 * scale, weight: .medium)).monospacedDigit() }
        }
        .foregroundStyle(.white).fixedSize()
    }
}

/// Some app's window, with nothing in it to read.
private struct Page: View {
    var tint: Color
    var lines: [Double]
    var isDark = false
    var body: some View {
        GeometryReader { g in
            VStack(alignment: .leading, spacing: 16) {
                HStack(spacing: 7) { ForEach(0..<3, id: \.self) { _ in Circle().fill(.gray.opacity(0.45)).frame(width: 11) } }
                ForEach(Array(lines.enumerated()), id: \.offset) { i, l in
                    Capsule().fill(i == 0 && !isDark ? AnyShapeStyle(Color.sill.opacity(0.8)) : AnyShapeStyle((isDark ? Color.white : .black).opacity(isDark ? 0.22 : 0.13))).frame(width: (g.size.width - 48) * l, height: i == 0 ? 16 : 10)
                }
                Spacer()
            }
            .padding(24).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).background(tint, in: .rect(cornerRadius: 16))
        }
    }
}
#endif
