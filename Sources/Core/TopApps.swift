import AppKit

extension NSWorkspace {
    /// The icon of what's really there. A link's own icon has an arrow on it, and Safari in Applications is a link.
    func trueIcon(_ path: String) -> NSImage { icon(forFile: URL(fileURLWithPath: path).resolvingSymlinksInPath().path) }
}

/// An app or a program and how much of something it's using.
struct AppUse: Identifiable, Equatable {
    var id: String
    var name: String
    /// The app's folder, for its icon. Nil for a program that isn't an app.
    var app: String?
    var value: Double
}

enum ProcessList {
    struct Row: Equatable { var pid: Int32; var seconds: Double; var memory: UInt64; var path: String }

    /// Reads `ps -Axo pid=,time=,rss=,comm=`. It covers every process, whoever it belongs to, which a program can't do by itself.
    static func parse(_ s: String) -> [Row] {
        s.split(separator: "\n").compactMap { line in
            let p = line.split(separator: " ", maxSplits: 3)
            guard p.count == 4, let pid = Int32(p[0]), let kilobytes = UInt64(p[2]) else { return nil }
            let seconds = p[1].split(separator: ":").reduce(0.0) { $0 * 60 + (Double($1) ?? 0) }
            return Row(pid: pid, seconds: seconds, memory: kilobytes * 1024, path: p[3].trimmingCharacters(in: .whitespaces))
        }
    }

    /// Reads the last sample of `nettop -P -d -L 2 -x -n -J bytes_in,bytes_out`, where each line is name.pid,in,out,
    static func parseNetwork(_ s: String) -> [(pid: Int32, bytes: Double)] {
        (s.components(separatedBy: ",bytes_in,bytes_out,").last ?? "").split(separator: "\n").compactMap { line in
            let p = line.split(separator: ",", omittingEmptySubsequences: false)
            guard p.count >= 3, let pid = p[0].split(separator: ".").last.flatMap({ Int32($0) }), let a = Double(p[1]), let b = Double(p[2]), a + b > 0 else { return nil }
            return (pid, a + b)
        }
    }

    /// Whose process this is. Everything inside an app's folder is that app, so a browser's many helpers are one line.
    static func owner(of path: String) -> (id: String, name: String, app: String?) {
        if let r = path.range(of: ".app/") {
            let app = String(path[..<r.lowerBound])
            return (app, (app as NSString).lastPathComponent, app + ".app")
        }
        // Some tools are files named after their version, such as …/claude/versions/2.1.358.
        var parts = path.split(separator: "/").map(String.init)
        while parts.count > 1, let last = parts.last, last == "versions" || last.allSatisfy({ $0.isNumber || $0 == "." }) { parts.removeLast() }
        let name = parts.last ?? path
        return (name, name, nil)
    }

    static func top(_ values: [(path: String, value: Double)], _ n: Int = 5) -> [AppUse] {
        var sums: [String: AppUse] = [:]
        for v in values where v.value > 0 {
            let o = owner(of: v.path)
            sums[o.id, default: AppUse(id: o.id, name: o.name, app: o.app, value: 0)].value += v.value
        }
        return Array(sums.values.sorted { ($0.value, $1.name) > ($1.value, $0.name) }.prefix(n))
    }

    // MARK: Asking macOS

    static func path(of pid: Int32) -> String? {
        var buffer = [CChar](repeating: 0, count: 4096)
        return proc_pidpath(pid, &buffer, UInt32(buffer.count)) > 0 ? String(cString: buffer) : nil
    }

    private static let responsible: (@convention(c) (pid_t) -> pid_t)? = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "responsibility_get_pid_responsible_for_pid")
        .map { unsafeBitCast($0, to: (@convention(c) (pid_t) -> pid_t).self) }

    /// macOS runs some of an app's work, such as web pages, in services of its own. Those count towards the app they work for.
    static func home(of pid: Int32, _ own: String) -> String {
        guard own.contains(".xpc/"), let boss = responsible?(pid), boss > 0, boss != pid else { return own }
        return path(of: boss) ?? own
    }

    /// The figure Activity Monitor calls Memory. macOS only tells it to the process's own user, so nil for the system's.
    static func footprint(of pid: Int32) -> UInt64? {
        var info = rusage_info_v2()
        let ok = withUnsafeMutablePointer(to: &info) { $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { proc_pid_rusage(pid, RUSAGE_INFO_V2, $0) } }
        return ok == 0 ? info.ri_phys_footprint : nil
    }

    static func now() async -> [Row] { await Shell.run("/bin/ps", ["-Axo", "pid=,time=,rss=,comm="]).map(parse) ?? [] }
}

