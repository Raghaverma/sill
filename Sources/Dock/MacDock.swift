import AppKit

/// Hides the Mac's own Dock and puts it back exactly as it was.
/// The old settings are on disk before anything changes, so even a crash can be undone on the next start.
@MainActor
enum MacDock {
    private struct Saved: Codable { var autohide: Bool?; var delay: Double?; var speed: Double? }
    private static let file = "macdock.json"
    /// Tests point these at a made-up program, so they never touch the real Dock.
    static var domain = "com.apple.dock" as CFString
    static var restarts = true

    static var isHidden: Bool { FileManager.default.fileExists(atPath: Disk.url(file).path) }

    private static func read<T>(_ key: String) -> T? {
        CFPreferencesAppSynchronize(domain)
        return CFPreferencesCopyAppValue(key as CFString, domain) as? T
    }
    private static func write(_ key: String, _ value: Any?) { CFPreferencesSetAppValue(key as CFString, value as CFPropertyList?, domain) }

    static func hide() {
        guard !isHidden else { return }
        Disk.save(Saved(autohide: read("autohide"), delay: read("autohide-delay"), speed: read("autohide-time-modifier")), to: file)
        guard isHidden else { return }
        write("autohide", true)
        write("autohide-delay", 1000.0)
        write("autohide-time-modifier", 0.0)
        restart()
    }

    static func restore() {
        guard let s = Disk.load(Saved.self, from: file) else { return }
        write("autohide", s.autohide)
        write("autohide-delay", s.delay)
        write("autohide-time-modifier", s.speed)
        restart()
        try? FileManager.default.removeItem(at: Disk.url(file))
    }

    private static func restart() {
        CFPreferencesAppSynchronize(domain)
        guard restarts else { return }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/killall")
        p.arguments = ["Dock"]
        try? p.run()
        p.waitUntilExit()
    }

    /// The apps kept in the Mac's Dock, in order.
    static var keptApps: [String] {
        let list: [[String: Any]] = read("persistent-apps") ?? []
        return list.compactMap { entry in
            guard let tile = entry["tile-data"] as? [String: Any], let file = tile["file-data"] as? [String: Any],
                  let s = file["_CFURLString"] as? String else { return nil }
            let path = s.hasPrefix("file:") ? URL(string: s)?.path : s
            return path.flatMap { FileManager.default.fileExists(atPath: $0) ? $0 : nil }
        }
    }

    /// Unread counts, read from the Mac Dock's own tiles. Needs Accessibility.
    static func badges() -> [String: String] {
        guard AXIsProcessTrusted(), let dock = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock").first else { return [:] }
        func get(_ e: AXUIElement, _ k: String) -> AnyObject? { var v: AnyObject?; AXUIElementCopyAttributeValue(e, k as CFString, &v); return v }
        let app = AXUIElementCreateApplication(dock.processIdentifier)
        AXUIElementSetMessagingTimeout(app, 0.3)
        var out: [String: String] = [:]
        for list in get(app, kAXChildrenAttribute) as? [AXUIElement] ?? [] {
            for tile in get(list, kAXChildrenAttribute) as? [AXUIElement] ?? [] {
                if let label = get(tile, "AXStatusLabel") as? String, !label.isEmpty, let url = get(tile, kAXURLAttribute) as? URL { out[url.path] = label }
            }
        }
        return out
    }
}
