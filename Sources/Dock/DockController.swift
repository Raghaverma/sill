import SwiftUI

@MainActor
final class DockController: SillModule {
    let model = DockModel()
    private var panel: FloatingPanel?
    private var observers: [(NotificationCenter, NSObjectProtocol)] = []
    private var monitors: [Any] = []
    private var timer: Timer?
    private var running = false
    private var awaySince = Date()
    private var ticks = 0

    func start() {
        guard !running else { return }
        running = true
        if Prefs.shared.dock.apps == nil { Prefs.shared.dock.apps = MacDock.keptApps }
        model.refresh()
        build()
        let ws = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification] { watch(ws, name) { $0.model.refresh() } }
        watch(ws, NSWorkspace.activeSpaceDidChangeNotification) { $0.updateHiding() }
        watch(ws, NSWorkspace.didActivateApplicationNotification) { $0.updateHiding() }
        watch(.default, NSApplication.didChangeScreenParametersNotification) { $0.place() }
        let moves: NSEvent.EventTypeMask = [.mouseMoved, .leftMouseDragged]
        monitors = [
            NSEvent.addGlobalMonitorForEvents(matching: moves) { [weak self] _ in MainActor.assumeIsolated { self?.pointerMoved() } } as Any,
            NSEvent.addLocalMonitorForEvents(matching: moves) { [weak self] e in MainActor.assumeIsolated { self?.pointerMoved() }; return e } as Any
        ]
        let t = Timer(timeInterval: 0.4, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.tick() } }
        t.tolerance = 0.1
        RunLoop.main.add(t, forMode: .common)
        timer = t
        prefsChanged()
    }

    func stop() {
        guard running else { return }
        running = false
        observers.forEach { $0.0.removeObserver($0.1) }
        observers = []
        monitors.forEach(NSEvent.removeMonitor)
        monitors = []
        timer?.invalidate()
        timer = nil
        panel?.orderOut(nil)
        panel = nil
        NowPlaying.shared.drop("dock")
        SystemMonitor.shared.drop("dock")
        AIUsage.shared.drop("dock")
        MacDock.restore()
    }

    func prefsChanged() {
        guard running else { return }
        let p = Prefs.shared.dock
        p.hideMacDock ? MacDock.hide() : MacDock.restore()
        p.widgets.contains(.nowPlaying) ? NowPlaying.shared.want("dock") : NowPlaying.shared.drop("dock")
        p.widgets.contains(.activity) ? SystemMonitor.shared.want("dock") : SystemMonitor.shared.drop("dock")
        p.widgets.contains(.ai) ? AIUsage.shared.want("dock") : AIUsage.shared.drop("dock")
        if p.widgets.contains(.upNext) { Agenda.shared.refresh() }
        if !p.showBadges { model.badges = [:] }
        model.refresh()
        place()
        updateHiding()
    }

    private func watch(_ center: NotificationCenter, _ name: Notification.Name, _ act: @escaping @MainActor (DockController) -> Void) {
        observers.append((center, center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { if let self { act(self) } }
        }))
    }

    private var screen: NSScreen? { NSScreen.screens.first }
    private var barHeight: CGFloat { model.fitted.size + 16 }

    private func build() {
        let p = FloatingPanel(level: NSWindow.Level(Int(CGWindowLevelForKey(.dockWindow))))
        p.contentView = ClickableHost(rootView: DockView(model: model, controller: self))
        p.ignoresMouseEvents = true
        panel = p
        place()
        p.orderFrontRegardless()
    }

    private func place() {
        guard let panel, let screen else { return }
        model.width = screen.frame.width
        let h = Prefs.shared.dock.iconSize * 1.6 + 16 + 8 + 50
        panel.setFrame(NSRect(x: screen.frame.minX, y: screen.frame.minY, width: screen.frame.width, height: h), display: true)
    }

    /// The bar on screen, in AppKit coordinates. Tiles keeps windows clear of it.
    var barFrame: NSRect? {
        guard running, let panel, model.bar.width > 0 else { return nil }
        let w = model.bar.width
        return NSRect(x: panel.frame.midX - w / 2, y: panel.frame.minY, width: w, height: barHeight + 12)
    }

    /// The window is as wide as the screen but lets every click through except on the bar.
    private func pointerMoved() {
        guard let panel else { return }
        let m = NSEvent.mouseLocation
        // Almost every move is somewhere else on the screen, so leave before doing any work.
        if model.pointer == nil, panel.ignoresMouseEvents, m.y > panel.frame.maxY || m.y < panel.frame.minY - 1 { return }
        guard let bar = barFrame else { return }
        let grown = Prefs.shared.dock.hover == .grow && model.pointer != nil ? model.fitted.size * 0.55 : 0
        var over = !model.hidden && NSRect(x: bar.minX, y: bar.minY - 1, width: bar.width, height: bar.height + grown).contains(m)
        if model.hidden, m.y <= panel.frame.minY + 1, m.x > panel.frame.minX, m.x < panel.frame.maxX {
            model.hidden = false
            awaySince = Date()
            over = m.x >= bar.minX && m.x <= bar.maxX
        }
        panel.ignoresMouseEvents = !over
        if over {
            awaySince = Date()
            model.pointer = CGPoint(x: m.x - panel.frame.minX, y: panel.frame.maxY - m.y)
        } else if model.pointer != nil {
            model.pointer = nil
        }
    }

    private func tick() {
        ticks += 1
        updateHiding()
        if ticks % 10 == 1 {
            if Prefs.shared.dock.showBadges, Permissions.shared.accessibility { model.badges = MacDock.badges() }
            // Without Full Disk Access the Trash can't be read; then the icon just stays empty.
            let trash = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".Trash").path
            if let names = try? FileManager.default.contentsOfDirectory(atPath: trash) { model.trashFull = names.contains { $0 != ".DS_Store" } }
        }
    }

    private func updateHiding() {
        guard running, let bar = barFrame, let screen else { return }
        if model.pointer != nil || CardPanel.shared.owner?.hasPrefix("dock") == true { awaySince = Date() }
        let lately = Date().timeIntervalSince(awaySince) < 0.6
        let hide: Bool = switch Prefs.shared.dock.hiding {
        case .never: false
        case .always: !lately
        case .smart: !lately && Self.windowCovers(bar, on: screen)
        }
        if hide != model.hidden {
            model.hidden = hide
            if hide { panel?.ignoresMouseEvents = true }
        }
    }

    private static func windowCovers(_ bar: NSRect, on screen: NSScreen) -> Bool {
        let top = NSScreen.screens.first?.frame.maxY ?? 0
        let me = ProcessInfo.processInfo.processIdentifier
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else { return false }
        return list.contains { w in
            guard w[kCGWindowLayer as String] as? Int == 0, w[kCGWindowOwnerPID as String] as? Int32 != me, (w[kCGWindowAlpha as String] as? Double ?? 1) > 0.05,
                  let d = w[kCGWindowBounds as String] as? NSDictionary, let b = CGRect(dictionaryRepresentation: d) else { return false }
            let flipped = NSRect(x: b.minX, y: top - b.maxY, width: b.width, height: b.height)
            return b.width > 60 && b.height > 60 && flipped.intersects(bar)
        }
    }

    // MARK: Widgets

    func quick(_ w: DockWidget) {
        if CardPanel.shared.owner != nil { CardPanel.shared.close() }
        switch w {
        case .nowPlaying where NowPlaying.shared.track != nil: NowPlaying.shared.playPause()
        case .timer: if let t = TimerCenter.shared.next { TimerCenter.shared.toggle(t.id) } else { TimerCenter.shared.start(minutes: 5, label: "5 minutes") }
        case .keepAwake: KeepAwake.shared.toggle()
        default: card(w)
        }
    }

    func card(_ w: DockWidget) {
        guard let panel, let f = model.frames["w-" + w.id] else { return }
        let anchor = NSRect(x: panel.frame.minX + f.minX, y: panel.frame.maxY - f.maxY, width: f.width, height: f.height)
        CardPanel.shared.toggle("dock-" + w.id, anchor: anchor, below: false) { DockCard(widget: w) }
    }
}

struct DockCard: View {
    var widget: DockWidget
    var body: some View {
        switch widget {
        case .nowPlaying: NowPlayingCard()
        case .timer: TimerCard()
        case .activity: ActivityCard()
        case .battery: BatteryCard()
        case .clock: MonthCard()
        case .upNext: AgendaList().frame(width: 260, alignment: .leading)
        case .downloads: DownloadsCard()
        case .shelf: ShelfCard()
        case .note: NoteCard()
        case .todos: TodoCard()
        case .ai: AIUsageView()
        case .keepAwake:
            VStack(alignment: .leading, spacing: 8) {
                Toggle("Keep your Mac awake", isOn: Binding(get: { KeepAwake.shared.isOn }, set: { $0 ? KeepAwake.shared.on() : KeepAwake.shared.off() })).toggleStyle(.switch).font(.system(size: 13, weight: .semibold))
                Text("The display stays on until you turn this off or quit Sill.").font(.system(size: 12)).foregroundStyle(.secondary)
            }
        }
    }
}