/// The five apps using the most of one thing, measured only while a card shows them.
@MainActor @Observable
final class TopApps {
    enum Kind: CaseIterable { case processor, memory, network }
    private static let all = Dictionary(uniqueKeysWithValues: Kind.allCases.map { ($0, TopApps($0)) })
    static func using(_ k: Kind) -> TopApps { all[k]! }

    let kind: Kind
    private(set) var isShown = false
    private(set) var apps: [AppUse] = []
    private(set) var isMeasured = false
    @ObservationIgnored private var turn = 0
    @ObservationIgnored private var isFake = false

    private init(_ k: Kind) { kind = k }

    func show() {
        isShown = true
        guard !isFake else { return }
        turn += 1
        isMeasured = false
        let mine = turn
        Task { await measure(mine) }
    }

    func hide() {
        isShown = false
        guard !isFake else { return }
        turn += 1
        apps = []
    }

    private func measure(_ mine: Int) async {
        var before: (at: Date, seconds: [Int32: Double])?
        while mine == turn {
            var new: [AppUse]?
            switch kind {
            case .processor:
                // How much each has used in total says little; how much since last time is what it's using now.
                let rows = await ProcessList.now(), at = Date()
                if let before {
                    let span = max(at.timeIntervalSince(before.at), 0.1) * Double(ProcessInfo.processInfo.activeProcessorCount)
                    new = await Task.detached(priority: .userInitiated) {
                        ProcessList.top(rows.map { (ProcessList.home(of: $0.pid, $0.path), max(0, $0.seconds - (before.seconds[$0.pid] ?? $0.seconds)) / span) })
                    }.value
                }
                before = (at, Dictionary(rows.map { ($0.pid, $0.seconds) }) { a, _ in a })
            case .memory:
                let rows = await ProcessList.now()
                new = await Task.detached(priority: .userInitiated) { ProcessList.top(rows.map { (ProcessList.home(of: $0.pid, $0.path), Double(ProcessList.footprint(of: $0.pid) ?? $0.memory)) }) }.value
            case .network:
                // Only traffic that leaves the Mac. Programs talking to each other here would drown it out.
                let out = await Shell.run("/usr/bin/nettop", ["-P", "-d", "-L", "2", "-s", "2", "-x", "-n", "-t", "external", "-J", "bytes_in,bytes_out"]) ?? ""
                new = await Task.detached(priority: .userInitiated) {
                    ProcessList.top(ProcessList.parseNetwork(out).compactMap { r in ProcessList.path(of: r.pid).map { (ProcessList.home(of: r.pid, $0), r.bytes / 2) } })
                }.value
            }
            guard mine == turn else { return }
            if let new { apps = new; isMeasured = true }
            try? await Task.sleep(for: .seconds(kind == .network ? 0.5 : new == nil ? 1 : 3))
        }
    }

    static func fake() {
        func list(_ v: [(String, String, Double)]) -> [AppUse] { v.map { AppUse(id: $0.0, name: $0.0, app: $0.1 + $0.0 + ".app", value: $0.2) } }
        let fakes: [Kind: [AppUse]] = [.processor: list([("Photos", "/System/Applications/", 0.094), ("Safari", "/Applications/", 0.061), ("Music", "/System/Applications/", 0.022), ("Mail", "/System/Applications/", 0.012), ("Notes", "/System/Applications/", 0.004)]),
                 .memory: list([("Safari", "/Applications/", 1.62e9), ("Photos", "/System/Applications/", 0.94e9), ("Mail", "/System/Applications/", 0.41e9), ("Music", "/System/Applications/", 0.33e9), ("Maps", "/System/Applications/", 0.21e9)]),
                 .network: list([("Music", "/System/Applications/", 1_310_000), ("Safari", "/Applications/", 420_000), ("Mail", "/System/Applications/", 86_000), ("Maps", "/System/Applications/", 21_000), ("Photos", "/System/Applications/", 4_000)])]
        for (k, apps) in fakes { using(k).isFake = true; using(k).apps = apps; using(k).isMeasured = true }
    }
}
