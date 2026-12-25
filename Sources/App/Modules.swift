import AppKit

/// Starts and stops the six modules as their switches change.
@MainActor
final class Modules {
    static let shared = Modules()
    let island = IslandController()
    let dock = DockController()
    let clipboard = ClipboardController()
    let tiles = TilesController()
    let menubar = MenuBarController()
    let trackpad = TrackpadController()
    private var on: Set<ModuleID> = []

    func module(_ id: ModuleID) -> SillModule {
        switch id {
        case .island: island; case .dock: dock; case .clipboard: clipboard; case .tiles: tiles; case .menubar: menubar; case .trackpad: trackpad
        }
    }

    func apply() {
        let want = Prefs.shared.enabled
        for id in ModuleID.allCases {
            if want.contains(id), !on.contains(id) { on.insert(id); module(id).start() }
            else if !want.contains(id), on.contains(id) { on.remove(id); module(id).stop() }
            else if on.contains(id) { module(id).prefsChanged() }
        }
    }

    /// Accessibility was allowed or taken away: anything that depends on it starts over.
    func restartForPermission() {
        for id in on where id.accessibilityUse != nil && id != .dock { module(id).stop(); module(id).start() }
    }

    /// Something of Sill's is open in front of the user.
    var isInUse: Bool { island.isOpen || CardPanel.shared.owner != nil || clipboard.isOpen || SettingsWindow.shared.isOpen || KeepAwake.shared.isOn || TimerCenter.shared.timers.contains { !$0.isPaused && $0.remaining(at: Date()) < 60 } }

    func stopAll() { for id in on { module(id).stop() }; on = [] }
}
