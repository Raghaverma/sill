import AppKit

enum HoldKey: String, Codable, CaseIterable, Identifiable {
    case rightCommand, rightOption, rightControl, rightShift, leftControl, leftOption, fn
    var id: String { rawValue }
    var title: String {
        switch self {
        case .rightCommand: "Right ⌘"; case .rightOption: "Right ⌥"; case .rightControl: "Right ⌃"; case .rightShift: "Right ⇧"
        case .leftControl: "Left ⌃"; case .leftOption: "Left ⌥"; case .fn: "fn"
        }
    }
    /// The bit macOS sets for this exact key, left and right apart.
    var mask: UInt64 {
        switch self {
        case .rightCommand: 0x10; case .rightOption: 0x40; case .rightControl: 0x2000; case .rightShift: 0x04
        case .leftControl: 0x01; case .leftOption: 0x20; case .fn: CGEventFlags.maskSecondaryFn.rawValue
        }
    }
    private static let every: UInt64 = 0x01 | 0x02 | 0x04 | 0x08 | 0x10 | 0x20 | 0x40 | 0x2000
    func isHeldAlone(_ flags: CGEventFlags) -> Bool {
        flags.rawValue & mask != 0 && flags.rawValue & Self.every & ~mask == 0
    }
}

enum SliderKind: String, Codable, CaseIterable, Identifiable {
    case off, volume, brightness, scroll, zoom, tabs, undo, arrows
    var id: String { rawValue }
    var title: String {
        switch self {
        case .off: "Off"; case .volume: "Volume"; case .brightness: "Brightness"; case .scroll: "Scroll"; case .zoom: "Zoom"
        case .tabs: "Switch tabs"; case .undo: "Undo and redo"; case .arrows: "Arrow keys"
        }
    }
    var symbol: String {
        switch self {
        case .off: "nosign"; case .volume: "speaker.wave.2.fill"; case .brightness: "sun.max.fill"; case .scroll: "arrow.up.arrow.down"
        case .zoom: "plus.magnifyingglass"; case .tabs: "rectangle.stack"; case .undo: "arrow.uturn.backward"; case .arrows: "arrow.left.arrow.right"
        }
    }
    var hasLevel: Bool { self == .volume || self == .brightness }
}

enum PadAction: Codable, Hashable {
    case none, playPause, nextTrack, previousTrack, mute, missionControl, showDesktop, apps, lock, screenshot, darkMode, keepAwake, clipboard, snapGrid
    case snap(Snap)
    case app(String)
    case shortcut(String)
    case keys(KeyCombo)

    static let simple: [PadAction] = [.none, .playPause, .nextTrack, .previousTrack, .mute, .missionControl, .showDesktop, .apps, .lock, .screenshot, .darkMode, .keepAwake, .clipboard, .snapGrid]

    var title: String {
        switch self {
        case .none: "Nothing"; case .playPause: "Play or pause"; case .nextTrack: "Next track"; case .previousTrack: "Previous track"; case .mute: "Mute"
        case .missionControl: "Mission Control"; case .showDesktop: "Show desktop"; case .apps: "Apps"; case .lock: "Lock screen"; case .screenshot: "Screenshot tools"
        case .darkMode: "Light or dark"; case .keepAwake: "Keep awake"; case .clipboard: "Open Clipboard"; case .snapGrid: "Window grid"
        case .snap(let s): s.title
        case .app(let p): URL(fileURLWithPath: p).deletingPathExtension().lastPathComponent
        case .shortcut(let n): n
        case .keys(let k): k.label
        }
    }
    var symbol: String {
        switch self {
        case .none: "circle.dashed"; case .playPause: "playpause.fill"; case .nextTrack: "forward.fill"; case .previousTrack: "backward.fill"; case .mute: "speaker.slash.fill"
        case .missionControl: "rectangle.3.group"; case .showDesktop: "menubar.dock.rectangle"; case .apps: "square.grid.3x3.fill"; case .lock: "lock.fill"; case .screenshot: "camera.viewfinder"
        case .darkMode: "circle.lefthalf.filled"; case .keepAwake: "cup.and.saucer.fill"; case .clipboard: "doc.on.clipboard"; case .snapGrid: "square.grid.3x2"
        case .snap: "rectangle.split.2x1"; case .app: "app"; case .shortcut: "square.stack.3d.up"; case .keys: "keyboard"
        }
    }
}

struct PadShape: Codable, Identifiable, Equatable {
    var id = UUID()
    var name: String
    var samples: [[CGPoint]]
    var action: PadAction
}

struct PadLayout: Codable, Identifiable, Equatable {
    var id = UUID()
    /// The app this layout is for. Nil is every other app.
    var app: String?
    var name: String
    var left: SliderKind = .brightness
    var right: SliderKind = .volume
    var bottom: SliderKind = .off
    var buttons: [PadAction] = [.previousTrack, .playPause, .nextTrack]
    var shapes: [PadShape] = []

    static var standard: PadLayout {
        PadLayout(name: "Everywhere", shapes: [
            PadShape(name: "Circle", samples: [StrokeMatcher.circle], action: .missionControl),
            PadShape(name: "Tick", samples: [StrokeMatcher.tick], action: .clipboard),
            PadShape(name: "Z", samples: [StrokeMatcher.zed], action: .keys(KeyCombo(code: 6, command: true)))
        ])
    }
}
