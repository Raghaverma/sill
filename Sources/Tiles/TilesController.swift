import SwiftUI

@MainActor
final class TilesController: SillModule {
    private struct Memory { var original: CGRect; var placed: CGRect; var snap: Snap?; var step: Int }
    private var memory: [CGWindowID: Memory] = [:]
    private let glide = Glide()
    private var monitors: [Any] = []
    private var running = false
    private(set) var taken: [KeyCombo] = []

    private var drag: (window: AXWindow, start: CGRect, moving: Bool)?
    private var lastLook = 0.0
    private var target: (snap: Snap, screen: NSScreen)?
    private var preview: FloatingPanel?
    private var grid: GridPicker?

    func start() {
        guard !running else { return }
        running = true
        prefsChanged()
    }

    func stop() {
        guard running else { return }
        running = false
        HotKeys.shared.clear("tiles")
        monitors.forEach(NSEvent.removeMonitor)
        monitors = []
        hidePreview()
        MacTiling.restore()
    }

    func prefsChanged() {
        guard running else { return }
        let p = Prefs.shared.tiles
        var keys = p.shortcuts.sorted { $0.key.rawValue < $1.key.rawValue }.map { snap, combo in (combo, { [weak self] in self?.snap(snap) } as () -> Void) }
        if let g = p.gridShortcut { keys.append((g, { [weak self] in self?.openGrid() })) }
        taken = HotKeys.shared.set("tiles", keys)
        monitors.forEach(NSEvent.removeMonitor)
        monitors = []
        if p.dragToSnap {
            monitors = [NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .leftMouseDragged, .leftMouseUp]) { [weak self] e in
                MainActor.assumeIsolated { self?.mouse(e) }
            } as Any]
        }
        p.takeOverMacTiling && p.dragToSnap ? MacTiling.takeOver() : MacTiling.restore()
    }

    // MARK: Screens

    private static var top: CGFloat { NSScreen.screens.first?.frame.maxY ?? 0 }
    static func flip(_ r: CGRect) -> CGRect { CGRect(x: r.minX, y: top - r.maxY, width: r.width, height: r.height) }

    /// The part of a screen windows may use: not the menu bar, the Mac's Dock or Sill's.
    static func area(_ s: NSScreen) -> CGRect {
        var a = s.visibleFrame
        if s == NSScreen.screens.first, Prefs.shared.dock.hiding != .always, let bar = Modules.shared.dock.barFrame {
            let floor = max(a.minY, bar.maxY)
            a = CGRect(x: a.minX, y: floor, width: a.width, height: a.maxY - floor)
        }
        return flip(a)
    }

    private func screen(for w: CGRect) -> NSScreen? {
        var best: (NSScreen, CGFloat)?
        for s in NSScreen.screens {
            let i = Self.flip(s.frame).intersection(w), area = i.isNull ? 0 : i.width * i.height
            if area > best?.1 ?? -1 { best = (s, area) }
        }
        return best?.0
    }

    // MARK: Snapping

    func snap(_ s: Snap) {
        guard Permissions.shared.accessibility else { Permissions.shared.askForAccessibility(); return }
        guard let w = AXWindow.front else { NSSound.beep(); return }
        place(w, s)
    }

    private func place(_ w: AXWindow, _ s: Snap, on given: NSScreen? = nil) {
        guard !w.isFullScreen, let now = w.frame, let screen = given ?? screen(for: now) else { NSSound.beep(); return }
        let id = w.id, p = Prefs.shared.tiles
        let area = Self.area(screen)
        var m = memory[id] ?? Memory(original: now, placed: now, snap: nil, step: 0)
        // Moved by hand since: this is its new original.
        let untouched = abs(m.placed.minX - now.minX) < 12 && abs(m.placed.minY - now.minY) < 12 && abs(m.placed.width - now.width) < 40 && abs(m.placed.height - now.height) < 40
        if !untouched { m = Memory(original: now, placed: now, snap: nil, step: 0) }

        var to: CGRect?
        switch s {
        case .restore:
            memory[id] = nil
            glide.move(w, to: m.original, animated: p.glide)
            return
        case .nextDisplay, .previousDisplay:
            let all = NSScreen.screens.sorted { ($0.frame.minX, $0.frame.minY) < ($1.frame.minX, $1.frame.minY) }
            guard all.count > 1, let i = all.firstIndex(of: screen) else { NSSound.beep(); return }
            let next = all[(i + (s == .nextDisplay ? 1 : all.count - 1)) % all.count]
            to = Snap.carry(now, from: area, to: Self.area(next))
        default:
            m.step = p.cycle && m.snap == s && s.cycles && given == nil ? m.step + 1 : 0
            to = s.rect(in: area, from: now, step: m.step, gap: p.gap)
        }
        guard var to else { return }
        if !w.canResize {
            // Can't be resized, so centre it in the place instead.
            to = CGRect(x: (to.midX - now.width / 2).rounded(), y: (to.midY - now.height / 2).rounded(), width: now.width, height: now.height)
        }
        m.snap = s
        m.placed = to
        memory[id] = m
        if memory.count > 200 { memory = [id: m] }
        glide.move(w, to: to, animated: p.glide)
    }

    // MARK: Dragging to an edge

    private func mouse(_ e: NSEvent) {
        switch e.type {
        case .leftMouseDown: drag = nil; hidePreview()
        case .leftMouseUp:
            if let d = drag, d.moving, let t = target { place(d.window, t.snap, on: t.screen) }
            drag = nil
            hidePreview()
        default: dragged(e)
        }
    }

    private func dragged(_ e: NSEvent) {
        guard Permissions.shared.accessibility, e.timestamp - lastLook > 0.03 else { return }
        lastLook = e.timestamp
        let mouse = NSEvent.mouseLocation
        let p = CGPoint(x: mouse.x, y: Self.top - mouse.y)
        if drag == nil {
            guard let w = AXWindow.at(p), w.isStandard, let f = w.frame else { drag = (AXWindow(element: AXUIElementCreateSystemWide()), .null, false); return }
            drag = (w, f, false)
            return
        }
        guard var d = drag, !d.start.isNull else { return }
        if !d.moving {
            guard let f = d.window.frame, abs(f.minX - d.start.minX) + abs(f.minY - d.start.minY) > 3 else { return }
            // A resize from the left or top moves the origin too.
            guard abs(f.width - d.start.width) < 2, abs(f.height - d.start.height) < 2 else { drag = (d.window, .null, false); return }
            d.moving = true
            drag = d
            let id = d.window.id
            if let m = memory[id], m.snap != nil {
                memory[id] = nil
                d.window.setSize(m.original.size)
            }
        }
        guard let screen = NSScreen.screens.first(where: { $0.frame.insetBy(dx: -1, dy: -1).contains(mouse) }), let s = Snap.edge(p, in: Self.flip(screen.frame)) else { hidePreview(); return }
        if target?.snap != s || target?.screen != screen {
            target = (s, screen)
            if let r = s.rect(in: Self.area(screen), from: .zero, gap: Prefs.shared.tiles.gap) { showPreview(Self.flip(r), s.title) }
        }
    }

    private func showPreview(_ r: NSRect, _ title: String) {
        let p = preview ?? FloatingPanel(level: .floating)
        p.ignoresMouseEvents = true
        let fresh = preview == nil
        p.contentView = NSHostingView(rootView: SnapPreview(title: title))
        preview = p
        if fresh { p.setFrame(r.insetBy(dx: 30, dy: 30), display: true); p.alphaValue = 0; p.orderFrontRegardless() }
        NSAnimationContext.runAnimationGroup { c in
            c.duration = 0.16
            c.timingFunction = CAMediaTimingFunction(name: .easeOut)
            p.animator().setFrame(r, display: true)
            p.animator().alphaValue = 1
        }
    }

    private func hidePreview() {
        target = nil
        preview?.orderOut(nil)
        preview = nil
    }

    // MARK: Grid

    func openGrid() {
        guard Permissions.shared.accessibility else { Permissions.shared.askForAccessibility(); return }
        if let g = grid { g.close(); grid = nil; return }
        guard let w = AXWindow.front, let f = w.frame, let screen = screen(for: f) else { NSSound.beep(); return }
        let g = GridPicker(screen: screen) { [weak self] unit in
            self?.grid = nil
            guard let self, let unit else { return }
            let a = Self.area(screen)
            let to = CGRect(x: (a.minX + a.width * unit.minX).rounded(), y: (a.minY + a.height * unit.minY).rounded(), width: (a.width * unit.width).rounded(), height: (a.height * unit.height).rounded())
            self.memory[w.id] = Memory(original: self.memory[w.id]?.original ?? f, placed: to, snap: nil, step: 0)
            self.glide.move(w, to: to, animated: Prefs.shared.tiles.glide)
        }
        grid = g
        g.show()
    }
}

