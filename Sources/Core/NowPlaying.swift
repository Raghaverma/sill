import AppKit

struct Track: Equatable {
    var title: String
    var artist: String
    var app: String?
    var duration: Double
    var elapsed: Double
    var rate: Double
    var stamp: Date
    var playing: Bool

    func position(at now: Date) -> Double {
        let p = playing ? elapsed + now.timeIntervalSince(stamp) * max(rate, 0) : elapsed
        return duration > 0 ? min(max(p, 0), duration) : max(p, 0)
    }
}

/// What's playing in any app, as Control Center knows it.
@MainActor @Observable
final class NowPlaying {
    static let shared = NowPlaying()

    private(set) var track: Track?
    private(set) var artwork: NSImage?
    private(set) var tint: NSColor = .white
    var isPlaying: Bool { track?.playing ?? false }

    @ObservationIgnored private var wanted: Set<String> = []
    @ObservationIgnored private var process: Process?
    @ObservationIgnored private var buffer = Data()
    @ObservationIgnored private var failures = 0

    private struct Line: Decodable {
        var beat: Bool?
        var playing: Bool?
        var title, artist, album, app, art: String?
        var duration, elapsed, rate, stamp: Double?
    }

    func want(_ who: String) { wanted.insert(who); launchIfNeeded() }

    func drop(_ who: String) {
        wanted.remove(who)
        if wanted.isEmpty { stop() }
    }

    func stop() {
        process?.terminationHandler = nil
        process?.terminate()
        process = nil
        track = nil
        artwork = nil
    }

    private func launchIfNeeded() {
        guard process == nil, !wanted.isEmpty, let script = Bundle.main.url(forResource: "nowplaying", withExtension: "js") else { return }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        p.arguments = ["-l", "JavaScript", script.path]
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = FileHandle.nullDevice
        p.standardInput = FileHandle.nullDevice
        buffer = Data()
        pipe.fileHandleForReading.readabilityHandler = { handle in
            let data = handle.availableData
            if data.isEmpty { handle.readabilityHandler = nil; return }
            DispatchQueue.main.async { MainActor.assumeIsolated { NowPlaying.shared.read(data) } }
        }
        let started = Date()
        p.terminationHandler = { _ in
            DispatchQueue.main.async { MainActor.assumeIsolated { NowPlaying.shared.ended(after: Date().timeIntervalSince(started)) } }
        }
        do { try p.run(); process = p } catch { process = nil }
    }

    /// The helper leaves once an hour on purpose. If it keeps dying young, wait longer each time and then give up.
    private func ended(after seconds: TimeInterval) {
        process = nil
        failures = seconds > 60 ? 0 : failures + 1
        guard failures < 6 else { track = nil; return }
        DispatchQueue.main.asyncAfter(deadline: .now() + Double(failures * failures)) {
            MainActor.assumeIsolated { NowPlaying.shared.launchIfNeeded() }
        }
    }

    private func read(_ data: Data) {
        buffer.append(data)
        while let end = buffer.firstIndex(of: 10) {
            let line = buffer[buffer.startIndex..<end]
            buffer.removeSubrange(buffer.startIndex...end)
            if let l = try? JSONDecoder().decode(Line.self, from: line), l.beat != true { apply(l) }
        }
    }

    private func apply(_ l: Line) {
        guard let title = l.title, !title.isEmpty else { track = nil; artwork = nil; return }
        if let art = l.art {
            artwork = art.isEmpty ? nil : Data(base64Encoded: art).flatMap(NSImage.init(data:))
            tint = artwork?.averageColor?.lifted ?? .white
        }
        track = Track(title: title, artist: l.artist ?? "", app: l.app, duration: l.duration ?? 0, elapsed: l.elapsed ?? 0,
                      rate: l.rate ?? 1, stamp: l.stamp.map(Date.init(timeIntervalSince1970:)) ?? Date(), playing: l.playing ?? false)
    }

    // MARK: Commands

