import SwiftUI

@MainActor @Observable
final class ClipPanelModel {
    var query = "" { didSet { if query != oldValue { selected = shown.first?.id; picked = [] } } }
    var kind: ClipKind? { didSet { if kind != oldValue { selected = shown.first?.id; picked = [] } } }
    var selected: UUID?
    var picked: Set<UUID> = []
    var changing = false
    var changeIndex = 0

    var shown: [ClipItem] {
        var list = ClipHistory.shared.items
        if let kind { list = list.filter { $0.kind == kind } }
        let (words, range) = ClipSearch.dates(in: query)
        if let range { list = list.filter { range.contains($0.date) } }
        let q = words.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return list }
        return list.enumerated().compactMap { i, item -> (Int, Int, ClipItem)? in
            // A hidden secret can't be found by its contents.
            let hay = item.secret ? (item.appName ?? "") : [item.text, item.title, item.appName ?? ""].joined(separator: " ")
            return ClipSearch.score(q, in: hay).map { ($0, i, item) }
        }
        .sorted { ($0.0, -$0.1) > ($1.0, -$1.1) }.map(\.2)
    }

    var current: ClipItem? { shown.first { $0.id == selected } }
    var changes: [(Transform, String)] { current.map { $0.kind == .image || $0.kind == .file ? [] : Transform.available(for: $0.text) } ?? [] }

    func move(_ n: Int, extend: Bool = false) {
        let list = shown
        guard !list.isEmpty else { return }
        let i = list.firstIndex { $0.id == selected } ?? -1
        let to = min(max(i + n, 0), list.count - 1)
        if extend, let s = selected { picked.formUnion([s, list[to].id]) } else if !extend { picked = [] }
        selected = list[to].id
    }

    func reset() { kind = nil; query = ""; picked = []; changing = false; selected = shown.first?.id }
}

@MainActor
final class ClipboardController: SillModule {
    let model = ClipPanelModel()
    private var panel: FloatingPanel?
    private var monitors: [Any] = []
    private var keyMonitors: [Any] = []
    private var tap = DoubleTap()
    private var running = false

    func start() {
        guard !running else { return }
        running = true
        ClipHistory.shared.start()
        prefsChanged()
    }

    func stop() {
        guard running else { return }
        running = false
        close()
        monitors.forEach(NSEvent.removeMonitor)
        monitors = []
        HotKeys.shared.clear("clipboard")
        ClipHistory.shared.stop()
    }

    func prefsChanged() {
        guard running else { return }
        HotKeys.shared.set("clipboard", [(KeyCombo(code: 9, control: true, command: true), { [weak self] in self?.toggle() })])
        monitors.forEach(NSEvent.removeMonitor)
        monitors = []
        tap = DoubleTap()
        guard let flag = Prefs.shared.clipboard.doubleTap.flag else { return }
        let see: (NSEvent) -> Void = { [weak self] e in
            MainActor.assumeIsolated {
                guard let self else { return }
                guard e.type == .flagsChanged else { self.tap.other(); return }
                let all = e.modifierFlags.intersection([.command, .option, .control, .shift, .function])
                if self.tap.flags(held: all.contains(flag), alone: all.subtracting(flag).isEmpty, at: e.timestamp) { self.toggle() }
            }
        }
        let mask: NSEvent.EventTypeMask = [.flagsChanged, .keyDown, .leftMouseDown, .rightMouseDown, .scrollWheel]
        monitors = [NSEvent.addGlobalMonitorForEvents(matching: mask, handler: see) as Any,
                    NSEvent.addLocalMonitorForEvents(matching: mask) { see($0); return $0 } as Any]
    }

    var isOpen: Bool { panel != nil }
    func toggle() { panel == nil ? open() : close() }

