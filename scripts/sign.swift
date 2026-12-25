// The parts of a release that need Sill's private keys. The keys come in through standard input, so they're never in a file or in the list of running commands.
//   sign app <Sill.app>                                           signs the app        (key: the certificate, as base64 PKCS 12)
//   sign feed <zip> <version> <minimum macOS> <url> <notes> <out> writes and signs the update's description  (key: base64 Ed25519)
//   sign new                                                      makes an Ed25519 pair: the private half, then the public
import CryptoKit
import Foundation
import Security

func stop(_ s: String) -> Never { FileHandle.standardError.write(Data((s + "\n").utf8)); exit(1) }
let args = Array(CommandLine.arguments.dropFirst())
func key() -> Data {
    guard let d = Data(base64Encoded: String(decoding: FileHandle.standardInput.readDataToEndOfFile(), as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)), !d.isEmpty else { stop("That isn't a key.") }
    return d
}

switch args.first {
case "new":
    let k = Curve25519.Signing.PrivateKey()
    print(k.rawRepresentation.base64EncodedString())
    print(k.publicKey.rawRepresentation.base64EncodedString())

case "app" where args.count == 2:
    var items: CFArray?
    let opened = SecPKCS12Import(key() as CFData, [kSecImportExportPassphrase as String: "sill", kSecImportToMemoryOnly as String: true] as CFDictionary, &items)
    guard opened == errSecSuccess, let identity = (items as? [[String: Any]])?.first?[kSecImportItemIdentity as String] else { stop("The signing key won't open (\(opened)).") }
    // codesign only takes certificates this Mac trusts. Underneath, it calls these, which don't mind.
    func find<T>(_ name: String, _ type: T.Type) -> T {
        guard let p = dlsym(UnsafeMutableRawPointer(bitPattern: -2), name) else { stop("macOS no longer has \(name).") }
        return unsafeBitCast(p, to: type)
    }
    func text(_ name: String) -> CFString { find(name, UnsafePointer<CFString>.self).pointee }
    var signer: Unmanaged<AnyObject>?, code: SecStaticCode?, error: Unmanaged<CFError>?
    guard let id = Bundle(path: args[1])?.bundleIdentifier else { stop("\(args[1]) isn't an app.") }
    let options = [text("kSecCodeSignerIdentity"): identity, text("kSecCodeSignerIdentifier"): id] as CFDictionary
    guard find("SecCodeSignerCreate", (@convention(c) (CFDictionary, UInt32, UnsafeMutablePointer<Unmanaged<AnyObject>?>) -> OSStatus).self)(options, 0, &signer) == errSecSuccess, let signer,
          SecStaticCodeCreateWithPath(URL(fileURLWithPath: args[1]) as CFURL, [], &code) == errSecSuccess, let code else { stop("Can't sign \(args[1]).") }
    let add = find("SecCodeSignerAddSignatureWithErrors", (@convention(c) (AnyObject, SecStaticCode, UInt32, UnsafeMutablePointer<Unmanaged<CFError>?>?) -> OSStatus).self)
    guard add(signer.takeRetainedValue(), code, 0, &error) == errSecSuccess else { stop("Signing failed: \(error.map { "\($0.takeRetainedValue())" } ?? "no reason given")") }

case "feed" where args.count == 7:
    guard let private_ = try? Curve25519.Signing.PrivateKey(rawRepresentation: key()), let zip = try? Data(contentsOf: URL(fileURLWithPath: args[1])), let notes = try? String(contentsOfFile: args[5], encoding: .utf8) else { stop("Can't read the key, the zip or the notes.") }
    let lines = notes.split(separator: "\n").filter { $0.hasPrefix("- ") }.map { $0.dropFirst(2).replacingOccurrences(of: "**", with: "").replacingOccurrences(of: "`", with: "") }
    let feed: [String: Any] = ["version": args[2], "minimumSystem": args[3], "url": args[4], "size": zip.count, "sha256": SHA256.hash(data: zip).map { String(format: "%02x", $0) }.joined(), "notes": lines]
    guard let json = try? JSONSerialization.data(withJSONObject: feed, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]), let signature = try? private_.signature(for: json) else { stop("Can't sign the update.") }
    try! json.write(to: URL(fileURLWithPath: args[6]))
    try! Data((signature.base64EncodedString() + "\n").utf8).write(to: URL(fileURLWithPath: args[6] + ".sig"))

default: stop("Use: sign new, sign app <app>, or sign feed <zip> <version> <minimum macOS> <url> <notes> <out>")
}
