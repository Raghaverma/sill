import AppKit
import CryptoKit
import ServiceManagement

/// What a new version says about itself. The whole of it is signed, so nobody can change a word on the way.
struct Release: Codable, Equatable {
    var version: String
    var minimumSystem: String
    var url: URL
    var size: Int
    var sha256: String
    var notes: [String]
}

enum UpdateError: LocalizedError, Equatable {
    case offline, badSignature, damaged, notSill, cantMove, cantWrite, didntStart(String)
    var errorDescription: String? {
        switch self {
        case .offline: "Sill couldn’t reach GitHub. It’ll try again later."
        case .badSignature: "The update isn’t signed by Sill’s maker, so it wasn’t installed."
        case .damaged: "The update didn’t arrive in one piece. Sill will try again later."
        case .notSill: "What arrived isn’t a genuine copy of Sill, so it wasn’t installed."
        case .cantMove: "Move Sill to your Applications folder and open it there. Then it can update itself."
        case .cantWrite: "Sill isn’t allowed to replace itself where it is. Download the new version instead."
        case .didntStart(let v): "Sill \(v) didn’t start on this Mac, so this version was put back."
        }
    }
}

/// The rules an update has to pass. No networking and no files of its own, so it can all be tested.
enum UpdateRules {
    /// Half of the pair that signs releases. The other half never leaves its owner's keychain.
    static let publicKey = "Hp6nX53gsfsIpSpPTJ2yAvarlknd4WZ4WAmBX6stQyU="
    /// Every real copy of Sill is signed with this certificate. macOS uses the same test to decide whether an update may keep its permissions.
    static let requirement = "identifier \"in.raghav.sill\" and certificate leaf = H\"b1b068d88df9ac402a58ef41f7e75654054f9dcb\""

    static func read(_ feed: Data, signature: Data, key: Curve25519.Signing.PublicKey) throws -> Release {
        // First of all, before looking at anything it says.
        guard let raw = Data(base64Encoded: String(decoding: signature, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)), key.isValidSignature(raw, for: feed) else { throw UpdateError.badSignature }
        guard let r = try? JSONDecoder().decode(Release.self, from: feed), r.url.scheme == "https" || isLocalTest(r.url), r.size > 0, r.size < 300_000_000 else { throw UpdateError.damaged }
        return r
    }

    /// 1.10 comes after 1.9.
    static func isNewer(_ a: String, than b: String) -> Bool {
        func parts(_ s: String) -> [Int] { s.split(separator: ".").map { Int($0) ?? 0 } }
        let x = parts(a), y = parts(b)
        for i in 0..<max(x.count, y.count) {
            let p = i < x.count ? x[i] : 0, q = i < y.count ? y[i] : 0
            if p != q { return p > q }
        }
        return false
    }

    static func runs(_ minimum: String, on v: OperatingSystemVersion = ProcessInfo.processInfo.operatingSystemVersion) -> Bool {
        !isNewer(minimum, than: "\(v.majorVersion).\(v.minorVersion).\(v.patchVersion)")
    }

    static func matches(_ file: URL, _ r: Release) -> Bool {
        guard let h = try? FileHandle(forReadingFrom: file) else { return false }
        defer { try? h.close() }
        var hash = SHA256(), size = 0
        while let chunk = try? h.read(upToCount: 1 << 20), !chunk.isEmpty { hash.update(data: chunk); size += chunk.count }
        return size == r.size && hash.finalize().map { String(format: "%02x", $0) }.joined() == r.sha256.lowercased()
    }

    /// Whether an app on disk is whole and passes a requirement, such as being signed with Sill's certificate.
    static func isGenuine(_ app: URL, _ requirement: String) -> Bool {
        var code: SecStaticCode?, rule: SecRequirement?
        guard SecStaticCodeCreateWithPath(app as CFURL, [], &code) == errSecSuccess, let code, SecRequirementCreateWithString(requirement as CFString, [], &rule) == errSecSuccess else { return false }
        return SecStaticCodeCheckValidity(code, SecCSFlags(rawValue: kSecCSStrictValidate | kSecCSCheckAllArchitectures | kSecCSCheckNestedCode), rule) == errSecSuccess
    }

