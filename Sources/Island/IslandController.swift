import SwiftUI

@MainActor protocol SillModule: AnyObject {
    func start()
    func stop()
    func prefsChanged()
}

/// Looks after the islands, one for each display.
@MainActor
final class IslandController: SillModule {
    private var units: [IslandUnit] = []
    private var observer: NSObjectProtocol?
    private var drags: Any?
    private var lastDrag = NSPasteboard(name: .drag).changeCount
    private var running = false
    private var layout: [String] = []

    /// The one with the notch, or the main display's.
    var main: IslandUnit? { units.first }
    var all: [IslandUnit] { units }
    var isOpen: Bool { units.contains { $0.model.isOpen } }

    func start() {
        guard !running else { return }
        running = true
        observer = NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.build(force: false) }
        }
        NowPlaying.shared.want("island")
        build(force: true)
    }

    func stop() {
        running = false
        if let observer { NotificationCenter.default.removeObserver(observer) }
        units.forEach { $0.remove() }
        units = []
        watchDrags()
        NowPlaying.shared.drop("island")
        IslandTerminal.shared.end()
    }

    func prefsChanged() {
        guard running else { return }
        build(force: false)
        let tabs = Prefs.shared.island.tabs
        for u in units where !tabs.contains(u.model.tab) { u.model.tab = tabs.first ?? .home }
    }

    private var screens: [NSScreen] {
        let all = NSScreen.screens, first = all.first(where: ThisMac.hasNotch) ?? all.first
        guard Prefs.shared.island.onEveryDisplay else { return [first].compactMap { $0 } }
        // When displays share their spaces, only the main one has a menu bar. On the others the capsule would cover the top of a window.
        return [first].compactMap { $0 } + all.filter { $0 != first && (NSScreen.screensHaveSeparateSpaces || $0 == all.first) }
    }

    /// Settings change often and displays seldom, so an island is only made again when its display is different.
    private func build(force: Bool) {
        let now = screens.map { "\($0.frame) \($0.visibleFrame.maxY) \(ThisMac.hasNotch($0))" }
        guard force || now != layout else { return }
        layout = now
        let tab = main?.model.tab
        units.forEach { $0.remove() }
        units = screens.map { IslandUnit($0, owner: self) }
        if let tab { units.forEach { $0.model.tab = tab } }
        watchDrags()
    }

    #if DEBUG
    /// A second island on the same screen, for testing what happens with two displays.
    func addTwin() { if let s = NSScreen.screens.first { units.append(IslandUnit(s, owner: self)) } }
    func removeTwin() { units.popLast()?.remove() }
    #endif

    private func watchDrags() {
        if let drags { NSEvent.removeMonitor(drags) }
        drags = nil
        guard units.contains(where: { !$0.model.place.hasNotch }) else { return }
        drags = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDragged, .leftMouseUp]) { [weak self] e in
            let ended = e.type == .leftMouseUp
            MainActor.assumeIsolated { self?.dragged(ended: ended) }
        }
    }

    /// Called for every bit of every drag, so it stops at the count that tells a new one from the last.
    func dragged(ended: Bool, _ board: NSPasteboard = NSPasteboard(name: .drag)) {
        if ended { fileDragEnded(); return }
        guard board.changeCount != lastDrag else { return }
        lastDrag = board.changeCount
        guard Prefs.shared.island.tabs.contains(.shelf), board.types?.contains(.fileURL) == true else { return }
        units.forEach { $0.model.awaitsFile = true }
    }

    fileprivate func fileDragEnded() { for u in units where u.model.awaitsFile { u.model.awaitsFile = false } }

    func open(_ tab: IslandTab? = nil) { main?.open(tab) }
    func close() { units.forEach { $0.close() } }

    /// Only one at a time. There's one terminal and one note, and they can't be in two places.
    fileprivate func opened(_ unit: IslandUnit) { for u in units where u !== unit && u.model.isOpen { u.close() } }
}

/// The island on one display: its window, and when it opens and closes.
@MainActor
final class IslandUnit {
    let model = IslandModel()
    let panel: FloatingPanel
    private let screen: NSScreen
    private weak var owner: IslandController?
    private var openWork: DispatchWorkItem?
    private var closeWork: DispatchWorkItem?
    private var shrinkWork: DispatchWorkItem?
    private var observer: NSObjectProtocol?
    private var isGone = false
    private let margin: CGFloat = 40
    /// How much of the top edge opens a glass island that's only a handle.
    private let reach: CGFloat = 180

    init(_ screen: NSScreen, owner: IslandController) {
        self.screen = screen
        self.owner = owner
        model.place = IslandPlace(screen: screen)
        panel = FloatingPanel(level: NSWindow.Level(Int(CGWindowLevelForKey(.mainMenuWindow)) + 3), takesKeys: true)
        panel.becomesKeyOnlyIfNeeded = true
        panel.onClose = { [weak self] in self?.close() }
        // Without a notch there's nothing to hide behind, so stay out of full-screen video.
        if !model.place.hasNotch { panel.collectionBehavior.remove(.fullScreenAuxiliary) }
        let host = IslandHost(rootView: IslandView(model: model))
        host.unit = self
        host.registerForDraggedTypes([.fileURL])
        panel.contentView = host
        model.onSelect = { if $0 == .terminal { IslandTerminal.shared.takeKeyboard() } }
        observer = NotificationCenter.default.addObserver(forName: NSWindow.didResignKeyNotification, object: panel, queue: .main) { [weak self] _ in
            // Typing kept it open; now something else has the keyboard.
            MainActor.assumeIsolated { self?.pointerMoved() }
        }
        fit(now: true)
        panel.orderFrontRegardless()
        observeSize()
    }

