import AppKit
import IOKit.ps

/// What this Mac has, so Sill doesn't offer what can't work on it.
@MainActor
enum ThisMac {
    #if DEBUG
    /// Lets a MacBook stand in for a Mac mini while testing.
    static var actsAsDesktop = ProcessInfo.processInfo.environment["SILL_DESKTOP"] != nil
    #else
    static let actsAsDesktop = false
    #endif

    static var isLaptop: Bool { !actsAsDesktop && SystemMonitor.shared.battery != nil }

    static func hasNotch(_ s: NSScreen) -> Bool { !actsAsDesktop && s.safeAreaInsets.top > 0 && s.auxiliaryTopLeftArea != nil }

    static func offers(_ k: MenuBarItem) -> Bool { k != .battery || isLaptop }
    static func offers(_ w: DockWidget) -> Bool { w != .battery || isLaptop }
}