    private static func isLocalTest(_ u: URL) -> Bool {
        #if DEBUG
        u.host() == "127.0.0.1"
        #else
        false
        #endif
    }
}

/// Keeps Sill up to date: finds a new version, checks it's genuine, and swaps it in while nobody is using the Mac.
@MainActor @Observable
final class Updater {
    static let shared = Updater()

    enum State: Equatable {
        case idle, checking, upToDate
        case available(Release), downloading(Release, Double), ready(Release)
        case failed(String)
    }
    private(set) var state = State.idle { didSet { if isHurried, state != oldValue { print("update:", state) } } }
    private(set) var lastChecked = Disk.load(Date.self, from: "update-checked.json")

    static let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
    static let page = URL(string: "https://github.com/Raghaverma/sill/releases/latest")!

    /// A copy someone built themselves shouldn't be swapped for the public one behind their back.
    let isOfficial: Bool
    @ObservationIgnored private var feed = URL(string: "https://github.com/Raghaverma/sill/releases/latest/download/update.json")!
    @ObservationIgnored private var key = Data(base64Encoded: UpdateRules.publicKey).flatMap { try? Curve25519.Signing.PublicKey(rawRepresentation: $0) }
    @ObservationIgnored private var requirement = UpdateRules.requirement
    @ObservationIgnored private var staged: URL?
    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var isBusy = false
    /// Sill is quitting to make way for the new version.
    @ObservationIgnored private(set) var isLeaving = false
    @ObservationIgnored private var nextTry = Date.distantPast
    @ObservationIgnored private var told = ""
    /// Set by scripts/updatetest.sh, which can't wait for hours or for the user to leave.
    @ObservationIgnored private var isHurried = false
    /// How many seconds the Mac has to be left alone before an update goes in.
    @ObservationIgnored private var patience = 180.0
    private var marker: URL { Disk.url("updating.json") }
    private var refused: URL { Disk.url("refused-update") }
    private struct Marker: Codable { var from: String; var to: String; var login: Bool? }

    private init() {
        #if DEBUG
        let env = ProcessInfo.processInfo.environment
        if let f = env["SILL_FEED"].flatMap(URL.init(string:)) { feed = f }
        if let k = env["SILL_FEED_KEY"].flatMap({ Data(base64Encoded: $0) }) { key = try? .init(rawRepresentation: k) }
        if let r = env["SILL_FEED_SIGNER"] { requirement = r }
        if let now = env["SILL_UPDATE_NOW"] { isHurried = true; patience = now == "hold" ? .infinity : 0; setvbuf(stdout, nil, _IOLBF, 0) }
        #endif
        isOfficial = UpdateRules.isGenuine(Bundle.main.bundleURL, requirement)
    }

    private var mode: UpdateMode { Prefs.shared.general.updates }

