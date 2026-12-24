import Foundation
import IOKit
import SystemConfiguration

/// Which way this Mac is online, and its address on that network. Never the network's name.
struct Connection: Equatable {
    var kind: String
    var address: String?

    static func now() -> Connection? {
        guard let global = SCDynamicStoreCopyValue(nil, "State:/Network/Global/IPv4" as CFString) as? [String: Any], let name = global["PrimaryInterface"] as? String else { return nil }
        let known = (SCNetworkInterfaceCopyAll() as? [SCNetworkInterface] ?? []).first { SCNetworkInterfaceGetBSDName($0) as String? == name }
        let kind = known.flatMap { SCNetworkInterfaceGetLocalizedDisplayName($0) as String? } ?? (name.hasPrefix("utun") || name.hasPrefix("ipsec") ? "VPN" : name)
        return Connection(kind: kind, address: address(of: name))
    }

    private static func address(of name: String) -> String? {
        var list: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&list) == 0 else { return nil }
        defer { freeifaddrs(list) }
        for i in sequence(first: list, next: { $0?.pointee.ifa_next }) {
            guard let i = i?.pointee, String(cString: i.ifa_name) == name, let a = i.ifa_addr, a.pointee.sa_family == UInt8(AF_INET) else { continue }
            var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            if getnameinfo(a, socklen_t(a.pointee.sa_len), &host, socklen_t(host.count), nil, 0, NI_NUMERICHOST) == 0 { return String(cString: host) }
        }
        return nil
    }
}

struct BatteryDetails: Equatable {
    /// What it can hold now, as a share of what it held when new.
    var health: Double?
    var cycles: Int?
    /// Below zero while the battery is running the Mac.
    var watts: Double?

    static func now() -> BatteryDetails? {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSmartBattery"))
        guard service != 0 else { return nil }
        defer { IOObjectRelease(service) }
        func number(_ key: String) -> Int64? { (IORegistryEntryCreateCFProperty(service, key as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? NSNumber)?.int64Value }
        var d = BatteryDetails(cycles: number("CycleCount").map(Int.init))
        if let now = number("NominalChargeCapacity") ?? number("AppleRawMaxCapacity"), let new = number("DesignCapacity"), new > 0 { d.health = min(Double(now) / Double(new), 1) }
        if let milliamps = number("Amperage"), let millivolts = number("Voltage") { d.watts = Double(milliamps) * Double(millivolts) / 1e6 }
        return d
    }
}

enum DiskActivity {
    /// Everything read and written since the Mac started, on every disk.
    static func bytes() -> (read: UInt64, written: UInt64)? {
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOBlockStorageDriver"), &iterator) == KERN_SUCCESS else { return nil }
        defer { IOObjectRelease(iterator) }
        var read: UInt64 = 0, written: UInt64 = 0
        while case let disk = IOIteratorNext(iterator), disk != 0 {
            defer { IOObjectRelease(disk) }
            let stats = IORegistryEntryCreateCFProperty(disk, "Statistics" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? [String: Any]
            read += (stats?["Bytes (Read)"] as? NSNumber)?.uint64Value ?? 0
            written += (stats?["Bytes (Write)"] as? NSNumber)?.uint64Value ?? 0
        }
        return (read, written)
    }
}

enum Kernel {
    static func number(_ name: String) -> Int? {
        var v = 0, size = MemoryLayout<Int>.size
        return sysctlbyname(name, &v, &size, nil, 0) == 0 ? (size == 4 ? Int(Int32(truncatingIfNeeded: v)) : v) : nil
    }
    static var swapUsed: UInt64 {
        var s = xsw_usage(), size = MemoryLayout<xsw_usage>.size
        return sysctlbyname("vm.swapusage", &s, &size, nil, 0) == 0 ? s.xsu_used : 0
    }
    /// The slower, thriftier cores. They come first when macOS lists them.
    static let efficiencyCores = number("hw.perflevel1.logicalcpu") ?? 0
}
