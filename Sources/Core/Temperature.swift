import Foundation
import IOKit

/// The Mac's own sensor controller. Only ever reads, which needs no permission.
private final class SensorController: @unchecked Sendable {
    private var connection: io_connect_t = 0
    private(set) var processor: [UInt32] = []
    private(set) var graphics: [UInt32] = []

    init?() {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSMC"))
        guard service != 0 else { return nil }
        defer { IOObjectRelease(service) }
        guard IOServiceOpen(service, mach_task_self_, 0, &connection) == kIOReturnSuccess else { return nil }
        findSensors()
    }

    deinit { IOServiceClose(connection) }

    /// One request and its answer are the same 80 bytes: the key at 0, its size at 28 and type at 32, the command at 42, an index at 44 and the value from 48.
    private func call(_ request: [UInt8]) -> [UInt8]? {
        var answer = [UInt8](repeating: 0, count: 80), size = 80
        return IOConnectCallStructMethod(connection, 2, request, 80, &answer, &size) == kIOReturnSuccess && answer[40] == 0 ? answer : nil
    }
    private static func put(_ v: UInt32, in b: inout [UInt8], at i: Int) { withUnsafeBytes(of: v) { for (k, x) in $0.enumerated() { b[i + k] = x } } }
    private static func get(_ b: [UInt8], at i: Int) -> UInt32 { b.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: i, as: UInt32.self) } }
    private static func code(_ s: String) -> UInt32 { s.utf8.reduce(0) { $0 << 8 | UInt32($1) } }

    private func value(_ key: UInt32) -> (type: UInt32, bytes: [UInt8])? {
        var r = [UInt8](repeating: 0, count: 80)
        Self.put(key, in: &r, at: 0)
        r[42] = 9
        guard let info = call(r) else { return nil }
        return bytes(key, size: Self.get(info, at: 28)).map { (Self.get(info, at: 32), $0) }
    }

    private func bytes(_ key: UInt32, size: UInt32) -> [UInt8]? {
        var r = [UInt8](repeating: 0, count: 80)
        Self.put(key, in: &r, at: 0)
        Self.put(size, in: &r, at: 28)
        r[42] = 5
        return call(r).map { Array($0[48..<48 + Int(min(size, 32))]) }
    }

    /// Names differ between chips, but processor sensors start with Tp or Te and graphics ones with Tg on all of Apple's.
    private func findSensors() {
        guard let count = value(Self.code("#KEY"))?.bytes.reduce(0, { $0 << 8 | Int($1) }), count < 20_000 else { return }
        for i in 0..<count {
            var r = [UInt8](repeating: 0, count: 80)
            r[42] = 8
            Self.put(UInt32(i), in: &r, at: 44)
            guard let answer = call(r) else { continue }
            let key = Self.get(answer, at: 0), start = key >> 16
            let isProcessor = start == Self.code("Tp") || start == Self.code("Te"), isGraphics = start == Self.code("Tg")
            guard isProcessor || isGraphics, let v = value(key), v.type == Self.code("flt ") else { continue }
            if isProcessor { processor.append(key) } else { graphics.append(key) }
        }
    }

    func average(_ keys: [UInt32]) -> Double? {
        let read = keys.compactMap { bytes($0, size: 4) }.map { Double($0.withUnsafeBytes { $0.loadUnaligned(as: Float.self) }) }
        // A part of the chip that's asleep reports zero or nonsense.
        let real = read.filter { $0 > 10 && $0 < 125 }
        return real.isEmpty ? nil : real.reduce(0, +) / Double(real.count)
    }
}

/// How warm the processor and graphics are, read only while something shows it.
@MainActor @Observable
final class Temperature {
    static let shared = Temperature()
    private(set) var processor: Double?
    private(set) var graphics: Double?
    /// The processor's, every five seconds for five minutes.
    private(set) var history: [Double] = []

    @ObservationIgnored private var wanted: Set<String> = []
    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private let queue = DispatchQueue(label: "sill.temperature", qos: .userInitiated)
    /// Not a background queue: a busy Mac would starve it, and that's when the temperature matters. Only touched on the queue. Finding the sensors takes a third of a second, so it happens once.
    @ObservationIgnored nonisolated(unsafe) private var controller: SensorController?

    func want(_ who: String) {
        guard !isFake else { return }
        wanted.insert(who)
        guard timer == nil else { return }
        read()
        let t = Timer(timeInterval: 5, repeats: true) { _ in MainActor.assumeIsolated { Temperature.shared.read() } }
        t.tolerance = 1
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    func drop(_ who: String) {
        wanted.remove(who)
        guard wanted.isEmpty else { return }
        timer?.invalidate()
        timer = nil
    }

    private func read() {
        queue.async { [self] in
            if controller == nil { controller = SensorController() }
            guard let c = controller else { return }
            let p = c.average(c.processor), g = c.average(c.graphics)
            DispatchQueue.main.async { MainActor.assumeIsolated { self.processor = p; self.graphics = g; if let p { self.history = Array((self.history + [p]).suffix(60)) } } }
        }
    }

    @ObservationIgnored private var isFake = false
    func fake() { isFake = true; processor = 58; graphics = 51; history = (0..<60).map { 55 + 6 * sin(Double($0) / 7) } }

    static func text(_ t: Double?) -> String { t.map { "\(Int($0.rounded()))°" } ?? "–" }
}
