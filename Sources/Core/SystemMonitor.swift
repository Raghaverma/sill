import AppKit
import IOKit
import IOKit.ps

/// Where the memory in use has gone, the way Activity Monitor splits it.
struct MemoryParts: Equatable {
    var app: UInt64 = 0
    var wired: UInt64 = 0
    var compressed: UInt64 = 0
    /// Files kept around in case they're needed again. It counts as free, because macOS gives it up at once.
    var cached: UInt64 = 0
    var used: UInt64 { app + wired + compressed }
}

/// How hard macOS is working to find memory. A full Mac can be fine; a pressed one is slow.
enum MemoryPressure: Int { case normal = 1, high = 2, critical = 4 }

struct BatteryState: Equatable {
    var level = 100
    var charging = false
    var pluggedIn = false
    var minutesLeft: Int?
}

/// Reads the processor, memory, disk, network and battery, and only while something on screen asks for them.
@MainActor @Observable
final class SystemMonitor {
    static let shared = SystemMonitor()

    private(set) var cpu = 0.0
    private(set) var cores: [Double] = []
    private(set) var cpuHistory = [Double](repeating: 0, count: 60)
    private(set) var cpuSystem = 0.0
    private(set) var memoryParts = MemoryParts()
    var memoryUsed: UInt64 { memoryParts.used }
    private(set) var pressure = MemoryPressure.normal
    private(set) var swapUsed: UInt64 = 0
    private(set) var memoryHistory = [Double](repeating: 0, count: 60)
    let memoryTotal = ProcessInfo.processInfo.physicalMemory
    private(set) var diskFree: Int64 = 0
    private(set) var diskTotal: Int64 = 1
    private(set) var down = 0.0
    private(set) var up = 0.0
    private(set) var downHistory = [Double](repeating: 0, count: 60)
    private(set) var upHistory = [Double](repeating: 0, count: 60)
    /// Everything since the Mac started.
    private(set) var received: UInt64 = 0
    private(set) var sent: UInt64 = 0
    private(set) var diskRead = 0.0
    private(set) var diskWrite = 0.0
    private(set) var diskReadHistory = [Double](repeating: 0, count: 60)
    private(set) var diskWriteHistory = [Double](repeating: 0, count: 60)
    private(set) var battery: BatteryState?

    var memory: Double { Double(memoryUsed) / Double(memoryTotal) }
    var diskUsed: Double { 1 - Double(diskFree) / Double(max(diskTotal, 1)) }

    @ObservationIgnored private var wanted: Set<String> = []
    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var lastTicks: [[UInt32]] = []
    @ObservationIgnored private var lastNet: (in: UInt64, out: UInt64, at: Date)?
    @ObservationIgnored private var lastDisk: (read: UInt64, written: UInt64, at: Date)?
    @ObservationIgnored private var lastSlow = Date.distantPast
    @ObservationIgnored private var asleep = false
    @ObservationIgnored var onPower: ((BatteryState) -> Void)?

    private init() {
        battery = Self.readBattery()
        let source = IOPSNotificationCreateRunLoopSource({ _ in
            MainActor.assumeIsolated { SystemMonitor.shared.powerChanged() }
        }, nil)
        if let source { CFRunLoopAddSource(CFRunLoopGetMain(), source.takeRetainedValue(), .commonModes) }
        let center = NSWorkspace.shared.notificationCenter
        center.addObserver(forName: NSWorkspace.screensDidSleepNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { SystemMonitor.shared.asleep = true; SystemMonitor.shared.update() }
        }
        center.addObserver(forName: NSWorkspace.screensDidWakeNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { SystemMonitor.shared.asleep = false; SystemMonitor.shared.update() }
        }
    }

    func want(_ who: String) { if !isFake { wanted.insert(who); update() } }
    func drop(_ who: String) { wanted.remove(who); update() }

