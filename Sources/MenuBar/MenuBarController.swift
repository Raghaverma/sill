import SwiftUI

@MainActor
final class MenuBarController: NSObject, SillModule {
    private var items: [MenuBarItem: NSStatusItem] = [:]
    private var shown: [MenuBarItem: MenuBarFace] = [:]
    private var timer: Timer?
    private var ticks = 0
    private var running = false

    func start() {
        guard !running else { return }
        running = true
        prefsChanged()
        let t = Timer(timeInterval: 1, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.tick() } }
        t.tolerance = 0.2
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    func stop() {
        guard running else { return }
        running = false
        timer?.invalidate()
        timer = nil
        items.values.forEach(NSStatusBar.system.removeStatusItem)
        items = [:]
        shown = [:]
        SystemMonitor.shared.drop("menubar")
        NowPlaying.shared.drop("menubar")
        Temperature.shared.drop("menubar")
        AIUsage.shared.drop("menubar")
    }

    func prefsChanged() {
        guard running else { return }
        let want = Prefs.shared.menubar.items.filter(ThisMac.offers)
        for (k, v) in items where !want.contains(k) { NSStatusBar.system.removeStatusItem(v); items[k] = nil; shown[k] = nil }
        // Each new item goes to the left of the last, so add them back to front.
        for k in want.reversed() where items[k] == nil {
            let s = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
            s.autosaveName = "sill-" + k.rawValue
            s.button?.target = self
            s.button?.action = #selector(clicked(_:))
            s.button?.identifier = .init(k.rawValue)
            s.button?.toolTip = k.title
            s.button?.setAccessibilityLabel(k.title)
            items[k] = s
        }
        want.contains(where: \.needsMonitor) ? SystemMonitor.shared.want("menubar") : SystemMonitor.shared.drop("menubar")
        want.contains(.nowPlaying) ? NowPlaying.shared.want("menubar") : NowPlaying.shared.drop("menubar")
        want.contains(.temperature) ? Temperature.shared.want("menubar") : Temperature.shared.drop("menubar")
        want.contains(.ai) ? AIUsage.shared.want("menubar") : AIUsage.shared.drop("menubar")
        shown = [:]
        ticks = 0
        tick()
    }

    private func tick() {
        if ticks % 20 == 0, items[.git] != nil { DevTools.shared.readGit() }
        if ticks % 10 == 0, items[.servers] != nil { DevTools.shared.readServers() }
        ticks += 1
        for (k, s) in items {
            let face = MenuBarFace(k, style: Prefs.shared.menubar.styles[k] ?? k.defaultStyle)
            guard shown[k] != face, let b = s.button else { continue }
            shown[k] = face
            b.image = face.image
            b.imagePosition = face.text.isEmpty ? .imageOnly : .imageLeading
            b.attributedTitle = NSAttributedString(string: face.text.isEmpty ? "" : " " + face.text, attributes: [.font: NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .medium), .baselineOffset: 0.5])
            b.setAccessibilityValue(face.spoken)
        }
    }

    #if DEBUG
    /// Where each item sits on screen, for the self-test.
    var places: [MenuBarItem: NSRect] { items.compactMapValues { $0.button?.window?.frame } }
    #endif

    @objc private func clicked(_ sender: NSStatusBarButton) {
        guard let raw = sender.identifier?.rawValue, let k = MenuBarItem(rawValue: raw), let window = sender.window else { return }
        switch k {
        case .keepAwake: KeepAwake.shared.toggle(); tick(); return
        case .appearance: Appearance.toggle(); return
        case .colors: ColorPicker.pick(); return
        default: break
        }
        guard let card = k.card else { return }
        CardPanel.shared.toggle("menu-" + raw, anchor: window.convertToScreen(sender.convert(sender.bounds, to: nil)), below: true) { MenuBarCard(card: card) }
    }
}

@MainActor
enum ColorPicker {
    static func pick() {
        NSColorSampler().show { c in
            MainActor.assumeIsolated {
                guard let hex = c?.hex else { return }
                SharedStore.shared.addColor(hex)
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(hex, forType: .string)
                Signs.shared.post(Sign(symbol: "eyedropper", text: hex + " copied"))
            }
        }
    }
}

/// What one item shows right now. Comparing these keeps the menu bar still when nothing changed.
struct MenuBarFace: Equatable {
    enum Art: Equatable {
        case symbol(String), bars([Int]), graph([Int])
        /// A name above a figure, always as wide as the widest figure it can show.
        case named(String, String, widest: String)
        case lines(String, String, widest: String)
    }
    var art: Art
    var text = ""
    /// For VoiceOver, because a drawn figure can't be read.
    var spoken = ""

