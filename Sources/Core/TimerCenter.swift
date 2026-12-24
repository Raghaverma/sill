import AppKit

struct RunningTimer: Identifiable, Codable, Equatable {
    var id = UUID()
    var label: String
    var length: TimeInterval
    /// When it rings. Nil while paused.
    var ends: Date?
    /// What was left when it was paused.
    var left: TimeInterval

    func remaining(at now: Date) -> TimeInterval {
        guard let ends else { return left }
        return max(0, ends.timeIntervalSince(now))
    }
    var isPaused: Bool { ends == nil }
}

@MainActor @Observable
final class TimerCenter {
    static let shared = TimerCenter()

    private(set) var timers: [RunningTimer] { didSet { Disk.save(timers, to: "timers.json"); tickIfNeeded() } }
    private(set) var now = Date()
    @ObservationIgnored private var ticker: Timer?
    @ObservationIgnored var onRing: ((RunningTimer) -> Void)?

    private init() {
        timers = Disk.load([RunningTimer].self, from: "timers.json") ?? []
        tickIfNeeded()
    }

    /// The running timer that rings first, or a paused one when none is running.
    var next: RunningTimer? {
        timers.min { ($0.isPaused ? 1 : 0, $0.remaining(at: now)) < ($1.isPaused ? 1 : 0, $1.remaining(at: now)) }
    }

    func start(minutes: Double, label: String = "Timer") {
        let length = minutes * 60
        now = Date()
        timers.append(RunningTimer(label: label, length: length, ends: now.addingTimeInterval(length), left: length))
    }

    func toggle(_ id: UUID) {
        guard let i = timers.firstIndex(where: { $0.id == id }) else { return }
        now = Date()
        if timers[i].isPaused {
            timers[i].ends = now.addingTimeInterval(timers[i].left)
        } else {
            timers[i].left = timers[i].remaining(at: now)
            timers[i].ends = nil
        }
    }

    func cancel(_ id: UUID) { timers.removeAll { $0.id == id } }

    private func tickIfNeeded() {
        let running = timers.contains { !$0.isPaused }
        if running, ticker == nil {
            let t = Timer(timeInterval: 0.5, repeats: true) { _ in MainActor.assumeIsolated { TimerCenter.shared.tick() } }
            t.tolerance = 0.1
            RunLoop.main.add(t, forMode: .common)
            ticker = t
        } else if !running {
            ticker?.invalidate()
            ticker = nil
        }
    }

    private func tick() {
        now = Date()
        let done = timers.filter { !$0.isPaused && $0.remaining(at: now) <= 0 }
        guard !done.isEmpty else { return }
        timers.removeAll { t in done.contains { $0.id == t.id } }
        for t in done { onRing?(t) }
        NSSound(named: "Glass")?.play()
    }
}

extension TimeInterval {
    /// 4:59, or 1:02:03 once it reaches an hour.
    var clock: String {
        let s = Int(rounded(.up))
        return s >= 3600 ? String(format: "%d:%02d:%02d", s / 3600, s / 60 % 60, s % 60) : String(format: "%d:%02d", s / 60, s % 60)
    }
}
