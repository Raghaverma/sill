import Foundation

struct UsageTotals: Codable, Equatable {
    /// Tokens the model wrote.
    var written = 0
    /// Tokens it was given to read, most of them from its cache.
    var read = 0
    var replies = 0

    static func += (a: inout Self, b: Self) { a.written += b.written; a.read += b.read; a.replies += b.replies }
}

/// Gets the counts out of Claude Code's logs. It takes each reply's time, model and token numbers, and never keeps a prompt or an answer.
enum UsageLog {
    struct Reply: Equatable { var id: UInt64; var date: Date; var model: String; var totals: UsageTotals }

    private struct Line: Decodable {
        struct Usage: Decodable { var input_tokens, output_tokens, cache_creation_input_tokens, cache_read_input_tokens: Int? }
        struct Message: Decodable { var id, model: String?; var usage: Usage? }
        var type, timestamp, requestId: String?
        var isApiErrorMessage: Bool?
        var message: Message?
    }

    private static let mark = Array("\"usage\":{".utf8), kind = Array("\"type\":\"assistant\"".utf8)

    /// Finds the replies in a piece of a log. `consumed` ends at the last whole line, because the rest is still being written.
    static func replies(in data: Data) -> (replies: [Reply], consumed: Int) {
        var out: [Reply] = []
        var end = data.count
        let decoder = JSONDecoder()
        data.withUnsafeBytes { raw in
            guard let base = raw.baseAddress else { return }
            while end > 0, raw[end - 1] != 10 { end -= 1 }
            var at = 0
            var lastRequest: [UInt8] = [], lastUsage: UnsafeRawBufferPointer?
            // Jumps from one "usage" to the next, so the long lines between them are never looked at.
            while at < end, let hit = memmem(base + at, end - at, mark, mark.count) {
                let found = base.distance(to: UnsafeRawPointer(hit))
                var start = found
                while start > at, raw[start - 1] != 10 { start -= 1 }
                let stop = memchr(base + found, 10, end - found).map { base.distance(to: UnsafeRawPointer($0)) } ?? end
                at = stop + 1
                // One reply is logged once for each of its parts, one after the other and with the same numbers. Two lines in three are such
                // repeats, so skip them before the slow step: the same figures, for the same request.
                let usage = UnsafeRawBufferPointer(rebasing: raw[found..<min(found + 160, stop)])
                if let lastUsage, !lastRequest.isEmpty, usage.elementsEqual(lastUsage), memmem(base + start, stop - start, lastRequest, lastRequest.count) != nil { continue }
                guard memmem(base + start, stop - start, kind, kind.count) != nil else { continue }
                let bytes = Data(bytesNoCopy: UnsafeMutableRawPointer(mutating: base + start), count: stop - start, deallocator: .none)
                guard let l = try? decoder.decode(Line.self, from: bytes), l.type == "assistant", l.isApiErrorMessage != true, let u = l.message?.usage,
                      let model = l.message?.model, !model.hasPrefix("<"), let time = l.timestamp, let date = date(time) else { continue }
                lastRequest = Array((l.requestId ?? "").utf8)
                lastUsage = usage
                let id = hash((l.message?.id ?? time) + "|" + (l.requestId ?? ""))
                let read = (u.input_tokens ?? 0) + (u.cache_creation_input_tokens ?? 0) + (u.cache_read_input_tokens ?? 0)
                // A part logged before the reply was finished has lower numbers.
                if let last = out.last, last.id == id {
                    out[out.count - 1].totals.written = max(last.totals.written, u.output_tokens ?? 0)
                    out[out.count - 1].totals.read = max(last.totals.read, read)
                } else {
                    out.append(Reply(id: id, date: date, model: model, totals: .init(written: u.output_tokens ?? 0, read: read, replies: 1)))
                }
            }
        }
        return (out, end)
    }

    /// The same for a text on every launch, unlike Swift's own hashing.
    static func hash(_ s: String) -> UInt64 { s.utf8.reduce(0xcbf2_9ce4_8422_2325) { ($0 ^ UInt64($1)) &* 0x0000_0100_0000_01b3 } }

    nonisolated(unsafe) private static let precise: ISO8601DateFormatter = { let f = ISO8601DateFormatter(); f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]; return f }()
    nonisolated(unsafe) private static let plain = ISO8601DateFormatter()
    static func date(_ s: String) -> Date? { precise.date(from: s) ?? plain.date(from: s) }

    /// claude-opus-5-6 is Opus 5.6, and claude-3-5-sonnet-20241022 is Sonnet 3.5.
    static func name(of model: String) -> String {
        var words: [String] = [], numbers: [String] = []
        for part in model.prefix(while: { $0 != "[" }).split(whereSeparator: { $0 == "-" || $0 == "@" }).map(String.init) {
            if Int(part) != nil { if part.count < 8 { numbers.append(part) } }
            else if !part.contains("claude"), !part.hasPrefix("v1") { words.append(part.capitalized) }
        }
        guard !words.isEmpty else { return model }
        if !numbers.isEmpty { words.append(numbers.joined(separator: ".")) }
        return words.joined(separator: " ")
    }
}

