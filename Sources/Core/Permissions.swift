import AppKit

@MainActor @Observable
final class Permissions {
    static let shared = Permissions()
    private(set) var accessibility = AXIsProcessTrusted()
    @ObservationIgnored var onChange: (() -> Void)?
    @ObservationIgnored private var timer: Timer?

    /// Checks now and then, because macOS sends no notice when the switch is flipped.
    func watch() {
        timer?.invalidate()
        let t = Timer(timeInterval: 2, repeats: true) { _ in MainActor.assumeIsolated { Permissions.shared.check() } }
        t.tolerance = 0.5
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    private func check() {
        let now = AXIsProcessTrusted()
        guard now != accessibility else { return }
        accessibility = now
        onChange?()
    }

    func askForAccessibility() {
        _ = AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
    }

    func openAccessibilitySettings() {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
    }

    func fake(_ on: Bool) { accessibility = on }
}
