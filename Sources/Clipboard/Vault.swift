import CryptoKit
import Foundation
import Security

/// Encrypts the clipboard history. The key lives in the login keychain.
///
/// Unless Apple vouches for an app's maker, macOS only lets the very build that stored a key read it again. Each new version would have
/// to ask for the user's password, often with nobody there. So as Sill updates itself, the old version leaves the key in a file that only
/// this account can read. Seconds later the new one puts it in the keychain as its own, and deletes the file.
struct Vault {
    let key: SymmetricKey

    init(key: SymmetricKey) { self.key = key }
    private init?(_ d: Data?) { guard let d, d.count == 32 else { return nil }; key = SymmetricKey(data: d) }

    func seal(_ d: Data) -> Data? { try? AES.GCM.seal(d, using: key).combined }
    func open(_ d: Data) -> Data? { (try? AES.GCM.SealedBox(combined: d)).flatMap { try? AES.GCM.open($0, using: key) } }

    /// A copy with a data folder of its own has a key of its own too. It would otherwise take the real one away from the copy that uses it.
    static let service = "in.raghav.sill.clipboard" + (ownFolder.map { " " + $0 } ?? "")
    static let ownFolder = ProcessInfo.processInfo.environment["SILL_FOLDER"]
    private static var handover: URL { Disk.url("clipboard/handover") }

    /// The key, if it can be had without asking anyone. The first time there isn't one, so this makes it.
    static func find(_ service: String = Vault.service) -> Vault? {
        let (status, saved) = read(service, asking: false)
        if let v = Vault(saved) ?? Vault(try? Data(contentsOf: handover)) { return v }
        guard status == errSecItemNotFound else { return nil }
        let new = Vault(key: SymmetricKey(size: .bits256))
        return new.keep(service) ? new : nil
    }

    /// The key, after macOS has asked the user for their password. Never call this on the main thread: the answer may be hours away.
    static func ask(_ service: String = Vault.service) -> Vault? {
        guard let v = Vault(read(service, asking: true).1) else { return nil }
        // Stored again as this build's own, so it only has to ask once, whichever button they chose.
        v.keep(service)
        return v
    }

    /// For the next version. The last thing before Sill is replaced.
    static func handOver(_ v: Vault?, _ service: String = Vault.service) {
        guard let v = v ?? Vault(read(service, asking: false).1) else { return }
        _ = leave(v.data)
    }

    /// Finishes a handover: the key goes into the keychain and the file goes away. After a failed update that's the old version again, which can read its own.
    static func settle(_ service: String = Vault.service) {
        guard let d = try? Data(contentsOf: handover) else { return }
        if let v = Vault(d), read(service, asking: false).1 != d { v.keep(service) } else { try? FileManager.default.removeItem(at: handover) }
    }

    private var data: Data { key.withUnsafeBytes { Data($0) } }

    /// Puts the key in the keychain as this build's own. The old entry has to go first, so the file makes sure the key can't get lost in between.
    @discardableResult private func keep(_ service: String) -> Bool {
        guard Self.leave(data) else { return false }
        SecItemDelete(Self.entry(service) as CFDictionary)
        guard SecItemAdd(Self.entry(service).merging([kSecValueData as String: data]) { $1 } as CFDictionary, nil) == errSecSuccess, Self.read(service, asking: false).1 == data else { return false }
        try? FileManager.default.removeItem(at: Self.handover)
        return true
    }

    private static func entry(_ service: String) -> [String: Any] { [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service, kSecAttrAccount as String: "history"] }

    private static func read(_ service: String, asking: Bool) -> (OSStatus, Data?) {
        // This switch is for the whole app, so it's only off for as long as the question takes.
        if !asking { SecKeychainSetUserInteractionAllowed(false) }
        defer { if !asking { SecKeychainSetUserInteractionAllowed(true) } }
        var found: AnyObject?
        let status = SecItemCopyMatching(entry(service).merging([kSecReturnData as String: true]) { $1 } as CFDictionary, &found)
        return (status, found as? Data)
    }

    private static func leave(_ d: Data) -> Bool {
        let files = FileManager.default
        try? files.createDirectory(at: handover.deletingLastPathComponent(), withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        try? files.removeItem(at: handover)
        return files.createFile(atPath: handover.path, contents: d, attributes: [.posixPermissions: 0o600])
    }
}