struct UsageSummary: Equatable {
    struct Day: Equatable, Identifiable { var date: Date; var totals = UsageTotals(); var id: Date { date } }
    struct Model: Equatable, Identifiable { var name: String; var totals: UsageTotals; var id: String { name } }
    /// Seven days, oldest first and today last.
    var days: [Day] = []
    /// The same seven days by model, the one that wrote most first.
    var models: [Model] = []
    var lastReply: Date?
}

/// What's kept between launches, so a gigabyte of logs is read once and not every morning: how far each log was read,
/// which replies are counted, and sums for each quarter of an hour. Quarters, because some places are 30 or 45 minutes off the hour.
struct UsageStore: Codable {
    static let days = 8
    var offsets: [String: Int] = [:]
    var counted: [Int: Set<UInt64>] = [:]
    var sums: [Int: [String: UsageTotals]] = [:]
    var lastReply: Date?

    mutating func add(_ replies: [UsageLog.Reply], now: Date) {
        let oldest = now.addingTimeInterval(-Double(Self.days) * 86400)
        for r in replies where r.date > oldest {
            // A resumed conversation can copy earlier replies into a new log.
            guard counted[Int(r.date.timeIntervalSince1970 / 86400), default: []].insert(r.id).inserted else { continue }
            sums[Int(r.date.timeIntervalSince1970 / 900), default: [:]][r.model, default: .init()] += r.totals
            lastReply = max(lastReply ?? r.date, r.date)
        }
    }

    mutating func forgetOld(now: Date) {
        let oldest = now.timeIntervalSince1970 - Double(Self.days) * 86400
        counted = counted.filter { Double($0.key + 1) * 86400 > oldest }
        sums = sums.filter { Double($0.key) * 900 > oldest }
    }

    func summary(now: Date, calendar: Calendar) -> UsageSummary {
        let today = calendar.startOfDay(for: now)
        var days = (0..<7).reversed().map { UsageSummary.Day(date: calendar.date(byAdding: .day, value: -$0, to: today)!) }
        var models: [String: UsageTotals] = [:]
        for (quarter, byModel) in sums {
            let date = Date(timeIntervalSince1970: Double(quarter) * 900)
            guard let i = days.lastIndex(where: { $0.date <= date }) else { continue }
            for (model, totals) in byModel {
                days[i].totals += totals
                models[UsageLog.name(of: model), default: .init()] += totals
            }
        }
        return UsageSummary(days: days, models: models.map { .init(name: $0.key, totals: $0.value) }.sorted { ($0.totals.written, $1.name) > ($1.totals.written, $0.name) }, lastReply: lastReply)
    }
}

/// Reads what was added to the logs since last time. Use it from one thread, and not the main one.
final class UsageReader: @unchecked Sendable {
    private let root: URL
    private let file: String
    private var store: UsageStore
    private var saved = Date.distantPast

    init(root: URL, keptIn file: String) {
        self.root = root
        self.file = file
        store = Disk.load(UsageStore.self, from: file) ?? .init()
    }

    func update(now: Date = Date(), calendar: Calendar = .current) -> UsageSummary {
        let oldest = now.addingTimeInterval(-Double(UsageStore.days) * 86400)
        let keys: Set<URLResourceKey> = [.contentModificationDateKey, .fileSizeKey]
        var offsets: [String: Int] = [:], changed = false
        let files = FileManager.default.enumerator(at: root, includingPropertiesForKeys: Array(keys), options: .skipsHiddenFiles)
        while let url = files?.nextObject() as? URL {
            guard url.pathExtension == "jsonl", let v = try? url.resourceValues(forKeys: keys), let size = v.fileSize, (v.contentModificationDate ?? .distantPast) > oldest else { continue }
            // The logs' names say which projects the user works on, so only a hash is kept.
            let key = String(UsageLog.hash(url.path), radix: 36)
            var at = store.offsets[key] ?? 0
            if at > size { at = 0 }
            if size > at { at = read(url, from: at, now: now); changed = true }
            offsets[key] = at
        }
        store.offsets = offsets
        store.forgetOld(now: now)
        if changed, now.timeIntervalSince(saved) > 600 { save(now: now) }
        return store.summary(now: now, calendar: calendar)
    }