    private func update() {
        let run = !wanted.isEmpty && !asleep
        if run, timer == nil {
            lastTicks = []; lastNet = nil; lastDisk = nil
            sample()
            let t = Timer(timeInterval: 2, repeats: true) { _ in MainActor.assumeIsolated { SystemMonitor.shared.sample() } }
            t.tolerance = 0.3
            RunLoop.main.add(t, forMode: .common)
            timer = t
        } else if !run {
            timer?.invalidate()
            timer = nil
        }
    }

    private func powerChanged() {
        guard !isFake else { return }
        let new = Self.readBattery()
        let old = battery
        battery = new
        if let new, new.pluggedIn != old?.pluggedIn { onPower?(new) }
    }

    private func sample() {
        readCPU()
        memoryParts = Self.readMemory()
        memoryHistory.removeFirst(); memoryHistory.append(memory)
        pressure = Kernel.number("kern.memorystatus_vm_pressure_level").flatMap(MemoryPressure.init) ?? .normal
        swapUsed = Kernel.swapUsed
        readNetwork()
        if wanted.contains("disk-card") { readDisk() } else { lastDisk = nil }
        if Date().timeIntervalSince(lastSlow) > 30 {
            lastSlow = Date()
            let keys: Set<URLResourceKey> = [.volumeAvailableCapacityForImportantUsageKey, .volumeTotalCapacityKey]
            if let v = try? URL(fileURLWithPath: "/System/Volumes/Data").resourceValues(forKeys: keys) {
                diskFree = v.volumeAvailableCapacityForImportantUsage ?? 0
                diskTotal = Int64(v.volumeTotalCapacity ?? 1)
            }
        }
    }

    private func readCPU() {
        var count: natural_t = 0
        var info: processor_info_array_t?
        var infoCount: mach_msg_type_number_t = 0
        guard host_processor_info(mach_host_self(), PROCESSOR_CPU_LOAD_INFO, &count, &info, &infoCount) == KERN_SUCCESS, let info else { return }
        defer { vm_deallocate(mach_task_self_, vm_address_t(bitPattern: info), vm_size_t(Int(infoCount) * MemoryLayout<integer_t>.stride)) }
        let states = Int(CPU_STATE_MAX)
        let ticks = (0..<Int(count)).map { c in (0..<states).map { UInt32(bitPattern: info[c * states + $0]) } }
        defer { lastTicks = ticks }
        guard lastTicks.count == ticks.count else { return }
        var busyAll = 0.0, totalAll = 0.0, systemAll = 0.0
        cores = zip(ticks, lastTicks).map { new, old in
            let d = zip(new, old).map { Double($0 &- $1) }
            let total = d.reduce(0, +)
            let busy = total - d[Int(CPU_STATE_IDLE)]
            busyAll += busy; totalAll += total; systemAll += d[Int(CPU_STATE_SYSTEM)]
            return total > 0 ? busy / total : 0
        }
        cpu = totalAll > 0 ? busyAll / totalAll : 0
        cpuSystem = totalAll > 0 ? systemAll / totalAll : 0
        cpuHistory.removeFirst(); cpuHistory.append(cpu)
    }

