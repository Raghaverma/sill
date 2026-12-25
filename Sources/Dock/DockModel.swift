import SwiftUI

enum DockWidget: String, Codable, CaseIterable, Identifiable {
    case nowPlaying, timer, activity, battery, clock, upNext, downloads, shelf, note, todos, keepAwake, ai
    var id: String { rawValue }
    var title: String {
        switch self {
        case .nowPlaying: "Now Playing"
        case .timer: "Timer"
        case .activity: "Activity"
        case .battery: "Battery"
        case .clock: "Clock"
        case .upNext: "Up Next"
        case .downloads: "Downloads"
        case .shelf: "Shelf"
        case .note: "Note"
        case .todos: "To-Dos"
        case .keepAwake: "Keep Awake"
        case .ai: "AI Usage"
        }
    }
    var symbol: String {
        switch self {
        case .nowPlaying: "music.note"
        case .timer: "timer"
        case .activity: "waveform.path.ecg"
        case .battery: "battery.75percent"
        case .clock: "clock"
        case .upNext: "calendar"
        case .downloads: "arrow.down.circle"
        case .shelf: "tray"
        case .note: "note.text"
        case .todos: "checklist"
        case .keepAwake: "cup.and.saucer"
        case .ai: "sparkles"
        }
    }
}

struct DockApp: Identifiable, Equatable {
    var id: String { path }
    var path: String
    var name: String
    var bundleID: String?
    var kept: Bool
    var running: Bool
}

@MainActor @Observable
final class DockModel {
    var apps: [DockApp] = []
    var launching: Set<String> = []
    var badges: [String: String] = [:]
    var hidden = false
    var trashFull = false
    var width: CGFloat = 1440

    /// Settled size and widgets for the screen the Dock is on. The Trash counts as an icon.
    var fitted: (size: CGFloat, widgets: [DockWidget]) { Self.fit(Prefs.shared.dock, icons: apps.count + 1, across: width) }
    /// Where the pointer is, in the window's top-left coordinates. Nil when it's away from the bar.
    var pointer: CGPoint?

    @ObservationIgnored var frames: [String: CGRect] = [:]
    /// Resting positions, so icons that grow don't chase the pointer.
    @ObservationIgnored var resting: [String: CGRect] = [:]
    @ObservationIgnored var bar: CGRect = .zero
    @ObservationIgnored private var icons: [String: NSImage] = [:]

    func icon(_ path: String) -> NSImage {
        if let i = icons[path] { return i }
        let i = NSWorkspace.shared.trueIcon(path)
        icons[path] = i
        return i
    }

    static let finder = "/System/Library/CoreServices/Finder.app"

    func refresh() {
        let running = NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular && $0.bundleURL != nil }
        let open = Set(running.compactMap { $0.bundleURL?.path })
        let kept = (Prefs.shared.dock.apps ?? []).filter { $0 != Self.finder && FileManager.default.fileExists(atPath: $0) }
        func make(_ path: String, kept: Bool) -> DockApp {
            DockApp(path: path, name: FileManager.default.displayName(atPath: path).replacingOccurrences(of: ".app", with: ""),
                    bundleID: Bundle(path: path)?.bundleIdentifier, kept: kept, running: open.contains(path))
        }
        var seen = Set(kept + [Self.finder])
        let others = running.sorted { ($0.launchDate ?? .distantPast) < ($1.launchDate ?? .distantPast) }
            .compactMap { $0.bundleURL?.path }.filter { seen.insert($0).inserted }
        let new = [make(Self.finder, kept: true)] + kept.map { make($0, kept: true) } + others.map { make($0, kept: false) }
        if new != apps { apps = new }
        launching.subtract(open)
    }

    func open(_ app: DockApp) {
        let url = URL(fileURLWithPath: app.path)
        if !app.running {
            launching.insert(app.path)
            DispatchQueue.main.asyncAfter(deadline: .now() + 10) { [weak self] in MainActor.assumeIsolated { _ = self?.launching.remove(app.path) } }
        }
        let config = NSWorkspace.OpenConfiguration()
        config.activates = true
        NSWorkspace.shared.openApplication(at: url, configuration: config)
    }

    func process(_ app: DockApp) -> NSRunningApplication? { NSWorkspace.shared.runningApplications.first { $0.bundleURL?.path == app.path } }

    /// 0 away from the pointer, 1 right under it, easing off over the neighbours.
    func pull(_ id: String, reach: CGFloat) -> CGFloat {
        guard let pointer, let f = resting[id] ?? frames[id] else { return 0 }
        let d = abs(pointer.x - f.midX) / reach
        return d >= 1 ? 0 : (cos(d * .pi) + 1) / 2
    }

    /// The icon size and widgets that fit across a screen: smaller icons first, then fewer widgets.
    static func fit(_ p: DockPrefs, icons n: Int, across width: CGFloat) -> (size: CGFloat, widgets: [DockWidget]) {
        var widgets = p.widgets.filter(ThisMac.offers)
        while true {
            // Every width is a fixed part plus some number of icon widths.
            var fixed = CGFloat(n) * 6 + 40, icons = CGFloat(n)
            for w in widgets {
                fixed += 28
                switch w {
                case .nowPlaying: fixed += 128; icons += 1
                case .activity: fixed += 64
                case .clock: fixed += 88
                case .upNext: fixed += 134
                default: icons += 1
                }
            }
            let size = min(p.iconSize, ((width - 32 - fixed) / icons).rounded(.down))
            if size >= 30 || widgets.isEmpty { return (max(size, 18), widgets) }
            widgets.removeLast()
        }
    }

    func isOver(_ id: String) -> Bool {
        guard let pointer, let f = frames[id] else { return false }
        return pointer.x >= f.minX && pointer.x < f.maxX && pointer.y > bar.minY - 30
    }
}
