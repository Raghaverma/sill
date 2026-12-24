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
struct IslandPlace: Equatable {
    var hasNotch: Bool
    var notch: CGSize
    static let openWidth: CGFloat = 640

    init(hasNotch: Bool, notch: CGSize) { self.hasNotch = hasNotch; self.notch = notch }

    @MainActor init(screen: NSScreen) {
        if screen.safeAreaInsets.top > 0, let l = screen.auxiliaryTopLeftArea, let r = screen.auxiliaryTopRightArea {
            self.init(hasNotch: true, notch: CGSize(width: screen.frame.width - l.width - r.width, height: screen.safeAreaInsets.top))
        } else {
            let bar = max(screen.frame.maxY - screen.visibleFrame.maxY, 24)
            self.init(hasNotch: false, notch: CGSize(width: 72, height: min(bar, 32) - 6))
        }
    }

    /// Space above the island: none under a notch, a sliver on other screens.
    var top: CGFloat { hasNotch ? 0 : 3 }

    /// How wide each tab's button can be. All of them have to fit left of the notch, because nothing can be seen behind it.
    func tabWidth(_ count: Int) -> CGFloat {
        let room = hasNotch ? (Self.openWidth - notch.width) / 2 - 14 - 6 : Self.openWidth * 0.6
        return min(28, room / CGFloat(max(count, 1)))
    }

    func size(open: Bool, wing: CGFloat, tab: IslandTab = .home) -> CGSize {
        if open { return CGSize(width: Self.openWidth, height: tab.height + (hasNotch ? notch.height : 32)) }
        return CGSize(width: notch.width + wing * 2, height: notch.height)
    }
}

@MainActor @Observable
final class IslandModel {
    var isOpen = false
    var tab: IslandTab = .home
    var place = IslandPlace(hasNotch: true, notch: CGSize(width: 180, height: 32))
    var dropping = false
    /// Set by the controller, which has to do more than switch for some tabs.
    @ObservationIgnored var onSelect: ((IslandTab) -> Void)?

    enum Live: Equatable { case none, sign(Sign), timer, music }

    /// What sits beside the notch while it's closed. A message comes before a timer, and a timer before music.
    var live: Live {
        let p = Prefs.shared.island
        if p.showSigns, let s = Signs.shared.current { return .sign(s) }
        if p.showTimers, TimerCenter.shared.next != nil { return .timer }
        if p.showMusic, NowPlaying.shared.isPlaying { return .music }
        return .none
    }

    var wing: CGFloat {
        switch live {
        case .none: 0
        case .sign(let s): s.level != nil ? 76 : min(max(CGFloat(s.text.count) * 6.6 + 20, 60), 150)
        case .timer: 62
        case .music: 40
        }
    }

    var size: CGSize { place.size(open: isOpen, wing: wing, tab: tab) }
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