    /// App memory, wired and compressed: the same sum Activity Monitor calls Memory Used.
    private static func readMemory() -> MemoryParts {
        var stats = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64>.stride / MemoryLayout<integer_t>.stride)
        let ok = withUnsafeMutablePointer(to: &stats) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &count) }
        }
        guard ok == KERN_SUCCESS else { return .init() }
        let page = UInt64(getpagesize()), purgeable = min(UInt64(stats.purgeable_count), UInt64(stats.internal_page_count))
        return MemoryParts(app: (UInt64(stats.internal_page_count) - purgeable) * page, wired: UInt64(stats.wire_count) * page, compressed: UInt64(stats.compressor_page_count) * page,
                           cached: (UInt64(stats.external_page_count) + purgeable) * page)
    }

    private func readDisk() {
        guard let new = DiskActivity.bytes() else { return }
        let now = Date()
        if let last = lastDisk {
            let t = max(now.timeIntervalSince(last.at), 0.1)
            diskRead = new.read >= last.read ? Double(new.read - last.read) / t : 0
            diskWrite = new.written >= last.written ? Double(new.written - last.written) / t : 0
            diskReadHistory.removeFirst(); diskReadHistory.append(diskRead)
            diskWriteHistory.removeFirst(); diskWriteHistory.append(diskWrite)
        }
        lastDisk = (new.read, new.written, now)
    }

    private func readNetwork() {
        var mib: [Int32] = [CTL_NET, PF_ROUTE, 0, 0, NET_RT_IFLIST2, 0]
        var length = 0
        guard sysctl(&mib, 6, nil, &length, nil, 0) == 0, length > 0 else { return }
        var buffer = [UInt8](repeating: 0, count: length)
        guard sysctl(&mib, 6, &buffer, &length, nil, 0) == 0 else { return }
        var bytesIn: UInt64 = 0, bytesOut: UInt64 = 0
        buffer.withUnsafeBytes { raw in
            var offset = 0
            while offset + MemoryLayout<if_msghdr>.size <= length {
                let head = raw.loadUnaligned(fromByteOffset: offset, as: if_msghdr.self)
                guard head.ifm_msglen > 0 else { break }
                if Int32(head.ifm_type) == RTM_IFINFO2, offset + MemoryLayout<if_msghdr2>.size <= length {
                    let m = raw.loadUnaligned(fromByteOffset: offset, as: if_msghdr2.self)
                    var name = [CChar](repeating: 0, count: Int(IF_NAMESIZE))
                    // Real interfaces only, so a VPN's traffic isn't counted twice.
                    if if_indextoname(UInt32(m.ifm_index), &name) != nil, String(cString: name).hasPrefix("en") {
                        bytesIn += m.ifm_data.ifi_ibytes
                        bytesOut += m.ifm_data.ifi_obytes
                    }
                }
                offset += Int(head.ifm_msglen)
            }
        }
        let now = Date()
        if let last = lastNet {
            let t = max(now.timeIntervalSince(last.at), 0.1)
            down = bytesIn >= last.in ? Double(bytesIn - last.in) / t : 0
            up = bytesOut >= last.out ? Double(bytesOut - last.out) / t : 0
            downHistory.removeFirst(); downHistory.append(down)
            upHistory.removeFirst(); upHistory.append(up)
        }
        lastNet = (bytesIn, bytesOut, now)
        received = bytesIn
        sent = bytesOut
    }

    private static func readBattery() -> BatteryState? {
        guard !ThisMac.actsAsDesktop else { return nil }
        guard let blob = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(blob)?.takeRetainedValue() as? [CFTypeRef] else { return nil }
        for source in list {
            guard let d = IOPSGetPowerSourceDescription(blob, source)?.takeUnretainedValue() as? [String: Any],
                  d[kIOPSTypeKey] as? String == kIOPSInternalBatteryType else { continue }
            let charging = d[kIOPSIsChargingKey] as? Bool ?? false
            let minutes = d[charging ? kIOPSTimeToFullChargeKey : kIOPSTimeToEmptyKey] as? Int
            return BatteryState(level: d[kIOPSCurrentCapacityKey] as? Int ?? 0, charging: charging,
                                pluggedIn: d[kIOPSPowerSourceStateKey] as? String == kIOPSACPowerValue,
                                minutesLeft: (minutes ?? 0) > 0 ? minutes : nil)
        }
        return nil
    }

    private static func wave(_ middle: Double, _ height: Double, _ stretch: Double) -> [Double] {
        (0..<60).map { (i: Int) -> Double in
            let x = Double(i) / stretch
            return middle + height * (0.7 * sin(x) + 0.3 * sin(x * 2.9))
        }
    }

    @ObservationIgnored private var isFake = false
    /// Showing made-up figures, so cards shouldn't mix in real ones.
    var isPreview: Bool { isFake }
    /// Who's keeping it running, for tests.
    var readers: Set<String> { wanted }

    /// Fixed figures for previews.
    func fake() {
        isFake = true
        cpu = 0.23; cores = [0.52, 0.41, 0.33, 0.27, 0.12, 0.08, 0.05, 0.03]
        cpuHistory = Self.wave(0.22, 0.14, 5)
        cpuSystem = 0.07
        let gb = Double(memoryTotal) / 8
        memoryParts = MemoryParts(app: UInt64(gb * 2.6), wired: UInt64(gb * 1.7), compressed: UInt64(gb * 1.4), cached: UInt64(gb * 1.5))
        swapUsed = 1_200_000_000
        received = 41_300_000_000; sent = 6_800_000_000
        diskRead = 18_400_000; diskWrite = 6_200_000
        upHistory = Self.wave(150_000, 90_000, 6); diskReadHistory = Self.wave(14_000_000, 11_000_000, 5); diskWriteHistory = Self.wave(6_000_000, 4_000_000, 8)
        memoryHistory = Self.wave(0.66, 0.05, 14)
        diskFree = 48_200_000_000; diskTotal = 245_000_000_000
        down = 1_840_000; up = 212_000
        downHistory = Self.wave(1_300_000, 800_000, 4)
        battery = BatteryState(level: 84, charging: false, pluggedIn: false, minutesLeft: 372)
    }
}