struct SnapPreview: View {
    var title: String
    var body: some View {
        Text(title).font(.system(size: 17, weight: .semibold)).padding(.horizontal, 16).padding(.vertical, 8)
            .frame(maxWidth: .infinity, maxHeight: .infinity).glassEffect(.regular.tint(Color.sill.opacity(0.18)), in: .rect(cornerRadius: 18)).padding(6)
    }
}

/// Six by four glass cells over the screen. Drag across them, or use the arrow keys with Shift.
@MainActor
final class GridPicker {
    static let columns = 6, rows = 4
    private let screen: NSScreen
    private let done: (CGRect?) -> Void
    private var panel: FloatingPanel?
    private var monitor: Any?
    let state = GridState()

    init(screen: NSScreen, done: @escaping (CGRect?) -> Void) { self.screen = screen; self.done = done }

    func show() {
        let p = FloatingPanel(level: .modalPanel, takesKeys: true)
        p.contentView = ClickableHost(rootView: GridView(state: state) { [weak self] in self?.finish($0) })
        p.setFrame(screen.visibleFrame, display: true)
        p.makeKeyAndOrderFront(nil)
        panel = p
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] e in MainActor.assumeIsolated { self?.key(e) ?? false } ? nil : e }
    }

    func close() { if let monitor { NSEvent.removeMonitor(monitor) }; monitor = nil; panel?.orderOut(nil); panel = nil }
    private func finish(_ r: CGRect?) { close(); done(r) }

    private func key(_ e: NSEvent) -> Bool {
        let grow = e.modifierFlags.contains(.shift)
        switch e.keyCode {
        case 53: finish(nil)
        case 36, 76: finish(state.unit)
        case 123: state.move(-1, 0, grow)
        case 124: state.move(1, 0, grow)
        case 125: state.move(0, 1, grow)
        case 126: state.move(0, -1, grow)
        default: return false
        }
        return true
    }
}

