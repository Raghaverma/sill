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
    var tabs: [IslandTab] = IslandTab.allCases
    var showMusic = true
    var showTimers = true
    var showSigns = true
    var openOnHover = true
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

    /// Called right after any setting changes, so running modules can follow.
    @ObservationIgnored var onChange: (() -> Void)?
    @ObservationIgnored private var pending = false

    private init() {
        enabled = Disk.load(Set<ModuleID>.self, from: "settings/enabled.json") ?? [.island, .clipboard, .tiles, .menubar, .trackpad]
        island = Disk.load(IslandPrefs.self, from: "settings/island.json") ?? .init()
        dock = Disk.load(DockPrefs.self, from: "settings/dock.json") ?? .init()
        clipboard = Disk.load(ClipboardPrefs.self, from: "settings/clipboard.json") ?? .init()
        tiles = Disk.load(TilesPrefs.self, from: "settings/tiles.json") ?? .init()
        menubar = Disk.load(MenuBarPrefs.self, from: "settings/menubar.json") ?? .init()
        trackpad = Disk.load(TrackpadPrefs.self, from: "settings/trackpad.json") ?? .init()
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
    }
}