    func open() {
        guard panel == nil else { return }
        model.reset()
        let p = FloatingPanel(level: .modalPanel, takesKeys: true)
        p.contentView = ClickableHost(rootView: ClipPanelView(model: model, controller: self))
        p.onClose = { [weak self] in self?.close() }
        // Keeps the history out of screenshots and most screen sharing.
        p.sharingType = .none
        let screen = NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main
        let area = screen?.visibleFrame ?? .zero
        let size = CGSize(width: ClipPanelView.size.width + 80, height: ClipPanelView.size.height + 80)
        p.setFrame(NSRect(x: area.midX - size.width / 2, y: area.midY - size.height / 2 + area.height * 0.05, width: size.width, height: size.height), display: true)
        p.makeKeyAndOrderFront(nil)
        panel = p
        keyMonitors = [
            NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] e in
                MainActor.assumeIsolated { self?.key(e) ?? false } ? nil : e
            } as Any,
            NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in MainActor.assumeIsolated { self?.close() } } as Any
        ]
    }

    func close() {
        keyMonitors.forEach(NSEvent.removeMonitor)
        keyMonitors = []
        panel?.orderOut(nil)
        panel = nil
    }

    /// True when the key was used here.
    private func key(_ e: NSEvent) -> Bool {
        guard panel?.isKeyWindow == true else { return false }
        let m = e.modifierFlags.intersection([.command, .shift, .option, .control])
        switch (e.keyCode, m) {
        case (53, _):
            if model.changing { model.changing = false } else if !model.query.isEmpty { model.query = "" } else { close() }
        case (125, _): model.changing ? step(1) : model.move(1, extend: m.contains(.shift))
        case (126, _): model.changing ? step(-1) : model.move(-1, extend: m.contains(.shift))
        case (36, _), (76, _):
            if model.changing {
                let c = model.changes
                if c.indices.contains(model.changeIndex) { paste(text: c[model.changeIndex].1) }
            } else { pasteSelection(plain: m == .shift) }
        case (40, .command): model.changeIndex = 0; model.changing.toggle()
        case (35, .command): if let c = model.current { ClipHistory.shared.togglePin(c.id) }
        case (51, .command):
            let ids = model.picked.isEmpty ? Set([model.selected].compactMap { $0 }) : model.picked
            model.move(1)
            if ids.contains(model.selected ?? UUID()) { model.move(-1) }
            ClipHistory.shared.forget(ids)
            if model.current == nil { model.selected = model.shown.first?.id }
        case (8, .command):
            // Leave ⌘C to the search field when some of its text is selected.
            if let t = panel?.firstResponder as? NSTextView, t.selectedRange().length > 0 { return false }
            if let c = model.current { ClipHistory.shared.copy(c); close() }
        default:
            if m == .command, let n = e.charactersIgnoringModifiers.flatMap(Int.init), (1...9).contains(n) {
                let list = model.shown
                if list.indices.contains(n - 1) { paste(list[n - 1]) }
                return true
            }
            return false
        }
        return true
    }

    private func step(_ n: Int) { model.changeIndex = min(max(model.changeIndex + n, 0), max(model.changes.count - 1, 0)) }

    func pasteSelection(plain: Bool) {
        if model.picked.count > 1 {
            // Oldest first, the order they were copied in.
            let texts = model.shown.filter { model.picked.contains($0.id) && $0.kind != .image }.reversed().map(\.text)
            paste(text: texts.joined(separator: "\n"))
        } else if let c = model.current { paste(c, plain: plain) }
    }

    func paste(_ item: ClipItem, plain: Bool = false) { ClipHistory.shared.copy(item, plain: plain); finish() }
    func paste(text: String) { ClipHistory.shared.copyText(text); finish() }

    private func finish() {
        close()
        guard Permissions.shared.accessibility else {
            Signs.shared.post(Sign(symbol: "doc.on.clipboard", text: "Copied, press ⌘V"), seconds: 3)
            return
        }
        // Give the app a moment to get its keyboard back.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.06) { KeyCombo(code: 9, command: true).press() }
    }
}
