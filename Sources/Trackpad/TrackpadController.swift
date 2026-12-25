import IOKit
import SwiftUI

/// The raw touches macOS gives its own gesture code. A private framework, so everything is looked up at run time.
private enum Multitouch {
    typealias Callback = @convention(c) (UnsafeMutableRawPointer?, UnsafeRawPointer?, Int32, Double, Int32) -> Int32
    private typealias CreateList = @convention(c) () -> Unmanaged<CFArray>?
    private typealias Register = @convention(c) (UnsafeRawPointer, Callback) -> Void
    private typealias Start = @convention(c) (UnsafeRawPointer, Int32) -> Int32
    private typealias Stop = @convention(c) (UnsafeRawPointer) -> Int32
    private static let lib = dlopen("/System/Library/PrivateFrameworks/MultitouchSupport.framework/MultitouchSupport", RTLD_NOW)
    private typealias Surface = @convention(c) (UnsafeRawPointer, UnsafeMutablePointer<Int32>, UnsafeMutablePointer<Int32>) -> Int32
    /// Kept as macOS gave it, because the devices in it only last as long as it does.
    nonisolated(unsafe) private static var devices: CFArray?

    private static func f<T>(_ name: String, _ type: T.Type) -> T? { lib.flatMap { dlsym($0, name) }.map { unsafeBitCast($0, to: type) } }

    private static func trackpads(in list: CFArray) -> [UnsafeRawPointer] { (0..<CFArrayGetCount(list)).compactMap { CFArrayGetValueAtIndex(list, $0) }.filter(isTrackpad) }

    /// A Magic Mouse feels touches too, but it's longer than it's wide.
    private static func isTrackpad(_ d: UnsafeRawPointer) -> Bool {
        var w: Int32 = 0, h: Int32 = 0
        guard let size = f("MTDeviceGetSensorSurfaceDimensions", Surface.self), size(d, &w, &h) == 0 else { return true }
        return w >= h
    }

    static func count() -> Int {
        guard let list = f("MTDeviceCreateList", CreateList.self)?()?.takeRetainedValue() else { return 0 }
        return trackpads(in: list).count
    }

    static func start(_ callback: Callback) -> Int {
        stop(callback)
        guard let list = f("MTDeviceCreateList", CreateList.self)?()?.takeRetainedValue(), let register = f("MTRegisterContactFrameCallback", Register.self), let start = f("MTDeviceStart", Start.self) else { return 0 }
        devices = list
        let pads = trackpads(in: list)
        for d in pads { register(d, callback); _ = start(d, 0) }
        return pads.count
    }

    static func stop(_ callback: Callback) {
        guard let list = devices, let unregister = f("MTUnregisterContactFrameCallback", Register.self), let stop = f("MTDeviceStop", Stop.self) else { return }
        for d in trackpads(in: list) { unregister(d, callback); _ = stop(d) }
        devices = nil
    }

    /// Each touch is 96 bytes: its number at 16, its state at 20, and its place at 32. States 3 and 4 are on the glass.
    static func read(_ p: UnsafeRawPointer?, _ n: Int32) -> [PadTouch] {
        guard let p, n > 0, n < 20 else { return [] }
        return (0..<Int(n)).compactMap { i in
            let t = p + i * 96
            let state = t.loadUnaligned(fromByteOffset: 20, as: Int32.self)
            guard state == 3 || state == 4 else { return nil }
            return PadTouch(id: t.loadUnaligned(fromByteOffset: 16, as: Int32.self), x: CGFloat(t.loadUnaligned(fromByteOffset: 32, as: Float.self)), y: CGFloat(t.loadUnaligned(fromByteOffset: 36, as: Float.self)))
        }
    }
}

@MainActor @Observable
final class PadModel {
    var layout: PadLayout = .standard
    var zone: PadEngine.Zone?
    var path: [CGPoint] = []
    var level: Double?
    var message: String?
}

@MainActor
final class TrackpadController: SillModule {
    static weak var live: TrackpadController?
    /// Read from the touch thread: whether to bother the main thread at all.
    nonisolated(unsafe) fileprivate static var listening = false

    let model = PadModel()
    private var engine = PadEngine()
    private var keyTap: CFMachPort?
    private var mouseTap: CFMachPort?
    private var sources: [CFRunLoopSource] = []
    private var held = false
    private var usedInShortcut = false
    private var anchor = CGPoint.zero
    private var travel: CGFloat = 0
    private var running = false
    private var panel: FloatingPanel?
    private var hideWork: DispatchWorkItem?
    private var observer: NSObjectProtocol?
    private var plugs: IONotificationPortRef?