@MainActor @Observable
final class GridState {
    var from = (c: 1, r: 1)
    var to = (c: 4, r: 2)

    func move(_ dc: Int, _ dr: Int, _ grow: Bool) {
        to = (min(max(to.c + dc, 0), GridPicker.columns - 1), min(max(to.r + dr, 0), GridPicker.rows - 1))
        if !grow { from = to }
    }
    func contains(_ c: Int, _ r: Int) -> Bool { (min(from.c, to.c)...max(from.c, to.c)).contains(c) && (min(from.r, to.r)...max(from.r, to.r)).contains(r) }
    var unit: CGRect {
        let c = CGFloat(GridPicker.columns), r = CGFloat(GridPicker.rows)
        return CGRect(x: CGFloat(min(from.c, to.c)) / c, y: CGFloat(min(from.r, to.r)) / r, width: CGFloat(abs(from.c - to.c) + 1) / c, height: CGFloat(abs(from.r - to.r) + 1) / r)
    }
}

struct GridView: View {
    var state: GridState
    var finish: (CGRect?) -> Void
    var body: some View {
        GeometryReader { g in
            let gap: CGFloat = 8, cols = GridPicker.columns, rows = GridPicker.rows
            let w = (g.size.width - gap * CGFloat(cols + 1)) / CGFloat(cols), h = (g.size.height - gap * CGFloat(rows + 1)) / CGFloat(rows)
            let cell: (CGPoint) -> (Int, Int) = { p in (min(max(Int((p.x - gap / 2) / (w + gap)), 0), cols - 1), min(max(Int((p.y - gap / 2) / (h + gap)), 0), rows - 1)) }
            ZStack(alignment: .topLeading) {
                Color.black.opacity(0.18)
                ForEach(0..<(cols * rows), id: \.self) { i in
                    let on = state.contains(i % cols, i / cols)
                    RoundedRectangle(cornerRadius: 14).fill(on ? Color.sill.opacity(0.55) : .white.opacity(0.14)).stroke(.white.opacity(on ? 0.7 : 0.25), lineWidth: 1)
                        .frame(width: w, height: h).offset(x: gap + CGFloat(i % cols) * (w + gap), y: gap + CGFloat(i / cols) * (h + gap))
                }
            }
            .contentShape(.rect)
            .gesture(DragGesture(minimumDistance: 0).onChanged { state.from = cell($0.startLocation); state.to = cell($0.location) }.onEnded { _ in finish(state.unit) })
        }
        .overlay(alignment: .bottom) {
            Text("Drag across the cells, or use the arrow keys and Shift. Return places the window.").font(.system(size: 13, weight: .medium)).padding(.horizontal, 16).padding(.vertical, 9).glassEffect(.regular, in: .capsule).padding(24)
        }
        .animation(.snappy(duration: 0.12), value: state.unit)
    }
}

/// Turns off macOS's own drag-to-edge tiling while Sill's is on, and puts the user's choice back after.
@MainActor
enum MacTiling {
    private static let domain = "com.apple.WindowManager" as CFString
    private static let keys = ["EnableTilingByEdgeDrag", "EnableTopTilingByEdgeDrag"]
    private static let file = "mactiling.json"

    static func takeOver() {
        guard !FileManager.default.fileExists(atPath: Disk.url(file).path) else { return }
        CFPreferencesAppSynchronize(domain)
        Disk.save(keys.map { CFPreferencesCopyAppValue($0 as CFString, domain) as? Bool }, to: file)
        for k in keys { CFPreferencesSetAppValue(k as CFString, false as CFBoolean, domain) }
        CFPreferencesAppSynchronize(domain)
    }

    static func restore() {
        guard let old = Disk.load([Bool?].self, from: file) else { return }
        for (k, v) in zip(keys, old) { CFPreferencesSetAppValue(k as CFString, v.map { $0 as CFBoolean }, domain) }
        CFPreferencesAppSynchronize(domain)
        try? FileManager.default.removeItem(at: Disk.url(file))
    }
}