    func remove() {
        isGone = true
        [openWork, closeWork, shrinkWork].forEach { $0?.cancel() }
        if let observer { NotificationCenter.default.removeObserver(observer) }
        panel.orderOut(nil)
    }

    private func observeSize() {
        withObservationTracking { _ = (model.size, model.top) } onChange: { [weak self] in
            DispatchQueue.main.async { MainActor.assumeIsolated {
                guard let self, !self.isGone else { return }
                self.fit(now: false)
                self.observeSize()
            } }
        }
    }

    private var isHandle: Bool { !model.place.hasNotch && !model.isOpen && model.live == .none }

    /// The window grows before the island does and shrinks after, so it never covers more of the menu bar than it draws on for long.
    private func fit(now: Bool) {
        let size = model.size
        let w = isHandle ? reach : size.width + (model.isOpen ? margin * 2 : 12)
        let h = size.height + model.top + (model.isOpen ? margin : 0)
        let target = NSRect(x: (screen.frame.midX - w / 2).rounded(), y: screen.frame.maxY - h, width: w, height: h)
        shrinkWork?.cancel()
        if now { panel.setFrame(target, display: true); return }
        let wide = max(target.width, panel.frame.width), tall = max(target.height, panel.frame.height)
        panel.setFrame(NSRect(x: (screen.frame.midX - wide / 2).rounded(), y: screen.frame.maxY - tall, width: wide, height: tall), display: true)
        let work = DispatchWorkItem { [weak panel] in MainActor.assumeIsolated { panel?.setFrame(target, display: true) } }
        shrinkWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.45, execute: work)
    }

    /// Where the pointer counts as being on the island. It always reaches up to the screen's edge, so an open card and the menu bar above it are one.
    var hot: NSRect {
        let s = model.size, w = isHandle ? reach : s.width, h = s.height + model.top
        return NSRect(x: screen.frame.midX - w / 2, y: screen.frame.maxY - h, width: w, height: h + 1)
    }

    fileprivate func pointerMoved() {
        // A handle is a thin target at the very edge. Being generous there would open it for every trip to a menu.
        let inside = (isHandle ? hot : hot.insetBy(dx: -4, dy: -4)).contains(NSEvent.mouseLocation)
        if inside {
            closeWork?.cancel(); closeWork = nil
            guard !model.isOpen, openWork == nil, Prefs.shared.island.openOnHover else { return }
            let work = DispatchWorkItem { [weak self] in MainActor.assumeIsolated {
                guard let self else { return }
                self.openWork = nil
                if self.hot.contains(NSEvent.mouseLocation) { self.open() }
            } }
            openWork = work
            DispatchQueue.main.asyncAfter(deadline: .now() + (isHandle ? 0.22 : 0.16), execute: work)
        } else {
            openWork?.cancel(); openWork = nil
            scheduleClose()
        }
    }

    fileprivate func clicked() { if !model.isOpen { open() } }

    func open(_ tab: IslandTab? = nil) {
        if let tab { model.tab = tab }
        owner?.opened(self)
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
        guard panel.isKeyWindow else { return false }
        return panel.firstResponder is NSTextView || (panel.firstResponder != nil && panel.firstResponder === IslandTerminal.shared.view)
    }

    func close() {
        model.isOpen = false
        model.dropping = false
        guard panel.isKeyWindow else { return }
        // Stepping out and back in gives the keyboard to the app in front again.
        panel.makeFirstResponder(nil)
        panel.orderOut(nil)
        panel.orderFrontRegardless()
    }

    fileprivate func fileDrag(entered: Bool) {
        if entered { closeWork?.cancel(); closeWork = nil; open(.shelf) } else { scheduleClose() }
        model.dropping = entered
    }

    fileprivate func dropped() { owner?.fileDragEnded() }
}

private final class IslandHost: ClickableHost<IslandView> {
    weak var unit: IslandUnit?
    private var area: NSTrackingArea?

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let area { removeTrackingArea(area) }
        let a = NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .mouseMoved, .activeAlways, .inVisibleRect], owner: self)
        addTrackingArea(a)
        area = a
    }
    override func mouseEntered(with event: NSEvent) { super.mouseEntered(with: event); unit?.pointerMoved() }
    override func mouseMoved(with event: NSEvent) { super.mouseMoved(with: event); unit?.pointerMoved() }
    override func mouseExited(with event: NSEvent) { super.mouseExited(with: event); unit?.pointerMoved() }
    override func mouseDown(with event: NSEvent) { unit?.clicked(); super.mouseDown(with: event) }

    private func files(_ info: NSDraggingInfo) -> [URL] {
        info.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
    }
    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation { unit?.fileDrag(entered: true); return .copy }
    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation { .copy }
    override func draggingExited(_ sender: NSDraggingInfo?) { unit?.fileDrag(entered: false) }
    override func prepareForDragOperation(_ sender: NSDraggingInfo) -> Bool { true }
    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        let urls = files(sender)
        SharedStore.shared.addToShelf(urls)
        unit?.fileDrag(entered: false)
        return !urls.isEmpty
    }
    override func draggingEnded(_ sender: NSDraggingInfo) { unit?.dropped() }
}
