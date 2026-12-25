import SwiftUI

enum ModuleID: String, CaseIterable, Identifiable, Codable {
    case island, dock, clipboard, tiles, menubar, trackpad
    var id: String { rawValue }

    var title: String {
        switch self {
        case .island: "Island"
        case .dock: "Dock"
        case .clipboard: "Clipboard"
        case .tiles: "Tiles"
        case .menubar: "Menu Bar"
        case .trackpad: "Trackpad"
        }
    }

    var blurb: String {
        switch self {
        case .island: "Music, timers, files and notes at the top of the screen."
        case .dock: "A glass Dock with live widgets beside your apps."
        case .clipboard: "Double-tap ⌘ to find and paste anything you copied."
        case .tiles: "Snap windows with a shortcut or a drag to the edge."
        case .menubar: "Your Mac, code and day as small live figures."
        case .trackpad: "Hold a key and the trackpad becomes a control pad."
        }
    }

    var symbol: String {
        switch self {
        case .island: "capsule.tophalf.filled"
        case .dock: "dock.rectangle"
        case .clipboard: "doc.on.clipboard"
        case .tiles: "rectangle.split.2x1"
        case .menubar: "menubar.rectangle"
        case .trackpad: "hand.draw"
        }
    }

    /// What stops working without Accessibility, in the user's words. Nil when nothing does.
    var accessibilityUse: String? {
        switch self {
        case .clipboard: "the double tap and pasting for you"
        case .tiles: "moving windows"
        case .trackpad: "all of it"
        case .dock: "unread badges"
        case .island, .menubar: nil
        }
    }
}

struct IslandPrefs: Codable, Equatable {
    /// Tabs switched off. New ones start on, because they aren't in here.
    var hidden: [IslandTab] = []
    var showMusic = true
    var showTimers = true
    var showSigns = true
    var openOnHover = true
    /// Otherwise only the display with the notch, or with the menu bar if none has one.
    var onEveryDisplay = true
    var tabs: [IslandTab] { IslandTab.allCases.filter { !hidden.contains($0) } }

    /// 1.0 saved the tabs that were on instead of the ones that were off.
    static func upgraded(from name: String) -> IslandPrefs {
        struct First: Decodable { var tabs: [IslandTab]?; var hidden: [IslandTab]? }
        var p = Disk.load(over: IslandPrefs(), from: name)
        if let old = Disk.load(First.self, from: name), old.hidden == nil, let on = old.tabs {
            p.hidden = [.home, .timers, .upNext, .shelf, .clipboard, .notes, .stats].filter { !on.contains($0) }
        }
        return p
    }
}

enum UpdateMode: String, Codable, CaseIterable {
    case automatic, ask, off
    var title: String {
        switch self {
        case .automatic: "Install them by themselves"
        case .ask: "Tell me first"
        case .off: "Don’t check"
        }
    }
}

struct GeneralPrefs: Codable, Equatable {
    var updates = UpdateMode.automatic
    /// Whether AI Usage may run the user's own claude tool to refresh its limits.
    var freshLimits = true
}

struct DockPrefs: Codable, Equatable {
    enum Hiding: String, Codable, CaseIterable { case smart, always, never }
    enum Hover: String, Codable, CaseIterable { case rise, grow, none }
    var iconSize: Double = 50
    var hiding: Hiding = .smart
    var hover: Hover = .rise
    var onePiece = false
    var hideMacDock = true
    var showBadges = true
    var widgets: [DockWidget] = [.nowPlaying, .timer, .activity, .battery, .downloads]
    /// Paths of kept apps, in order. Nil until the first start, when the Mac Dock's apps are copied in.
    var apps: [String]?
}

struct ClipboardPrefs: Codable, Equatable {
    var doubleTap: DoubleTapKey = .command
    var keepDays = 30
    var keepCount = 500
    var excluded: [String] = ClipboardPrefs.passwordApps
    static let names = ["com.1password.1password": "1Password", "com.agilebits.onepassword7": "1Password 7", "com.bitwarden.desktop": "Bitwarden", "com.dashlane.dashlanephonefinal": "Dashlane",
                        "org.keepassxc.keepassxc": "KeePassXC", "me.proton.pass.electron": "Proton Pass", "com.lastpass.LastPass": "LastPass"]
    static let passwordApps = ["com.apple.keychainaccess", "com.apple.Passwords", "com.1password.1password",
                               "com.agilebits.onepassword7", "com.bitwarden.desktop", "com.dashlane.dashlanephonefinal",
                               "org.keepassxc.keepassxc", "me.proton.pass.electron", "com.lastpass.LastPass"]
}

struct TilesPrefs: Codable, Equatable {
    var dragToSnap = true
    var cycle = true
    var glide = true
    var gap: Double = 0
    var shortcuts: [Snap: KeyCombo] = Snap.defaultShortcuts
    var gridShortcut: KeyCombo? = KeyCombo(code: 49, control: true, option: true)
    var takeOverMacTiling = false
}

struct MenuBarPrefs: Codable, Equatable {
    var items: [MenuBarItem] = [.overview]
    var styles: [MenuBarItem: MenuBarStyle] = [:]
    var repos: [String] = []
}

struct TrackpadPrefs: Codable, Equatable {
    var key: HoldKey = .rightCommand
    var layouts: [PadLayout] = [.standard]
    var haptics = true
    var indicator = true
}

@MainActor @Observable
final class Prefs {
    static let shared = Prefs()

    var enabled: Set<ModuleID> { didSet { changed() } }
    var island: IslandPrefs { didSet { changed() } }
    var dock: DockPrefs { didSet { changed() } }
    var clipboard: ClipboardPrefs { didSet { changed() } }
    var tiles: TilesPrefs { didSet { changed() } }
    var menubar: MenuBarPrefs { didSet { changed() } }
    var trackpad: TrackpadPrefs { didSet { changed() } }
    var general: GeneralPrefs { didSet { changed() } }

    /// Called right after any setting changes, so running modules can follow.
    @ObservationIgnored var onChange: (() -> Void)?
    @ObservationIgnored private var pending = false

    private init() {
        enabled = Disk.load(Set<ModuleID>.self, from: "settings/enabled.json") ?? [.island, .clipboard, .tiles, .menubar, .trackpad]
        island = IslandPrefs.upgraded(from: "settings/island.json")
        var newDock = DockPrefs()
        if !ThisMac.isLaptop { newDock.widgets = newDock.widgets.map { $0 == .battery ? .clock : $0 } }
        dock = Disk.load(over: newDock, from: "settings/dock.json")
        clipboard = Disk.load(over: ClipboardPrefs(), from: "settings/clipboard.json")
        tiles = Disk.load(over: TilesPrefs(), from: "settings/tiles.json")
        menubar = Disk.load(over: MenuBarPrefs(), from: "settings/menubar.json")
        trackpad = Disk.load(over: TrackpadPrefs(), from: "settings/trackpad.json")
        general = Disk.load(over: GeneralPrefs(), from: "settings/general.json")
    }

    private func changed() {
        guard !pending else { return }
        pending = true
        DispatchQueue.main.async { [self] in
            pending = false
            save()
            onChange?()
        }
    }

    func save() {
        Disk.save(enabled, to: "settings/enabled.json")
        Disk.save(island, to: "settings/island.json")
        Disk.save(dock, to: "settings/dock.json")
        Disk.save(clipboard, to: "settings/clipboard.json")
        Disk.save(tiles, to: "settings/tiles.json")
        Disk.save(menubar, to: "settings/menubar.json")
        Disk.save(trackpad, to: "settings/trackpad.json")
        Disk.save(general, to: "settings/general.json")
    }
}