    func start() {
        guard isOfficial else { return }
        // Not straight away, so opening Sill is never slowed down by it.
        DispatchQueue.main.asyncAfter(deadline: .now() + (isHurried ? 1 : 20)) { MainActor.assumeIsolated { Updater.shared.tick() } }
        let t = Timer(timeInterval: isHurried ? 1 : 60, repeats: true) { _ in MainActor.assumeIsolated { Updater.shared.tick() } }
        t.tolerance = isHurried ? 0 : 15
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    private func tick() {
        guard mode != .off else { return }
        if case .ready = state { if mode == .automatic, isQuiet { install() }; return }
        guard Date() >= nextTry, Date().timeIntervalSince(lastChecked ?? .distantPast) > 6 * 3600 else { return }
        // If there's no answer, leave it be for half an hour.
        nextTry = Date().addingTimeInterval(1800)
        Task { await check() }
    }

    // MARK: Finding and checking

    func check(asked: Bool = false) async {
        guard isOfficial, !isBusy else { return }
        if case .ready = state { return }
        isBusy = true
        defer { isBusy = false }
        if asked { state = .checking }
        do {
            guard let key else { throw UpdateError.badSignature }
            let json = try await get(feed), signature = try await get(feed.appendingPathExtension("sig"))
            lastChecked = Date()
            Disk.save(lastChecked, to: "update-checked.json")
            let r = try UpdateRules.read(json, signature: signature, key: key)
            let wasRefused = (try? String(contentsOf: refused, encoding: .utf8)) == r.version
            guard UpdateRules.isNewer(r.version, than: Self.version), UpdateRules.runs(r.minimumSystem) else { state = .upToDate; return }
            guard asked || !wasRefused else { throw UpdateError.didntStart(r.version) }
            state = .available(r)
            if mode == .automatic || asked { try await download(r) }
            else if told != r.version { told = r.version; Signs.shared.post(Sign(symbol: "arrow.down.circle.fill", text: "Sill \(r.version) is out"), seconds: 6) }
        } catch {
            // Being offline is nobody's mistake, so only say so to someone who asked.
            let e = error as? UpdateError ?? .offline
            state = asked || e != .offline ? .failed(e.localizedDescription) : .idle
        }
    }

    func downloadNow() async {
        guard case .available(let r) = state, !isBusy else { return }
        isBusy = true
        defer { isBusy = false }
        do { try await download(r) } catch { state = .failed((error as? UpdateError ?? .offline).localizedDescription) }
    }

    private static let session: URLSession = {
        let c = URLSessionConfiguration.ephemeral
        c.timeoutIntervalForRequest = 30
        c.waitsForConnectivity = false
        return URLSession(configuration: c)
    }()

    private func get(_ url: URL) async throws -> Data {
        guard let (data, answer) = try? await Self.session.data(from: url), (answer as? HTTPURLResponse)?.statusCode == 200, data.count < 200_000 else { throw UpdateError.offline }
        return data
    }

    private func download(_ r: Release) async throws {
        let app = Bundle.main.bundleURL, files = FileManager.default
        // macOS runs a freshly downloaded app from a hidden read-only copy until someone moves it.
        guard !app.path.contains("/AppTranslocation/"), !app.path.hasPrefix("/Volumes/") else { throw UpdateError.cantMove }
        guard files.isWritableFile(atPath: app.deletingLastPathComponent().path) else { throw UpdateError.cantWrite }
        state = .downloading(r, 0)
        let progress = Progress { p in Task { @MainActor in if case .downloading = Updater.shared.state { Updater.shared.state = .downloading(r, p) } } }
        guard let (file, answer) = try? await Self.session.download(from: r.url, delegate: progress), (answer as? HTTPURLResponse)?.statusCode == 200 else { throw UpdateError.offline }
        defer { try? files.removeItem(at: file) }
        guard UpdateRules.matches(file, r) else { throw UpdateError.damaged }
        // On the same disk as the app, so swapping them is one step that can't be left half done.
        let room = try files.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: app, create: true)
        guard await Shell.run("/usr/bin/ditto", ["-x", "-k", file.path, room.path], timeout: 60) != nil else { throw UpdateError.damaged }
        let new = room.appendingPathComponent("Sill.app")
        guard isSill(new, r) else { try? files.removeItem(at: room); throw UpdateError.notSill }
        staged = new
        state = .ready(r)
        if mode != .automatic { Signs.shared.post(Sign(symbol: "arrow.down.circle.fill", text: "Sill \(r.version) is ready"), seconds: 6) }
    }

    private func isSill(_ app: URL, _ r: Release) -> Bool {
        guard let b = Bundle(url: app), b.bundleIdentifier == Bundle.main.bundleIdentifier, b.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String == r.version else { return false }
        return UpdateRules.isGenuine(app, requirement)
    }

    // MARK: Swapping it in

