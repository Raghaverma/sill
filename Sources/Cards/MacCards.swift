import SwiftUI

private struct CardTitle: View {
    var name: String
    var value: String
    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(name).font(.system(size: 14, weight: .semibold))
            Spacer(minLength: 12)
            Text(value).font(.system(size: 14, weight: .semibold)).monospacedDigit()
        }
    }
}

private struct Fact: View {
    var name: String
    var value: String
    var body: some View {
        HStack(spacing: 6) { Text(name).foregroundStyle(.secondary); Spacer(minLength: 12); Text(value).monospacedDigit().lineLimit(1) }.font(.system(size: 12))
            .accessibilityElement(children: .combine)
    }
}

/// A graph of the last while, with its ends named so it can be read.
private struct History: View {
    var values: [Double]
    var top: Double? = 1
    var span = "2 min ago"
    var height: CGFloat = 44
    var body: some View {
        VStack(spacing: 3) {
            Sparkline(values: values, top: top).frame(height: height)
            HStack { Text(span); Spacer(); Text("Now") }.font(.system(size: 10)).foregroundStyle(.secondary)
        }
    }
}

/// The apps using the most of something. It keeps room for five from the start, so nothing jumps while it's measuring.
private struct AppUseList: View {
    var kind: TopApps.Kind
    var text: (Double) -> String
    private var top: TopApps { .using(kind) }

    var body: some View {
        let apps = top.apps
        VStack(alignment: .leading, spacing: 6) {
            Text("Using the most").font(.system(size: 12, weight: .medium))
            ForEach(0..<5, id: \.self) { i in
                HStack(spacing: 8) {
                    if apps.indices.contains(i) {
                        icon(apps[i]).frame(width: 16, height: 16)
                        Text(apps[i].name).lineLimit(1).truncationMode(.middle)
                        Spacer(minLength: 8)
                        Text(text(apps[i].value)).monospacedDigit().foregroundStyle(.secondary)
                    } else if i == 0 {
                        Text(top.isMeasured ? "Nothing right now." : "Measuring…").foregroundStyle(.secondary)
                    }
                }
                .font(.system(size: 12)).frame(height: 18).accessibilityElement(children: .combine)
            }
        }
        .onAppear { top.show() }.onDisappear { top.hide() }
    }

    @ViewBuilder private func icon(_ a: AppUse) -> some View {
        if let app = a.app { Image(nsImage: NSWorkspace.shared.trueIcon(app)).resizable() } else { Image(systemName: "gearshape").foregroundStyle(.secondary) }
    }
}

private struct ActivityMonitorLink: View {
    var body: some View {
        Button("Open Activity Monitor") { NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Applications/Utilities/Activity Monitor.app")); CardPanel.shared.close() }
            .buttonStyle(.plain).foregroundStyle(Color.sill).font(.system(size: 12))
    }
}

struct ProcessorCard: View {
    private var mac: SystemMonitor { .shared }

    var body: some View {
        let thrifty = min(Kernel.efficiencyCores, mac.cores.count)
        VStack(alignment: .leading, spacing: 12) {
            CardTitle(name: "Processor", value: Figure.percent(mac.cpu))
            History(values: mac.cpuHistory)
            HStack(alignment: .top, spacing: 14) {
                if thrifty > 0 { cores("Efficiency cores", Array(mac.cores.prefix(thrifty))) }
                cores(thrifty > 0 ? "Performance cores" : "Cores", Array(mac.cores.dropFirst(thrifty)))
            }
            VStack(spacing: 6) {
                Fact(name: "User", value: Figure.percent(max(0, mac.cpu - mac.cpuSystem)))
                Fact(name: "System", value: Figure.percent(mac.cpuSystem))
            }
            Divider()
            AppUseList(kind: .processor, text: Figure.share)
            ActivityMonitorLink()
        }
        .frame(width: 264)
        .onAppear { mac.want("processor-card") }.onDisappear { mac.drop("processor-card") }
    }

    private func cores(_ name: String, _ values: [Double]) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .bottom, spacing: 3) {
                ForEach(Array(values.enumerated()), id: \.offset) { i, v in
                    ZStack(alignment: .bottom) {
                        RoundedRectangle(cornerRadius: 3).fill(Color.sill.opacity(0.2))
                        RoundedRectangle(cornerRadius: 3).fill(Color.sill).frame(height: max(3, 26 * v))
                    }
                    .frame(height: 26).accessibilityElement().accessibilityLabel("Core \(i + 1)").accessibilityValue(Figure.percent(v))
                }
            }
            Text(name).font(.system(size: 10)).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
    }
}