    @MainActor init(_ k: MenuBarItem, style: MenuBarStyle) {
        let mac = SystemMonitor.shared, store = SharedStore.shared
        // Padding with figure spaces keeps each item one width, so the menu bar never shuffles.
        func pad(_ s: String, _ n: Int) -> String { String(repeating: "\u{2007}", count: max(0, n - s.count)) + s }
        func graph(_ v: [Double], _ top: Double) -> Art { .graph(v.suffix(24).map { Int((min($0 / max(top, 0.0001), 1) * 12).rounded()) }) }
        art = .symbol(k.symbol)
        switch k {
        case .overview: art = .bars([mac.cpu, mac.memory, mac.diskUsed].map { Int((min(max($0, 0), 1) * 12).rounded()) })
        case .cpu: text = pad(Figure.percent(mac.cpu), 3); if style != .figure { art = graph(mac.cpuHistory, 1) }
        case .memory: text = pad(Figure.percent(mac.memory), 3); if style != .figure { art = graph(mac.memoryHistory, 1) }
        case .network: text = pad(Figure.speed(max(mac.down, mac.up)), 9); if style != .figure { art = graph(mac.downHistory, max(mac.downHistory.max() ?? 1, 100_000)) }
        case .temperature: text = pad(Temperature.text(Temperature.shared.processor), 3)
        case .disk: text = Figure.bytes(mac.diskFree)
        case .battery:
            if let b = mac.battery { text = "\(b.level)%"; art = .symbol(b.pluggedIn ? "battery.100percent.bolt" : b.level > 87 ? "battery.100percent" : b.level > 62 ? "battery.75percent" : b.level > 37 ? "battery.50percent" : b.level > 12 ? "battery.25percent" : "battery.0percent") }
        case .uptime: let h = Int(ProcessInfo.processInfo.systemUptime / 3600); text = h >= 24 ? "\(h / 24)d \(h % 24)h" : "\(h)h"
        case .git: if let g = DevTools.shared.repos.first { text = g.failed ? "?" : g.branch + (g.changes > 0 ? " \(g.changes)" : "") + (g.ahead > 0 ? " ↑\(g.ahead)" : "") + (g.behind > 0 ? " ↓\(g.behind)" : "") }
        case .servers: text = "\(DevTools.shared.servers.count)"
        case .ai: text = pad(AIUsage.shared.tightest.map { Figure.percent($0.used) } ?? "–", 3)
        case .nowPlaying: if let t = NowPlaying.shared.track { text = t.title.count > 22 ? t.title.prefix(21) + "…" : t.title; art = .symbol(t.playing ? "play.fill" : "pause.fill") }
        case .timers: if let t = TimerCenter.shared.next { text = t.remaining(at: Date()).clock }
        case .date: text = Date().formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated))
        case .keepAwake: art = .symbol(KeepAwake.shared.isOn ? "cup.and.saucer.fill" : "cup.and.saucer")
        case .todos: text = store.openTodos > 0 ? "\(store.openTodos)" : ""
        case .note, .colors: break
        case .appearance: art = .symbol(Appearance.isDark ? "moon.fill" : "sun.max.fill")
        }
        spoken = text.replacingOccurrences(of: "\u{2007}", with: "")
        if k.hasGraph, style == .graph { text = "" }
        if style == .compact, let name = k.shortName {
            switch k {
            case .network: art = .lines("↓" + Figure.shortSpeed(mac.down), "↑" + Figure.shortSpeed(mac.up), widest: "↓9.9M")
            case .disk: art = .named(name, Figure.shortSize(mac.diskFree), widest: "999 GB")
            // At a hundred the sign goes, so the item never needs room for a fourth character.
            case .battery: art = .named(mac.battery?.pluggedIn == true ? "⚡\u{FE0E}" + name : name, spoken == "100%" ? "100" : spoken, widest: "99%")
            default: art = .named(name, spoken == "100%" ? "100" : spoken, widest: "99%")
            }
            text = ""
        }
    }

    var image: NSImage? {
        switch art {
        case .symbol(let name): return NSImage(systemSymbolName: name, accessibilityDescription: nil)?.withSymbolConfiguration(.init(pointSize: 12.5, weight: .medium))
        case .bars(let v):
            let i = NSImage(size: NSSize(width: 19, height: 14), flipped: false) { _ in
                for (n, h) in v.enumerated() {
                    let x = CGFloat(n) * 7
                    NSColor.black.withAlphaComponent(0.28).setFill()
                    NSBezierPath(roundedRect: NSRect(x: x, y: 1, width: 5, height: 12), xRadius: 1.8, yRadius: 1.8).fill()
                    NSColor.black.setFill()
                    NSBezierPath(roundedRect: NSRect(x: x, y: 1, width: 5, height: max(2, CGFloat(h))), xRadius: 1.8, yRadius: 1.8).fill()
                }
                return true
            }
            i.isTemplate = true
            return i
        case .named(let name, let value, let widest): return Self.stack(name, .systemFont(ofSize: 7.5, weight: .bold), at: 11, value, .monospacedDigitSystemFont(ofSize: 11.5, weight: .medium), at: -1.5, widest: widest)
        case .lines(let a, let b, let widest):
            let font = NSFont.monospacedDigitSystemFont(ofSize: 9, weight: .semibold)
            return Self.stack(a, font, at: 9, b, font, at: -0.5, widest: widest)
        case .graph(let v):
            let i = NSImage(size: NSSize(width: 36, height: 14), flipped: false) { _ in
                NSColor.black.setFill()
                for (n, h) in v.enumerated() { NSRect(x: CGFloat(n) * 1.5, y: 1, width: 1, height: max(1, CGFloat(h))).fill() }
                return true
            }
            i.isTemplate = true
            return i
        }
    }
}

