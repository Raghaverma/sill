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