    private static let remote = dlopen("/System/Library/PrivateFrameworks/MediaRemote.framework/MediaRemote", RTLD_NOW)

    private func send(_ command: Int32) {
        typealias Send = @convention(c) (Int32, CFDictionary?) -> Bool
        guard let remote = Self.remote, let f = dlsym(remote, "MRMediaRemoteSendCommand") else { return }
        _ = unsafeBitCast(f, to: Send.self)(command, nil)
    }

    func playPause() {
        send(2)
        // Show it at once; the helper confirms within a second.
        if var t = track { t.elapsed = t.position(at: Date()); t.stamp = Date(); t.playing.toggle(); track = t }
    }
    func next() { send(4) }
    func previous() { send(5) }

    func seek(to seconds: Double) {
        typealias Seek = @convention(c) (Double) -> Void
        guard let remote = Self.remote, let f = dlsym(remote, "MRMediaRemoteSetElapsedTime") else { return }
        unsafeBitCast(f, to: Seek.self)(seconds)
        track?.elapsed = seconds
        track?.stamp = Date()
    }

    var appIcon: NSImage? {
        guard let id = track?.app, let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) else { return nil }
        return NSWorkspace.shared.icon(forFile: url.path)
    }

    func openApp() {
        guard let id = track?.app, let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) else { return }
        NSWorkspace.shared.openApplication(at: url, configuration: .init())
    }

    func fake() {
        track = Track(title: "Window Seat", artist: "Paper Lanterns", app: "com.apple.Music", duration: 221, elapsed: 84, rate: 0, stamp: Date(), playing: true)
        artwork = NSImage(size: NSSize(width: 200, height: 200), flipped: false) { r in
            NSGradient(colors: [NSColor(srgbRed: 0.98, green: 0.71, blue: 0.36, alpha: 1), NSColor(srgbRed: 0.80, green: 0.33, blue: 0.30, alpha: 1),
                                NSColor(srgbRed: 0.20, green: 0.16, blue: 0.36, alpha: 1)])?.draw(in: r, angle: -90)
            NSColor(srgbRed: 1, green: 0.93, blue: 0.78, alpha: 1).setFill()
            NSBezierPath(ovalIn: NSRect(x: 70, y: 84, width: 60, height: 60)).fill()
            return true
        }
        tint = artwork?.averageColor?.lifted ?? .white
    }
}

extension NSImage {
    var averageColor: NSColor? {
        guard let cg = cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
        var px = [UInt8](repeating: 0, count: 4)
        guard let ctx = CGContext(data: &px, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.interpolationQuality = .medium
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        return NSColor(srgbRed: CGFloat(px[0]) / 255, green: CGFloat(px[1]) / 255, blue: CGFloat(px[2]) / 255, alpha: 1)
    }
}

extension NSColor {
    /// The same hue, bright enough to read on black.
    var lifted: NSColor {
        guard let c = usingColorSpace(.sRGB) else { return self }
        return NSColor(hue: c.hueComponent, saturation: min(c.saturationComponent, 0.55), brightness: max(c.brightnessComponent, 0.92), alpha: 1)
    }

    var hex: String {
        guard let c = usingColorSpace(.sRGB) else { return "#000000" }
        return String(format: "#%02X%02X%02X", Int((c.redComponent * 255).rounded()), Int((c.greenComponent * 255).rounded()), Int((c.blueComponent * 255).rounded()))
    }

    convenience init?(hex: String) {
        var s = hex.trimmingCharacters(in: .whitespaces)
        if s.hasPrefix("#") { s.removeFirst() }
        if s.count == 3 { s = s.map { "\($0)\($0)" }.joined() }
        guard s.count == 6, let v = UInt32(s, radix: 16) else { return nil }
        self.init(srgbRed: CGFloat(v >> 16 & 255) / 255, green: CGFloat(v >> 8 & 255) / 255, blue: CGFloat(v & 255) / 255, alpha: 1)
    }
}