extension MenuBarFace {
    /// One picture of a fixed size. A picture and a text side by side would make macOS lay out the whole item at every change.
    fileprivate static func stack(_ top: String, _ topFont: NSFont, at topY: CGFloat, _ bottom: String, _ bottomFont: NSFont, at bottomY: CGFloat, widest: String) -> NSImage {
        let a = NSAttributedString(string: top, attributes: [.font: topFont]), b = NSAttributedString(string: bottom, attributes: [.font: bottomFont])
        let most = NSAttributedString(string: widest, attributes: [.font: bottomFont]).size().width
        let width = ceil(max(a.size().width, most))
        let i = NSImage(size: NSSize(width: width, height: 20), flipped: false) { _ in
            a.draw(at: NSPoint(x: (width - a.size().width) / 2, y: topY))
            b.draw(at: NSPoint(x: (width - b.size().width) / 2, y: bottomY))
            return true
        }
        i.isTemplate = true
        return i
    }
}

struct MenuBarCard: View {
    var card: MenuBarItem.Card
    var body: some View {
        switch card {
        case .activity: ActivityCard()
        case .processor: ProcessorCard()
        case .memory: MemoryCard()
        case .temperature: TemperatureCard()
        case .disk: DiskCard()
        case .network: NetworkCard()
        case .battery: BatteryCard()
        case .ai: AIUsageView()
        case .nowPlaying: NowPlayingCard()
        case .timers: TimerCard()
        case .month: MonthCard()
        case .todos: TodoCard()
        case .note: NoteCard()
        case .git: GitCard()
        case .servers: ServersCard()
        case .uptime:
            let up = Int(ProcessInfo.processInfo.systemUptime)
            VStack(alignment: .leading, spacing: 3) {
                Text("\(up / 86400) days, \(up / 3600 % 24) hours").font(.system(size: 17, weight: .semibold))
                Text("Awake time since your Mac last started").font(.system(size: 12)).foregroundStyle(.secondary)
            }
        }
    }
}

struct GitCard: View {
    private var dev: DevTools { .shared }
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if dev.repos.isEmpty { Text("No repositories yet").font(.system(size: 14, weight: .semibold)); Text("Add one and its branch and changes show here. Sill only reads: it never fetches, commits or pushes.").font(.system(size: 12)).foregroundStyle(.secondary) }
            ForEach(dev.repos) { g in
                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(g.name).font(.system(size: 13, weight: .semibold))
                        Text(g.failed ? "Can’t read this folder" : g.branch).font(.system(size: 11)).foregroundStyle(.secondary)
                    }
                    Spacer()
                    if !g.failed { Text(line(g)).font(.system(size: 12)).monospacedDigit().foregroundStyle(g.changes > 0 ? Color.sill : .secondary) }
                }
                .contentShape(.rect).onTapGesture { NSWorkspace.shared.open(URL(fileURLWithPath: g.path)) }
                .contextMenu { Button("Remove") { Prefs.shared.menubar.repos.removeAll { $0 == g.path } } }
            }
            Button("Add Repository…") { RepoPicker.add() }.controlSize(.small)
        }
        .frame(width: 270, alignment: .leading)
    }
    private func line(_ g: GitState) -> String {
        let parts = [g.changes > 0 ? "\(g.changes) changed" : nil, g.ahead > 0 ? "\(g.ahead) to push" : nil, g.behind > 0 ? "\(g.behind) to pull" : nil].compactMap { $0 }
        return parts.isEmpty ? "Clean" : parts.joined(separator: ", ")
    }
}

@MainActor
enum RepoPicker {
    static func add() {
        CardPanel.shared.close()
        let p = NSOpenPanel()
        p.canChooseDirectories = true
        p.canChooseFiles = false
        p.allowsMultipleSelection = true
        p.message = "Choose folders that are Git repositories."
        NSApp.activate()
        guard p.runModal() == .OK else { return }
        for u in p.urls where !Prefs.shared.menubar.repos.contains(u.path) { Prefs.shared.menubar.repos.append(u.path) }
        DevTools.shared.readGit()
    }
}

struct ServersCard: View {
    private var dev: DevTools { .shared }
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if dev.servers.isEmpty { Text("No servers running").font(.system(size: 14, weight: .semibold)); Text("Start one, such as with npm run dev, and it shows here.").font(.system(size: 12)).foregroundStyle(.secondary) }
            ForEach(dev.servers) { s in
                HStack {
                    Text(String(s.port)).font(.system(size: 14, weight: .semibold)).monospacedDigit()
                    Text(s.name).font(.system(size: 12)).foregroundStyle(.secondary)
                    Spacer()
                    IconButton(title: "Open in browser", symbol: "safari") { NSWorkspace.shared.open(URL(string: "http://localhost:\(s.port)")!) }
                }
            }
        }
        .frame(width: 230, alignment: .leading)
    }
}