    func save(now: Date = Date()) { saved = now; Disk.save(store, to: file) }

    private func read(_ url: URL, from start: Int, now: Date) -> Int {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return start }
        defer { try? handle.close() }
        // These are big and read once, so don't push everything else out of memory for them.
        _ = fcntl(handle.fileDescriptor, F_NOCACHE, 1)
        guard (try? handle.seek(toOffset: UInt64(start))) != nil else { return start }
        var done = start, rest = Data(), more = true
        while more {
            autoreleasepool {
                guard let chunk = try? handle.read(upToCount: 4 << 20), !chunk.isEmpty else { more = false; return }
                rest.append(chunk)
                let (replies, used) = UsageLog.replies(in: rest)
                store.add(replies, now: now)
                rest = Data(rest.dropFirst(used))
                done += used
            }
        }
        return done
    }
}

struct UsageLimit: Equatable, Identifiable {
    var id: String
    var name: String
    var used: Double
    var resets: Date?
    var isNearlyUsedUp: Bool { used >= 0.9 }
    /// The window this figure belongs to has ended, so it says nothing about now.
    func hasEnded(at now: Date) -> Bool { resets.map { $0 <= now } ?? false }

    /// The limits Claude Code saved the last time it asked for them, and when that was. Nothing else in its file is looked at.
    static func parse(_ data: Data) -> (limits: [UsageLimit], asOf: Date)? {
        guard let all = try? JSONSerialization.jsonObject(with: data) as? [String: Any], let saved = all["cachedUsageUtilization"] as? [String: Any],
              let at = saved["fetchedAtMs"] as? Double, let u = saved["utilization"] as? [String: Any] else { return nil }
        func limit(_ id: String, _ name: String, _ percent: Any?, _ resets: Any?) -> UsageLimit? {
            (percent as? Double).map { .init(id: id, name: name, used: $0 / 100, resets: (resets as? String).flatMap(UsageLog.date)) }
        }
        var out = (u["limits"] as? [[String: Any]] ?? []).compactMap { l -> UsageLimit? in
            guard let kind = l["kind"] as? String else { return nil }
            let model = ((l["scope"] as? [String: Any])?["model"] as? [String: Any])?["display_name"] as? String
            let name = switch kind {
            case "session": "5-hour limit"
            case "weekly_all": "Weekly limit"
            case "weekly_scoped": "Weekly limit, \(model ?? "one model")"
            default: kind.replacingOccurrences(of: "_", with: " ").capitalized
            }
            return limit(kind + (model ?? ""), name, l["percent"], l["resets_at"])
        }
        if out.isEmpty {
            out = [("five_hour", "5-hour limit"), ("seven_day", "Weekly limit")].compactMap { key, name in
                (u[key] as? [String: Any]).flatMap { limit(key, name, $0["utilization"], $0["resets_at"]) }
            }
        }
        return (out, Date(timeIntervalSince1970: at / 1000))
    }
}

/// How much of Claude Code is used up, from what it keeps on this Mac.
@MainActor @Observable
final class AIUsage {
    static let shared = AIUsage()

    private(set) var summary: UsageSummary?
    private(set) var limits: [UsageLimit] = []
    private(set) var asOf: Date?
    private(set) var isAsking = false
    private(set) var problem: String?

    @ObservationIgnored private var wanted: Set<String> = []
    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var isReading = false
    @ObservationIgnored private var isWatched = false
    @ObservationIgnored private var lastAsked = Date.distantPast
    @ObservationIgnored private var isFake = false
    @ObservationIgnored private let queue = DispatchQueue(label: "sill.ai-usage")
    @ObservationIgnored nonisolated(unsafe) private var reader: UsageReader?

    nonisolated private static let home = FileManager.default.homeDirectoryForCurrentUser
    nonisolated private static let logs = home.appendingPathComponent(".claude/projects")

    static var tool: String? {
        [home.appendingPathComponent(".local/bin/claude").path, home.appendingPathComponent(".claude/local/claude").path, "/opt/homebrew/bin/claude", "/usr/local/bin/claude"]
            .first(where: FileManager.default.isExecutableFile)
    }
    var isHere: Bool { isFake || Self.tool != nil || FileManager.default.fileExists(atPath: Self.logs.path) }

    /// For tests.
    var isReadingLogs: Bool { isReading }

    /// The limit closest to running out, which is the one that will stop you.
    var tightest: UsageLimit? { limits.filter { !$0.hasEnded(at: Date()) }.max { $0.used < $1.used } }

