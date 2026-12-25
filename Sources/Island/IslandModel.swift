import SwiftUI

enum IslandTab: String, Codable, CaseIterable, Identifiable {
    case home, timers, upNext, shelf, clipboard, notes, terminal, ai, stats
    var id: String { rawValue }
    var title: String {
        switch self {
        case .home: "Now Playing"
        case .timers: "Timers"
        case .upNext: "Up Next"
        case .shelf: "Shelf"
        case .clipboard: "Clipboard"
        case .notes: "Note"
        case .terminal: "Terminal"
        case .ai: "AI Usage"
        case .stats: "Stats"
        }
    }
    var symbol: String {
        switch self {
        case .home: "music.note"
        case .timers: "timer"
        case .upNext: "calendar"
        case .shelf: "tray"
        case .clipboard: "doc.on.clipboard"
        case .notes: "note.text"
        case .terminal: "terminal"
        case .ai: "sparkles"
        case .stats: "gauge.with.dots.needle.50percent"
        }
    }
    /// How far the island comes down for each tab, below the notch.
    var height: CGFloat {
        switch self {
        case .terminal: 322
        case .ai: 218
        default: 190
        }
    }
}

/// A short message beside the notch, such as a new volume.
struct Sign: Equatable {
    var symbol: String
    var text: String
    var level: Double?
    var id = UUID()
}

@MainActor @Observable
final class Signs {
    static let shared = Signs()
    private(set) var current: Sign?
    @ObservationIgnored private var hide: DispatchWorkItem?

    func post(_ sign: Sign, seconds: Double = 1.8) {
        current = sign
        hide?.cancel()
        let work = DispatchWorkItem { MainActor.assumeIsolated { Signs.shared.current = nil } }
        hide = work
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: work)
    }
}

/// Where the island sits on a screen, worked out from the notch or, without one, the menu bar.
/// Without a notch, `notch` is the middle of the menu bar: its height, and no width.
struct IslandPlace: Equatable {
    var hasNotch: Bool
    var notch: CGSize
    /// The menu bar is out of sight until it's needed, so the island had better be too.
    var barHides = false
    /// On a small screen an app's menus can reach the middle, so the capsule leaves out the words to keep clear of them.
    var isNarrow = false
    static let openWidth: CGFloat = 640

    init(hasNotch: Bool, notch: CGSize) { self.hasNotch = hasNotch; self.notch = notch }

    @MainActor init(screen: NSScreen) {
        if ThisMac.hasNotch(screen), let l = screen.auxiliaryTopLeftArea, let r = screen.auxiliaryTopRightArea {
            self.init(hasNotch: true, notch: CGSize(width: screen.frame.width - l.width - r.width, height: screen.safeAreaInsets.top))
        } else {
            // A menu bar that hides itself leaves no trace here.
            let bar = screen.frame.maxY - screen.visibleFrame.maxY
            self.init(hasNotch: false, notch: CGSize(width: 0, height: bar > 20 ? bar : 24))
            barHides = bar <= 20
            isNarrow = screen.frame.width < 1600
        }
    }

    static let tabsHeight: CGFloat = 48
    static let handle = CGSize(width: 56, height: 5)
    private var capsuleHeight: CGFloat { min(notch.height - 4, 28) }

    /// Space above the island. A notch has none. Elsewhere it hangs from the top edge, sits in the menu bar, or opens below it, clear of the menus.
    func top(open: Bool, idle: Bool) -> CGFloat {
        if hasNotch { return 0 }
        return open ? notch.height + 6 : idle ? 2 : ((notch.height - capsuleHeight) / 2).rounded()
    }

    /// How wide each tab's button can be. All of them have to fit left of the notch, because nothing can be seen behind it.
    func tabWidth(_ count: Int) -> CGFloat {
        min(28, ((Self.openWidth - notch.width) / 2 - 14 - 6) / CGFloat(max(count, 1)))
    }

    /// `wing` is the room on each side of a notch, and `capsule` the width of what there is to say without one.
    func size(open: Bool, wing: CGFloat, capsule: CGFloat?, tab: IslandTab = .home) -> CGSize {
        if open { return CGSize(width: Self.openWidth, height: tab.height + (hasNotch ? notch.height : Self.tabsHeight)) }
        if hasNotch { return CGSize(width: notch.width + wing * 2, height: notch.height) }
        return capsule.map { CGSize(width: $0, height: capsuleHeight) } ?? Self.handle
    }
}

@MainActor @Observable
final class IslandModel {
    var isOpen = false
    var tab: IslandTab = .home
    var place = IslandPlace(hasNotch: true, notch: CGSize(width: 180, height: 32))
    var dropping = false
    /// A file is being dragged somewhere on this Mac. A notch is easy to hit with one, a thin handle isn't, so the capsule comes out.
    var awaitsFile = false
    /// Set by the controller, which has to do more than switch for some tabs.
    @ObservationIgnored var onSelect: ((IslandTab) -> Void)?

    enum Live: Equatable { case none, file, sign(Sign), timer, music }

    /// What sits beside the notch while it's closed. A message comes before a timer, and a timer before music.
    var live: Live {
        let p = Prefs.shared.island
        if awaitsFile, !place.hasNotch { return .file }
        if p.showSigns, let s = Signs.shared.current { return .sign(s) }
        if place.barHides { return .none }
        if p.showTimers, TimerCenter.shared.next != nil { return .timer }
        if p.showMusic, NowPlaying.shared.isPlaying { return .music }
        return .none
    }

    var wing: CGFloat {
        switch live {
        case .none, .file: 0
        case .sign(let s): s.level != nil ? 76 : min(max(CGFloat(s.text.count) * 6.6 + 20, 60), 150)
        case .timer: 62
        case .music: 40
        }
    }

    /// What the glass capsule says at the moment.
    var line: CapsuleLine? { place.hasNotch ? nil : CapsuleLine.now(live, narrow: place.isNarrow) }
    var size: CGSize { place.size(open: isOpen, wing: wing, capsule: line?.width, tab: tab) }
    var top: CGFloat { place.top(open: isOpen, idle: live == .none) }
}

/// The notch's outline: square with the screen's edge on top, with small flares, and round below.
struct NotchShape: Shape {
    var flare: CGFloat
    var radius: CGFloat
    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { .init(flare, radius) }
        set { flare = newValue.first; radius = newValue.second }
    }
    func path(in r: CGRect) -> Path {
        var p = Path()
        let rad = min(radius, r.height / 2)
        p.move(to: CGPoint(x: r.minX - flare, y: r.minY))
        p.addQuadCurve(to: CGPoint(x: r.minX, y: r.minY + flare), control: CGPoint(x: r.minX, y: r.minY))
        p.addLine(to: CGPoint(x: r.minX, y: r.maxY - rad))
        p.addArc(tangent1End: CGPoint(x: r.minX, y: r.maxY), tangent2End: CGPoint(x: r.minX + rad, y: r.maxY), radius: rad)
        p.addLine(to: CGPoint(x: r.maxX - rad, y: r.maxY))
        p.addArc(tangent1End: CGPoint(x: r.maxX, y: r.maxY), tangent2End: CGPoint(x: r.maxX, y: r.maxY - rad), radius: rad)
        p.addLine(to: CGPoint(x: r.maxX, y: r.minY + flare))
        p.addQuadCurve(to: CGPoint(x: r.maxX + flare, y: r.minY), control: CGPoint(x: r.maxX, y: r.minY))
        p.closeSubpath()
        return p
    }
}