    /// How many there are right now, whether or not this is running.
    static func countTrackpads() -> Int { ThisMac.actsAsDesktop ? 0 : Multitouch.count() }

    private static let callback: Multitouch.Callback = { _, touches, n, _, _ in
        guard TrackpadController.listening else { return 0 }
        let t = Multitouch.read(touches, n)
        DispatchQueue.main.async { MainActor.assumeIsolated { TrackpadController.live?.touched(t) } }
        return 0
    }

    func start() {
        guard !running, Permissions.shared.accessibility else { return }
        running = true
        Self.live = self
        _ = Multitouch.start(Self.callback)
        watchForNewOnes()
        let keys = CGEventMask(1 << CGEventType.flagsChanged.rawValue | 1 << CGEventType.keyDown.rawValue)
        // Only listens, and only to know that the held key became part of a shortcut.
        keyTap = tap(keys, .listenOnly) { _, type, event, _ in
            MainActor.assumeIsolated { TrackpadController.live?.key(type, event) }
            return Unmanaged.passUnretained(event)
        }
        let mouse = CGEventMask(1 << CGEventType.mouseMoved.rawValue | 1 << CGEventType.leftMouseDown.rawValue | 1 << CGEventType.leftMouseUp.rawValue | 1 << CGEventType.leftMouseDragged.rawValue)
        mouseTap = tap(mouse, .defaultTap) { _, type, event, _ in
            MainActor.assumeIsolated { TrackpadController.live?.swallows(type) ?? false } ? nil : Unmanaged.passUnretained(event)
        }
        if let mouseTap { CGEvent.tapEnable(tap: mouseTap, enable: false) }
        observer = NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            // Touch devices go quiet after sleep until they're started again.
            MainActor.assumeIsolated { self?.startAgain() }
        }
    }

    private func startAgain() { if running { _ = Multitouch.start(Self.callback) } }

    /// A Magic Trackpad can be switched on at any time, which matters most on a Mac that has no other.
    private func watchForNewOnes() {
        guard plugs == nil, let port = IONotificationPortCreate(kIOMainPortDefault) else { return }
        plugs = port
        IONotificationPortSetDispatchQueue(port, .main)
        var found: io_iterator_t = 0
        IOServiceAddMatchingNotification(port, kIOFirstMatchNotification, IOServiceMatching("AppleMultitouchDevice"), { _, new in
            TrackpadController.empty(new)
            // It needs a moment before it answers.
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { MainActor.assumeIsolated { TrackpadController.live?.startAgain() } }
        }, nil, &found)
        // It only reports the next one after the ones already here are taken out.
        Self.empty(found)
    }

    nonisolated private static func empty(_ i: io_iterator_t) { while case let s = IOIteratorNext(i), s != 0 { IOObjectRelease(s) } }

    func stop() {
        guard running else { return }
        running = false
        letGo()
        Multitouch.stop(Self.callback)
        for t in [keyTap, mouseTap].compactMap({ $0 }) { CGEvent.tapEnable(tap: t, enable: false); CFMachPortInvalidate(t) }
        sources.forEach { CFRunLoopRemoveSource(CFRunLoopGetMain(), $0, .commonModes) }
        sources = []
        keyTap = nil
        mouseTap = nil
        if let observer { NSWorkspace.shared.notificationCenter.removeObserver(observer) }
        panel?.orderOut(nil)
        panel = nil
    }

    func prefsChanged() { if !running { start() } }

    private func tap(_ mask: CGEventMask, _ options: CGEventTapOptions, _ callback: @escaping CGEventTapCallBack) -> CFMachPort? {
        guard let port = CGEvent.tapCreate(tap: .cghidEventTap, place: .headInsertEventTap, options: options, eventsOfInterest: mask, callback: callback, userInfo: nil),
              let source = CFMachPortCreateRunLoopSource(nil, port, 0) else { return nil }
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        sources.append(source)
        return port
    }

    // MARK: The key

    private func key(_ type: CGEventType, _ event: CGEvent) {
        switch type {
        case .tapDisabledByTimeout, .tapDisabledByUserInput: if let keyTap { CGEvent.tapEnable(tap: keyTap, enable: true) }
        case .keyDown: if held { usedInShortcut = true; letGo() }
        case .flagsChanged:
            let now = Prefs.shared.trackpad.key.isHeldAlone(event.flags)
            if now, !held, !usedInShortcut { hold() } else if !now { usedInShortcut = false; letGo() }
        default: break
        }
    }

    private func hold() {
        held = true
        engine.reset()
        let front = NSWorkspace.shared.frontmostApplication?.bundleIdentifier
        let all = Prefs.shared.trackpad.layouts
        model.layout = all.first { $0.app != nil && $0.app == front } ?? all.first { $0.app == nil } ?? .standard
        anchor = CGEvent(source: nil)?.location ?? .zero
        Self.listening = true
        if let mouseTap { CGEvent.tapEnable(tap: mouseTap, enable: true) }
    }

    private func letGo() {
        guard held else { return }
        held = false
        Self.listening = false
        if let mouseTap { CGEvent.tapEnable(tap: mouseTap, enable: false) }
        engine.reset()
        sync()
        hide(after: 0.15)
    }

    private func swallows(_ type: CGEventType) -> Bool {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if held, let mouseTap { CGEvent.tapEnable(tap: mouseTap, enable: true) }
            return false
        }
        guard held else { return false }
        switch type {
        case .mouseMoved, .leftMouseDragged:
            guard engine.holdsPointer else { anchor = CGEvent(source: nil)?.location ?? anchor; return false }
            CGWarpMouseCursorPosition(anchor)
            return true
        default: return engine.holdsClick
        }
    }

    // MARK: Touches

    private func touched(_ t: [PadTouch]) {
        guard held else { return }
        if engine.zone == nil, t.count == 1 { travel = 0 }
        let before = engine.zone
        for out in engine.touches(t, in: model.layout) {
            switch out {
            case .tick: haptic()
            case .press(let i): if model.layout.buttons.indices.contains(i) { run(model.layout.buttons[i]) }
            case .drew(let path):
                if let s = StrokeMatcher.match(path, in: model.layout.shapes) { haptic(); show(message: s.action.title); run(s.action) }
            case .slide(let side, let d):
                slide(side == .left ? model.layout.left : side == .right ? model.layout.right : model.layout.bottom, by: d)
            }
        }
        sync()
        if engine.zone != nil { reveal() } else if before != nil { hide(after: model.message == nil ? 0.35 : 0.9) }
    }

    private func sync() { model.zone = engine.zone; model.path = engine.path }

    private func slide(_ kind: SliderKind, by d: CGFloat) {
        func bump(_ v: Float) -> Float {
            let n = min(max(v + Float(d) / 0.75, 0), 1)
            if Int(n * 16) != Int(v * 16) { haptic() }
            model.level = Double(n)
            return n
        }
        switch kind {
        case .volume: if let v = Volume.level { Volume.level = bump(v) }
        case .brightness: if let v = Brightness.level { Brightness.level = bump(v) } else if model.message == nil { show(message: "This display can’t be dimmed from here") }
        case .scroll:
            CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 1, wheel1: Int32((d * 1400).rounded()), wheel2: 0, wheel3: 0)?.post(tap: .cgSessionEventTap)
        default:
            travel += d
            let step: CGFloat = 0.07
            while abs(travel) >= step {
                let up = travel > 0
                travel += up ? -step : step
                haptic()
                switch kind {
                case .zoom: KeyCombo(code: up ? 24 : 27, command: true).press()
                case .tabs: KeyCombo(code: 48, control: true, shift: !up).press()
                case .undo: KeyCombo(code: 6, command: true, shift: up).press()
                case .arrows: KeyCombo(code: up ? 124 : 123).press()
                default: break
                }
            }
        }
    }

    private func haptic() {
        if Prefs.shared.trackpad.haptics { NSHapticFeedbackManager.defaultPerformer.perform(.levelChange, performanceTime: .now) }
    }

    func run(_ a: PadAction) {
        func open(_ path: String, _ args: [String] = []) {
            let c = NSWorkspace.OpenConfiguration()
            c.arguments = args
            NSWorkspace.shared.openApplication(at: URL(fileURLWithPath: path), configuration: c)
        }
        switch a {
        case .none: break
        case .playPause: NowPlaying.shared.playPause()
        case .nextTrack: NowPlaying.shared.next()
        case .previousTrack: NowPlaying.shared.previous()
        case .mute: Volume.muted.toggle()
        case .missionControl: open("/System/Applications/Mission Control.app")
        case .showDesktop:
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/System/Applications/Mission Control.app/Contents/MacOS/Mission Control")
            p.arguments = ["1"]
            try? p.run()
        case .apps: open("/System/Applications/Apps.app")
        case .lock:
            typealias Lock = @convention(c) () -> Int32
            if let lib = dlopen("/System/Library/PrivateFrameworks/login.framework/login", RTLD_NOW), let f = dlsym(lib, "SACLockScreenImmediate") { _ = unsafeBitCast(f, to: Lock.self)() }
        case .screenshot: open("/System/Applications/Utilities/Screenshot.app")
        case .darkMode: Appearance.toggle()
        case .keepAwake: KeepAwake.shared.toggle()
        case .clipboard: Modules.shared.clipboard.open()
        case .snapGrid: Modules.shared.tiles.openGrid()
        case .snap(let s): Modules.shared.tiles.snap(s)
        case .app(let path): open(path)
        case .shortcut(let name):
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/usr/bin/shortcuts")
            p.arguments = ["run", name]
            try? p.run()
        case .keys(let k): k.press()
        }
    }

    // MARK: The indicator

    private func reveal() {
        hideWork?.cancel()
        guard Prefs.shared.trackpad.indicator else { return }
        if panel == nil {
            let p = FloatingPanel(level: .popUpMenu)
            p.ignoresMouseEvents = true
            p.contentView = NSHostingView(rootView: PadView(model: model).padding(20))
            panel = p
        }
        guard let panel, !panel.isVisible || panel.alphaValue < 1 else { return }
        let area = (NSScreen.main ?? NSScreen.screens[0]).visibleFrame
        panel.setFrame(NSRect(x: area.midX - 150, y: area.minY + 90, width: 300, height: 210), display: true)
        panel.alphaValue = 1
        panel.orderFrontRegardless()
    }

    private func show(message: String) {
        model.message = message
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in MainActor.assumeIsolated { self?.model.message = nil } }
    }

    private func hide(after s: Double) {
        hideWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated {
                guard let p = self?.panel else { return }
                NSAnimationContext.runAnimationGroup({ $0.duration = 0.18; p.animator().alphaValue = 0 }, completionHandler: { MainActor.assumeIsolated { if p.alphaValue == 0 { p.orderOut(nil); self?.model.level = nil } } })
            }
        }
        hideWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + s, execute: work)
    }
}