enum Figure {
    static func bytes(_ n: Int64) -> String { ByteCountFormatter.string(fromByteCount: n, countStyle: .file) }
    static func gigabytes(_ n: UInt64) -> String { String(format: "%.1f GB", Double(n) / 1_073_741_824) }
    static func speed(_ n: Double) -> String {
        switch n {
        case ..<1_000: "0 KB/s"
        case ..<1_000_000: String(format: "%.0f KB/s", n / 1_000)
        default: String(format: "%.1f MB/s", n / 1_000_000)
        }
    }
    /// 1,284, then 12.9K, 4.2M and 1.6B.
    static func compact(_ n: Int) -> String {
        func short(_ v: Double, _ unit: String) -> String { (v < 99.95 ? String(format: "%.1f", v) : String(format: "%.0f", v)).replacingOccurrences(of: ".0", with: "") + unit }
        return switch n {
        case ..<10_000: n.formatted()
        case ..<999_500: short(Double(n) / 1e3, "K")
        case ..<999_500_000: short(Double(n) / 1e6, "M")
        default: short(Double(n) / 1e9, "B")
        }
    }
    /// 5.6 GB, 48 GB, 1.2 TB.
    static func shortSize(_ n: Int64) -> String {
        let gb = Double(n) / 1e9
        return gb < 9.95 ? String(format: "%.1f GB", gb) : gb < 999.5 ? String(format: "%.0f GB", gb) : String(format: "%.1f TB", gb / 1000)
    }
    /// Short enough to stack in the menu bar: 0K, 212K, 1.8M.
    static func shortSpeed(_ n: Double) -> String {
        switch n {
        case ..<1_000: "0K"
        case ..<999_500: "\(Int((n / 1e3).rounded()))K"
        case ..<9_950_000: String(format: "%.1fM", n / 1e6)
        default: "\(Int((n / 1e6).rounded()))M"
        }
    }
    /// 1.6 GB or 412 MB, counted the way memory is sold.
    static func memory(_ n: UInt64) -> String {
        let mb = Double(n) / 1_048_576
        return mb < 1000 ? String(format: "%.0f MB", mb) : String(format: "%.1f GB", mb / 1024).replacingOccurrences(of: ".0 ", with: " ")
    }
    /// A part of the whole that's often small: 23%, 9.4%, 0.3%.
    static func share(_ n: Double) -> String { n < 0.0995 ? String(format: "%.1f%%", n * 100) : percent(n) }
    static func percent(_ n: Double) -> String { "\(Int((n * 100).rounded()))%" }
    static func minutes(_ m: Int) -> String { m >= 60 ? "\(m / 60) h \(m % 60) min" : "\(m) min" }
}
