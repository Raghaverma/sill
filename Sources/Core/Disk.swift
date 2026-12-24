import Foundation

/// Small JSON files in Application Support. Previews and tests point this at a temporary folder.
enum Disk {
    nonisolated(unsafe) static var folder: URL = {
        if let other = ProcessInfo.processInfo.environment["SILL_FOLDER"] { return URL(fileURLWithPath: other, isDirectory: true) }
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent("Sill", isDirectory: true)
    }()

    static func url(_ name: String) -> URL { folder.appendingPathComponent(name) }

    static func load<T: Decodable>(_ type: T.Type, from name: String) -> T? {
        guard let data = try? Data(contentsOf: url(name)) else { return nil }
        return try? JSONDecoder().decode(type, from: data)
    }

    /// Loads settings over their defaults, so a setting added in a newer version doesn't reset the ones already saved.
    static func load<T: Codable>(over defaults: T, from name: String) -> T {
        guard let data = try? Data(contentsOf: url(name)), let saved = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let start = try? JSONEncoder().encode(defaults), var all = try? JSONSerialization.jsonObject(with: start) as? [String: Any] else { return defaults }
        // A cleared optional isn't written at all, so its absence means nil rather than "use the default".
        for case let (name?, value) in Mirror(reflecting: defaults).children where Mirror(reflecting: value).displayStyle == .optional { all[name] = nil }
        all.merge(saved) { $1 }
        guard let merged = try? JSONSerialization.data(withJSONObject: all) else { return defaults }
        return (try? JSONDecoder().decode(T.self, from: merged)) ?? defaults
    }

    static func save<T: Encodable>(_ value: T, to name: String) {
        guard let data = try? JSONEncoder().encode(value) else { return }
        write(data, to: name)
    }

    static func write(_ data: Data, to name: String) {
        let target = url(name)
        try? FileManager.default.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true,
                                                 attributes: [.posixPermissions: 0o700])
        try? data.write(to: target, options: .atomic)
    }
}