    func want(_ who: String) {
        wanted.insert(who)
        guard timer == nil else { return }
        read()
        let t = Timer(timeInterval: 30, repeats: true) { _ in MainActor.assumeIsolated { AIUsage.shared.read() } }
        t.tolerance = 5
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    func drop(_ who: String) {
        wanted.remove(who)
        guard wanted.isEmpty, let t = timer else { return }
        t.invalidate()
        timer = nil
        queue.async { self.reader?.save() }
    }

    /// Someone opened the figures, so make sure they're worth looking at.
    func looked() { isWatched = true; read() }

    private func read() {
        guard !isFake else { return }
        readLimits()
        guard !isReading else { return }
        isReading = true
        // The first time there can be a gigabyte to go through. Hurry if someone is waiting for it, and stay out of the way otherwise.
        queue.async(qos: isWatched ? .userInitiated : .utility, flags: .enforceQoS) { [self] in
            if reader == nil { reader = UsageReader(root: Self.logs, keptIn: "ai-usage.json") }
            let new = reader?.update()
            DispatchQueue.main.async { MainActor.assumeIsolated {
                self.isReading = false
                if new != self.summary { self.summary = new }
            } }
        }
    }

    /// One small file, so the limits never wait for the logs.
    private func readLimits() {
        DispatchQueue.global(qos: .userInitiated).async {
            let saved = (try? Data(contentsOf: Self.home.appendingPathComponent(".claude.json"))).flatMap(UsageLimit.parse)
            DispatchQueue.main.async { MainActor.assumeIsolated { AIUsage.shared.apply(saved) } }
        }
    }

    private func apply(_ saved: (limits: [UsageLimit], asOf: Date)?) {
        if let saved {
            if saved.limits != limits { limits = saved.limits }
            if saved.asOf != asOf { asOf = saved.asOf }
        }
        // While it's only a figure in the menu bar or the Dock, ask less often, and only if Claude Code was used since.
        let usedSince = (summary?.lastReply ?? .distantPast) > (asOf ?? .distantPast)
        if isWatched ? isStale(after: 600) : (!wanted.isDisjoint(with: ["menubar", "dock"]) && usedSince && isStale(after: 1200)) { ask() }
        isWatched = false
    }

    private func isStale(after seconds: Double) -> Bool {
        let now = Date()
        guard Prefs.shared.general.freshLimits, Self.tool != nil, now.timeIntervalSince(lastAsked) > seconds else { return false }
        guard let asOf else { return true }
        return now.timeIntervalSince(asOf) > seconds || limits.contains { $0.hasEnded(at: now) }
    }

    /// Runs `claude -p /usage`, the user's own tool with its own sign-in. It answers without a model, so it uses no tokens,
    /// and saves fresh limits where Sill reads them. Without the user's hooks, plugins and servers it takes about ten seconds.
    func ask() {
        guard !isAsking, !isFake else { return }
        guard let tool = Self.tool else { problem = "Sill can’t find the claude tool on this Mac."; return }
        isAsking = true
        lastAsked = Date()
        Task {
            let answer = await Shell.run(tool, ["-p", "/usage", "--output-format", "json", "--no-session-persistence", "--strict-mcp-config", "--setting-sources", "", "--max-budget-usd", "0.01"], in: Disk.folder, timeout: 45)
            isAsking = false
            problem = answer == nil ? "Claude Code didn’t answer. Open it, check you’re signed in, then try again." : nil
            readLimits()
        }
    }

    func fake() {
        isFake = true
        let now = Date(), today = Calendar.current.startOfDay(for: now)
        limits = [.init(id: "a", name: "5-hour limit", used: 0.38, resets: now.addingTimeInterval(6200)), .init(id: "b", name: "Weekly limit", used: 0.74, resets: now.addingTimeInterval(150_000)),
                  .init(id: "c", name: "Weekly limit, Fable", used: 0.25, resets: now.addingTimeInterval(150_000))]
        asOf = now.addingTimeInterval(-240)
        let written = [1_420_000, 2_310_000, 640_000, 210_000, 2_950_000, 3_480_000, 2_134_000]
        summary = UsageSummary(days: written.enumerated().map { i, w in .init(date: Calendar.current.date(byAdding: .day, value: i - 6, to: today)!, totals: .init(written: w, read: w * 190, replies: w / 1700)) },
                               models: [.init(name: "Opus 5.6", totals: .init(written: 9_840_000)), .init(name: "Fable 5.2", totals: .init(written: 2_310_000)), .init(name: "Sonnet 5.6", totals: .init(written: 760_000)),
                                        .init(name: "Haiku 5.5", totals: .init(written: 234_000))], lastReply: now)
    }

    /// Shows a case that's hard to reach in a preview.
    func fake(limits new: [UsageLimit], asOf time: Date) { isFake = true; limits = new; asOf = time }
}