struct MemoryCard: View {
    private var mac: SystemMonitor { .shared }

    var body: some View {
        let m = mac.memoryParts
        let parts: [(String, UInt64, Color)] = [("Apps", m.app, .memoryApps), ("Wired, for macOS", m.wired, .memoryWired), ("Compressed", m.compressed, .memoryCompressed), ("Cached files", m.cached, Color(white: 0.56))]
        VStack(alignment: .leading, spacing: 12) {
            CardTitle(name: "Memory", value: "\(Figure.memory(m.used)) of \(Figure.memory(mac.memoryTotal))")
            History(values: mac.memoryHistory)
            VStack(alignment: .leading, spacing: 8) {
                GeometryReader { g in
                    HStack(spacing: 2) {
                        ForEach(parts, id: \.0) { p in Capsule().fill(p.2).frame(width: max(2, (g.size.width - 6) * CGFloat(p.1) / CGFloat(mac.memoryTotal))) }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading).background(Color.primary.opacity(0.1), in: .capsule)
                }
                .frame(height: 8).accessibilityHidden(true)
                ForEach(parts, id: \.0) { p in
                    HStack(spacing: 7) {
                        Circle().fill(p.2).frame(width: 8, height: 8)
                        Text(p.0).foregroundStyle(.secondary)
                        Spacer(minLength: 8)
                        Text(Figure.memory(p.1)).monospacedDigit()
                    }
                    .font(.system(size: 12)).accessibilityElement(children: .combine)
                }
            }
            Divider()
            VStack(spacing: 6) {
                HStack(spacing: 5) {
                    Text("Memory pressure").foregroundStyle(.secondary)
                    Spacer()
                    if mac.pressure != .normal { Image(systemName: "exclamationmark.triangle.fill").font(.system(size: 10)).foregroundStyle(mac.pressure == .critical ? .red : Color.sill) }
                    Text(mac.pressure == .critical ? "Critical" : mac.pressure == .high ? "High" : "Normal")
                }
                .font(.system(size: 12)).accessibilityElement(children: .combine)
                Fact(name: "Swap on disk", value: Figure.memory(mac.swapUsed))
            }
            Divider()
            AppUseList(kind: .memory) { Figure.memory(UInt64($0)) }
            ActivityMonitorLink()
        }
        .frame(width: 264)
        .onAppear { mac.want("memory-card") }.onDisappear { mac.drop("memory-card") }
    }
}

private extension Color {
    /// Told apart by colour-blind eyes on light and dark cards alike, and always named beside.
    static let memoryApps = pair(light: 0xd9770f, dark: 0xd08019)
    static let memoryWired = pair(light: 0x257de0, dark: 0x338ced)
    static let memoryCompressed = pair(light: 0x00a07f, dark: 0x00a888)

    private static func pair(light: UInt32, dark: UInt32) -> Color {
        Color(nsColor: NSColor(name: nil) { look in
            let hex = look.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light
            return NSColor(srgbRed: CGFloat(hex >> 16 & 255) / 255, green: CGFloat(hex >> 8 & 255) / 255, blue: CGFloat(hex & 255) / 255, alpha: 1)
        })
    }
}

/// A speed and its graph. Each has its own scale, so the peak says what the top of it means.
private struct Speed: View {
    var name: String
    var now: Double
    var history: [Double]
    var body: some View {
        let peak = history.max() ?? 0
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline) {
                Text(name).font(.system(size: 12, weight: .medium))
                Spacer()
                Text(Figure.speed(now)).font(.system(size: 13, weight: .semibold)).monospacedDigit()
            }
            // A few bytes shouldn't look like a flood.
            Sparkline(values: history, top: max(peak, 40_000)).frame(height: 34)
            HStack { Text("2 min ago"); Spacer(); Text("Peak \(Figure.speed(peak))").monospacedDigit() }.font(.system(size: 10)).foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }
}

