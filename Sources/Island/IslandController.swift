import SwiftUI

@MainActor protocol SillModule: AnyObject {
    func start()
    func stop()
    func prefsChanged()
}

@MainActor
final class IslandController: SillModule {
    let model = IslandModel()
    private var panel: FloatingPanel?
    private var openWork: DispatchWorkItem?
    private var closeWork: DispatchWorkItem?
    private var shrinkWork: DispatchWorkItem?
    private var observers: [NSObjectProtocol] = []
    private var running = false
    private var watch = 0
    private let margin: CGFloat = 40

    func start() {
        guard !running else { return }
        running = true
        build()
        model.onSelect = { if $0 == .terminal { IslandTerminal.shared.takeKeyboard() } }
        observers = [NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.build() }
        }, NotificationCenter.default.addObserver(forName: NSWindow.didResignKeyNotification, object: nil, queue: .main) { [weak self] n in
            // Typing kept it open; now something else has the keyboard.
            let window = n.object as? NSWindow
            MainActor.assumeIsolated { if let self, window === self.panel { self.pointerMoved() } }
        }]
        prefsChanged()
        watch += 1
        observeSize(watch)
    }

    func stop() {
        running = false
        observers.forEach(NotificationCenter.default.removeObserver)
        observers = []
        panel?.orderOut(nil)
        panel = nil
        NowPlaying.shared.drop("island")
        IslandTerminal.shared.end()
    }

    func prefsChanged() {
        guard running else { return }
        NowPlaying.shared.want("island")
        if !Prefs.shared.island.tabs.contains(model.tab) { model.tab = Prefs.shared.island.tabs.first ?? .home }
    }

    /// The built-in screen when it has a notch, whichever one is main otherwise.
    private var screen: NSScreen? { NSScreen.screens.first { $0.safeAreaInsets.top > 0 } ?? NSScreen.screens.first }

    private func build() {
        panel?.orderOut(nil)
        guard let screen else { return }
        model.place = IslandPlace(screen: screen)
        model.isOpen = false
        let p = FloatingPanel(level: NSWindow.Level(Int(CGWindowLevelForKey(.mainMenuWindow)) + 3), takesKeys: true)
        p.becomesKeyOnlyIfNeeded = true
        p.onClose = { [weak self] in self?.close() }
        // Without a notch there's nothing to hide behind, so stay out of full-screen video.
        if !model.place.hasNotch { p.collectionBehavior.remove(.fullScreenAuxiliary) }
        let host = IslandHost(rootView: IslandView(model: model))
        host.controller = self
        host.registerForDraggedTypes([.fileURL])
        p.contentView = host
        panel = p
        fit(now: true)
        p.orderFrontRegardless()
    }

    private func observeSize(_ turn: Int) {
        withObservationTracking { _ = model.size } onChange: { [weak self] in
            DispatchQueue.main.async { MainActor.assumeIsolated {
                guard let self, self.running, turn == self.watch else { return }
                self.fit(now: false)
                self.observeSize(turn)
            } }
        }
    }

    /// The window grows before the island does and shrinks after, so it never covers more of the menu bar than it draws on for long.
    private func fit(now: Bool) {
        guard let panel, let screen else { return }
        let size = model.size
        let w = size.width + (model.isOpen ? margin * 2 : 12)
        let h = size.height + model.place.top + (model.isOpen ? margin : 0)
        let target = NSRect(x: (screen.frame.midX - w / 2).rounded(), y: screen.frame.maxY - h, width: w, height: h)
        shrinkWork?.cancel()
        if now { panel.setFrame(target, display: true); return }
        let wide = max(target.width, panel.frame.width), tall = max(target.height, panel.frame.height)
        panel.setFrame(NSRect(x: (screen.frame.midX - wide / 2).rounded(), y: screen.frame.maxY - tall, width: wide, height: tall), display: true)
        let work = DispatchWorkItem { [weak panel] in MainActor.assumeIsolated { panel?.setFrame(target, display: true) } }
        shrinkWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.45, execute: work)
    }

    /// The island itself in screen coordinates, without the window's margins.
    private var hot: NSRect {
        guard let screen else { return .zero }
        let s = model.size
        return NSRect(x: screen.frame.midX - s.width / 2, y: screen.frame.maxY - s.height - model.place.top, width: s.width, height: s.height + model.place.top + 1)
    }

    fileprivate func pointerMoved() {
        let inside = hot.insetBy(dx: -4, dy: -4).contains(NSEvent.mouseLocation)
        if inside {
            closeWork?.cancel(); closeWork = nil
            guard !model.isOpen, openWork == nil, Prefs.shared.island.openOnHover else { return }
            let work = DispatchWorkItem { [weak self] in MainActor.assumeIsolated {
                guard let self else { return }
                self.openWork = nil
                if self.hot.contains(NSEvent.mouseLocation) { self.open() }
            } }
            openWork = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.16, execute: work)
        } else {
            openWork?.cancel(); openWork = nil
            scheduleClose()
        }
    }

    fileprivate func clicked() { if !model.isOpen { open() } }

    func open(_ tab: IslandTab? = nil) {
        if let tab { model.tab = tab }
        model.isOpen = true
    }

    private func scheduleClose() {
        guard model.isOpen, closeWork == nil else { return }
        let work = DispatchWorkItem { [weak self] in MainActor.assumeIsolated {
            guard let self else { return }
            self.closeWork = nil
            // Dragging the scrubber or a file out can leave the island for a moment.
            if NSEvent.pressedMouseButtons != 0 { self.scheduleClose(); return }
            if self.isTyping || self.hot.insetBy(dx: -4, dy: -4).contains(NSEvent.mouseLocation) { return }
            self.close()
        } }
        closeWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3, execute: work)
    }

    /// While you write in the note or the terminal, the pointer can go where it likes. A click somewhere else, or ⌘W, closes the island.
    private var isTyping: Bool {
        guard let panel, panel.isKeyWindow else { return false }
        return panel.firstResponder is NSTextView || (panel.firstResponder != nil && panel.firstResponder === IslandTerminal.shared.view)
    }

    func close() {
        model.isOpen = false
        model.dropping = false
        guard let panel, panel.isKeyWindow else { return }
        // Stepping out and back in gives the keyboard to the app in front again.
        panel.makeFirstResponder(nil)
        panel.orderOut(nil)
        panel.orderFrontRegardless()
    }

    fileprivate func fileDrag(entered: Bool) {
        if entered { closeWork?.cancel(); closeWork = nil; open(.shelf) } else { scheduleClose() }
        model.dropping = entered
    }
}