/// The trackpad in small: its sliders, buttons and what's being drawn.
struct PadView: View {
    var model: PadModel

    var body: some View {
        let l = model.layout
        VStack(spacing: 6) {
            HStack(spacing: 6) {
                if l.left != .off { slider(l.left, on: model.zone == .slider(.left)) }
                VStack(spacing: 6) {
                    if !l.buttons.isEmpty {
                        HStack(spacing: 4) {
                            ForEach(Array(l.buttons.enumerated()), id: \.offset) { i, b in
                                let on = model.zone == .button(i)
                                Image(systemName: b.symbol).font(.system(size: 13, weight: .semibold)).frame(maxWidth: .infinity).frame(height: 34)
                                    .foregroundStyle(on ? AnyShapeStyle(Color.black) : AnyShapeStyle(.primary)).background(on ? AnyShapeStyle(Color.sill) : AnyShapeStyle(.primary.opacity(0.09)), in: .rect(cornerRadius: 10))
                            }
                        }
                    }
                    ZStack {
                        RoundedRectangle(cornerRadius: 12).fill(.primary.opacity(0.05))
                        if let m = model.message { Text(m).font(.system(size: 14, weight: .semibold)) }
                        else {
                            Canvas { ctx, size in
                                guard model.path.count > 1 else { return }
                                var p = Path()
                                p.addLines(model.path.map { CGPoint(x: $0.x / PadEngine.aspect * size.width, y: (1 - $0.y) * size.height) })
                                ctx.stroke(p, with: .color(.sill), style: StrokeStyle(lineWidth: 3.5, lineCap: .round, lineJoin: .round))
                            }
                        }
                    }
                }
                if l.right != .off { slider(l.right, on: model.zone == .slider(.right)) }
            }
            if l.bottom != .off {
                HStack { Image(systemName: l.bottom.symbol).font(.system(size: 11, weight: .semibold)) }.frame(maxWidth: .infinity).frame(height: 22)
                    .background(model.zone == .slider(.bottom) ? AnyShapeStyle(Color.sill) : AnyShapeStyle(.primary.opacity(0.09)), in: .rect(cornerRadius: 8))
            }
        }
        .padding(12).glassEffect(.regular, in: .rect(cornerRadius: 24))
        .animation(.snappy(duration: 0.14), value: model.zone)
    }

    private func slider(_ kind: SliderKind, on: Bool) -> some View {
        GeometryReader { g in
            ZStack(alignment: .bottom) {
                RoundedRectangle(cornerRadius: 9).fill(.primary.opacity(0.09))
                if on { RoundedRectangle(cornerRadius: 9).fill(Color.sill).frame(height: kind.hasLevel ? max(18, g.size.height * (model.level ?? 0)) : g.size.height) }
                Image(systemName: kind.symbol).font(.system(size: 11, weight: .semibold)).foregroundStyle(on ? AnyShapeStyle(Color.black) : AnyShapeStyle(.primary)).padding(.bottom, 8)
            }
        }
        .frame(width: 26)
    }
}
