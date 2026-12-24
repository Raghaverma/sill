import SwiftUI

/// A window that floats over everything and never takes the front app away.
final class FloatingPanel: NSPanel {
    var takesKeys = false
    var onClose: (() -> Void)?
    override func performClose(_ sender: Any?) { onClose?() }
    override var canBecomeKey: Bool { takesKeys }
    override var canBecomeMain: Bool { false }

    init(level: NSWindow.Level, takesKeys: Bool = false) {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        self.takesKeys = takesKeys
        self.level = level
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        hidesOnDeactivate = false
        isMovable = false
        isReleasedWhenClosed = false
        animationBehavior = .none
        collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
    }

    // Lets the island and the Dock sit over the menu bar and the screen's edge.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
}

/// Answers the first click even though its window isn't in front.
class ClickableHost<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    required init(rootView: Content) {
        super.init(rootView: rootView)
        sizingOptions = []
    }
    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }
}

/// The glass card that opens over a Dock widget or under a menu bar item. One at a time.
@MainActor
final class CardPanel {
    static let shared = CardPanel()
    private var panel: FloatingPanel?
    private var monitors: [Any] = []
    private(set) var owner: String?
    private var closedAt: (owner: String, at: Date)?
    private var opensBelow = false

    /// `anchor` is in screen coordinates. The card opens above it, or below when `below` is set.
    func toggle<V: View>(_ owner: String, anchor: NSRect, below: Bool, @ViewBuilder content: () -> V) {
        // The click that closes a card also lands on its button; don't open it again.
        if let c = closedAt, c.owner == owner, Date().timeIntervalSince(c.at) < 0.25 { return }
        if self.owner == owner { close(); return }
        show(owner, anchor: anchor, below: below, content: content)
    }

    func show<V: View>(_ owner: String, anchor: NSRect, below: Bool, quietly: Bool = false, @ViewBuilder content: () -> V) {
        close()
        let p = FloatingPanel(level: .popUpMenu, takesKeys: true)
        p.onClose = { CardPanel.shared.close() }
        let host = ClickableHost(rootView: AnyView(content().modifier(CardChrome()).padding(24).fixedSize()
            .onGeometryChange(for: CGSize.self) { $0.size } action: { CardPanel.shared.fit($0, of: owner) }))
        host.sizingOptions = [.intrinsicContentSize]
        p.contentView = host
        let size = host.fittingSize
        let screen = NSScreen.screens.first { $0.frame.intersects(anchor) } ?? NSScreen.main
        let area = screen?.frame ?? .zero
        var x = anchor.midX - size.width / 2
        x = min(max(x, area.minX - 12), area.maxX - size.width + 12)
        let y = below ? anchor.minY - size.height + 18 : anchor.maxY - 14
        p.setFrame(NSRect(x: x, y: y, width: size.width, height: size.height), display: true)
        p.alphaValue = 0
        // A test mustn't take the keyboard from whoever is using the Mac.
        if quietly { p.orderFrontRegardless() } else { p.makeKeyAndOrderFront(nil) }
        NSAnimationContext.runAnimationGroup { $0.duration = 0.14; p.animator().alphaValue = 1 }
        panel = p
        opensBelow = below
        self.owner = owner
        monitors = [
            NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { _ in
                MainActor.assumeIsolated { CardPanel.shared.close() }
            } as Any,
            NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .keyDown]) { e in
                MainActor.assumeIsolated {
                    let shared = CardPanel.shared
                    if e.type == .keyDown {
                        if e.keyCode == 53 { shared.close(); return true }
                    } else if e.window !== shared.panel, e.window?.level != .popUpMenu {
                        shared.close()
                    }
                    return false
                } ? nil : e
            } as Any
        ]
    }

    /// Contents can arrive after the card opens. It grows away from what it's attached to.
    private func fit(_ size: CGSize, of who: String) {
        guard let p = panel, owner == who, abs(size.width - p.frame.width) > 0.5 || abs(size.height - p.frame.height) > 0.5 else { return }
        let f = p.frame
        p.setFrame(NSRect(x: f.midX - size.width / 2, y: opensBelow ? f.maxY - size.height : f.minY, width: size.width, height: size.height), display: true)
    }

    func close() {
        monitors.forEach(NSEvent.removeMonitor)
        monitors = []
        guard let p = panel else { return }
        if let owner { closedAt = (owner, Date()) }
        panel = nil
        owner = nil
        NSAnimationContext.runAnimationGroup({ $0.duration = 0.12; p.animator().alphaValue = 0 }, completionHandler: {
            p.orderOut(nil)
            // Taking the view away is what tells it to stop reading. A closed window alone doesn't.
            MainActor.assumeIsolated { (p.contentView as? ClickableHost<AnyView>)?.rootView = AnyView(EmptyView()) }
        })
    }
}

struct CardChrome: ViewModifier {
    func body(content: Content) -> some View {
        content.padding(16).glassEffect(.regular, in: .rect(cornerRadius: 24)).fixedSize()
    }
}