    /// Nobody has touched the Mac for a while, nothing of Sill's is open, and nothing is running in its terminal.
    private var isQuiet: Bool {
        let any = CGEventType(rawValue: ~0)!
        return CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: any) >= patience && !Modules.shared.isInUse && !IslandTerminal.shared.isInUse
    }

    /// Swaps the new version in and opens it.
    func install() {
        guard case .ready(let r) = state, let staged else { return }
        let app = Bundle.main.bundleURL, files = FileManager.default
        // It has been lying around since it was checked.
        guard isSill(staged, r) else { state = .failed(UpdateError.notSill.localizedDescription); return }
        let last = Disk.url("previous-version")
        Disk.save(Marker(from: Self.version, to: r.version, login: SMAppService.mainApp.status == .enabled), to: "updating.json")
        guard renamex_np(staged.path, app.path, UInt32(RENAME_SWAP)) == 0 else {
            try? files.removeItem(at: marker)
            state = .failed(UpdateError.cantWrite.localizedDescription)
            return
        }
        // What's there now is the old version. Keep it until the new one has shown it works.
        try? files.removeItem(at: last)
        try? files.moveItem(at: staged, to: last)
        try? files.removeItem(at: staged.deletingLastPathComponent())
        self.staged = nil
        isLeaving = true
        ClipHistory.shared.handOver()
        Self.open(app, previous: last, marker: marker, refused: refused, version: r.version, folder: ProcessInfo.processInfo.environment["SILL_FOLDER"] ?? "")
        NSApp.terminate(nil)
    }

    /// An update that's waiting when Sill quits is dropped rather than swapped in, because nothing would be there to undo it if it didn't start.
    func quitting() {
        guard let staged else { return }
        self.staged = nil
        try? FileManager.default.removeItem(at: staged.deletingLastPathComponent())
        // So it's fetched again soon after Sill is next opened, not hours later.
        try? FileManager.default.removeItem(at: Disk.url("update-checked.json"))
    }

    /// Waits for this copy to quit, opens the new one, and puts the old one back if the new one isn't up within half a minute.
    private static func open(_ app: URL, previous: URL, marker: URL, refused: URL, version: String, folder: String) {
        let script = """
        start() { if [ -n "$7" ]; then /usr/bin/open -g --env SILL_FOLDER="$7" "$2" --args --quiet; else /usr/bin/open -g "$2" --args --quiet; fi; }
        while kill -0 "$1" 2>/dev/null; do sleep 0.1; done
        start "$@"
        for i in $(seq 1 60); do sleep 0.5; [ -e "$4" ] || exit 0; done
        [ -d "$3" ] || exit 1
        printf %s "$6" > "$5"
        for p in $(/usr/bin/pgrep -x Sill); do [ "$(/bin/ps -o comm= -p "$p")" = "$2/Contents/MacOS/Sill" ] && kill -9 "$p"; done
        rm -rf "$3-failed"; mv "$2" "$3-failed" && mv "$3" "$2" && rm -rf "$3-failed" "$4" && start "$@"
        """
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/sh")
        p.arguments = ["-c", script, "sill-update", "\(ProcessInfo.processInfo.processIdentifier)", app.path, previous.path, marker.path, refused.path, version, folder]
        p.standardInput = FileHandle.nullDevice
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        try? p.run()
    }

    /// The first thing a new version does is say it's here. That's what stops the old one from being put back.
    /// It comes before the rest of Sill starts, and off the main thread, because macOS may be waiting there for the user to answer a question.
    func finishLastUpdate() {
        guard let m = Disk.load(Marker.self, from: "updating.json") else { return }
        let done = [marker, Disk.url("previous-version")] + (m.to == Self.version ? [refused] : [])
        // If someone has put in another version by hand since, there's nothing to go back to.
        DispatchQueue.global().asyncAfter(deadline: .now() + (m.to == Self.version ? 4 : 0)) { for u in done { try? FileManager.default.removeItem(at: u) } }
        guard m.to == Self.version else { return }
        // In case macOS took the new version for a stranger and stopped opening it at login.
        if m.login == true, SMAppService.mainApp.status != .enabled { try? SMAppService.mainApp.register() }
        DispatchQueue.main.asyncAfter(deadline: .now() + 4) { MainActor.assumeIsolated { Signs.shared.post(Sign(symbol: "checkmark.circle.fill", text: "Updated to \(m.to)"), seconds: 5) } }
    }

    private final class Progress: NSObject, URLSessionDownloadDelegate {
        let tell: @Sendable (Double) -> Void
        init(_ tell: @escaping @Sendable (Double) -> Void) { self.tell = tell }
        func urlSession(_ s: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo: URL) {}
        func urlSession(_ s: URLSession, downloadTask: URLSessionDownloadTask, didWriteData: Int64, totalBytesWritten done: Int64, totalBytesExpectedToWrite all: Int64) { if all > 0 { tell(Double(done) / Double(all)) } }
    }

    #if DEBUG
    func fake(_ s: State) { state = s; lastChecked = Date().addingTimeInterval(-900) }
    #endif
}