struct NetworkCard: View {
    private var mac: SystemMonitor { .shared }
    @State private var connection: Connection?
    @State private var hasLooked = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            CardTitle(name: "Network", value: connection?.kind ?? (hasLooked ? "Offline" : " "))
            Speed(name: "Download", now: mac.down, history: mac.downHistory)
            Speed(name: "Upload", now: mac.up, history: mac.upHistory)
            VStack(spacing: 6) {
                Fact(name: "Received since startup", value: Figure.bytes(Int64(clamping: mac.received)))
                Fact(name: "Sent since startup", value: Figure.bytes(Int64(clamping: mac.sent)))
                HStack(spacing: 6) {
                    Text("This Mac’s address").foregroundStyle(.secondary)
                    Spacer()
                    if let a = connection?.address {
                        Button { ClipHistory.shared.copyText(a); Signs.shared.post(Sign(symbol: "checkmark", text: "Copied")) } label: { HStack(spacing: 4) { Text(a).monospacedDigit(); Image(systemName: "doc.on.doc").font(.system(size: 9)).foregroundStyle(.secondary) } }
                            .buttonStyle(.plain).help("Copy")
                    } else { Text("–") }
                }
                .font(.system(size: 12))
            }
            Divider()
            AppUseList(kind: .network, text: Figure.speed)
        }
        .frame(width: 264)
        .onAppear { mac.want("network-card"); connection = SystemMonitor.shared.isPreview ? Connection(kind: "Wi-Fi", address: "192.168.1.20") : .now(); hasLooked = true }
        .onDisappear { mac.drop("network-card") }
    }
}

struct DiskCard: View {
    private var mac: SystemMonitor { .shared }
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            CardTitle(name: "Disk", value: "\(Figure.bytes(mac.diskFree)) free")
            VStack(alignment: .leading, spacing: 5) {
                Meter(value: mac.diskUsed, isCritical: mac.diskUsed > 0.95)
                HStack(spacing: 4) {
                    if mac.diskUsed > 0.95 { Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.red); Text("Nearly full.") }
                    Text("\(Figure.bytes(mac.diskTotal - mac.diskFree)) of \(Figure.bytes(mac.diskTotal)) used")
                }
                .font(.system(size: 11)).foregroundStyle(.secondary)
            }
            Speed(name: "Reading", now: mac.diskRead, history: mac.diskReadHistory)
            Speed(name: "Writing", now: mac.diskWrite, history: mac.diskWriteHistory)
            Button("Open Storage Settings") { NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.settings.Storage")!); CardPanel.shared.close() }
                .buttonStyle(.plain).foregroundStyle(Color.sill).font(.system(size: 12))
        }
        .frame(width: 264)
        .onAppear { mac.want("disk-card") }.onDisappear { mac.drop("disk-card") }
    }
}

struct TemperatureCard: View {
    private var heat: Temperature { .shared }
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            CardTitle(name: "Temperature", value: Temperature.text(heat.processor))
            // From 20° to 110°, because nothing in a Mac gets near zero.
            History(values: heat.history.map { max(0, ($0 - 20) / 90) }, span: "5 min ago")
            VStack(spacing: 6) {
                Fact(name: "Processor", value: Temperature.text(heat.processor))
                Fact(name: "Graphics", value: Temperature.text(heat.graphics))
            }
            Text("The averages of the chip’s own sensors.").font(.system(size: 11)).foregroundStyle(.secondary)
        }
        .frame(width: 240)
        .onAppear { heat.want("card") }.onDisappear { heat.drop("card") }
    }
}

struct BatteryCard: View {
    private var mac: SystemMonitor { .shared }
    var body: some View {
        if let b = mac.battery {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 14) {
                    Ring(value: Double(b.level) / 100, width: 6, color: b.level <= 20 && !b.pluggedIn ? .red : .sill).frame(width: 56, height: 56)
                        .overlay { Image(systemName: b.pluggedIn ? "bolt.fill" : "laptopcomputer").font(.system(size: 16)) }
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(b.level)%").font(.system(size: 22, weight: .semibold)).monospacedDigit()
                        Text(line(b)).font(.system(size: 12)).foregroundStyle(.secondary)
                    }
                }
                TimelineView(.periodic(from: .now, by: 5)) { _ in
                    if let d = mac.isPreview ? BatteryDetails(health: 0.96, cycles: 118, watts: -7.4) : BatteryDetails.now() {
                        VStack(spacing: 6) {
                            if let h = d.health { Fact(name: "Health", value: Figure.percent(h)) }
                            if let c = d.cycles { Fact(name: "Charge cycles", value: c.formatted()) }
                            if let w = d.watts, abs(w) > 0.05 { Fact(name: w < 0 ? "Using" : "Charging at", value: String(format: "%.1f W", abs(w))) }
                        }
                    }
                }
            }
            .frame(width: 210, alignment: .leading)
        } else {
            Empty(symbol: "powerplug", title: "No battery", detail: "This Mac runs from the wall.")
        }
    }
    private func line(_ b: BatteryState) -> String {
        if let m = b.minutesLeft { return Figure.minutes(m) + (b.charging ? " until full" : " left") }
        return b.charging ? "Charging" : b.pluggedIn ? "Plugged in" : "On battery"
    }
}