private final class IslandHost: ClickableHost<IslandView> {
    weak var controller: IslandController?
    private var area: NSTrackingArea?

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let area { removeTrackingArea(area) }
        let a = NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .mouseMoved, .activeAlways, .inVisibleRect], owner: self)
        addTrackingArea(a)
        area = a
    }
    override func mouseEntered(with event: NSEvent) { super.mouseEntered(with: event); controller?.pointerMoved() }
    override func mouseMoved(with event: NSEvent) { super.mouseMoved(with: event); controller?.pointerMoved() }
    override func mouseExited(with event: NSEvent) { super.mouseExited(with: event); controller?.pointerMoved() }
    override func mouseDown(with event: NSEvent) { controller?.clicked(); super.mouseDown(with: event) }

    private func files(_ info: NSDraggingInfo) -> [URL] {
        info.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
    }
    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation { controller?.fileDrag(entered: true); return .copy }
    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation { .copy }
    override func draggingExited(_ sender: NSDraggingInfo?) { controller?.fileDrag(entered: false) }
    override func prepareForDragOperation(_ sender: NSDraggingInfo) -> Bool { true }
    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        let urls = files(sender)
        SharedStore.shared.addToShelf(urls)
        controller?.fileDrag(entered: false)
        return !urls.isEmpty
    }
}
