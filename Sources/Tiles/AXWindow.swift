import AppKit

@_silgen_name("_AXUIElementGetWindow") private func _AXUIElementGetWindow(_ element: AXUIElement, _ id: UnsafeMutablePointer<CGWindowID>) -> AXError

/// Another app's window, moved through Accessibility. Frames have their origin at the top left of the main screen.
struct AXWindow {
    let element: AXUIElement

    static func get<T>(_ e: AXUIElement, _ key: String) -> T? {
        var v: AnyObject?
        return AXUIElementCopyAttributeValue(e, key as CFString, &v) == .success ? v as? T : nil
    }

    @MainActor static var front: AXWindow? {
        guard let app = NSWorkspace.shared.frontmostApplication else { return nil }
        let e = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetMessagingTimeout(e, 0.5)
        let w: AXUIElement? = get(e, kAXFocusedWindowAttribute) ?? get(e, kAXMainWindowAttribute)
        return w.map(AXWindow.init)
    }

    static func at(_ p: CGPoint) -> AXWindow? {
        let system = AXUIElementCreateSystemWide()
        AXUIElementSetMessagingTimeout(system, 0.3)
        var hit: AXUIElement?
        guard AXUIElementCopyElementAtPosition(system, Float(p.x), Float(p.y), &hit) == .success, let hit else { return nil }
        if get(hit, kAXRoleAttribute) == kAXWindowRole { return AXWindow(element: hit) }
        let w: AXUIElement? = get(hit, kAXWindowAttribute)
        return w.map(AXWindow.init)
    }

    var id: CGWindowID { var i = CGWindowID(0); _ = _AXUIElementGetWindow(element, &i); return i }

    var isStandard: Bool { Self.get(element, kAXSubroleAttribute) == kAXStandardWindowSubrole }
    var isFullScreen: Bool { Self.get(element, "AXFullScreen") ?? false }
    var canResize: Bool { var ok = DarwinBoolean(false); AXUIElementIsAttributeSettable(element, kAXSizeAttribute as CFString, &ok); return ok.boolValue }

    var frame: CGRect? {
        var p = CGPoint.zero, s = CGSize.zero
        guard let pv: AXValue = Self.get(element, kAXPositionAttribute), let sv: AXValue = Self.get(element, kAXSizeAttribute),
              AXValueGetValue(pv, .cgPoint, &p), AXValueGetValue(sv, .cgSize, &s) else { return nil }
        return CGRect(origin: p, size: s)
    }

    func setOrigin(_ p: CGPoint) { var p = p; if let v = AXValueCreate(.cgPoint, &p) { AXUIElementSetAttributeValue(element, kAXPositionAttribute as CFString, v) } }
    func setSize(_ s: CGSize) { var s = s; if let v = AXValueCreate(.cgSize, &s) { AXUIElementSetAttributeValue(element, kAXSizeAttribute as CFString, v) } }

    /// Size, place, size: a window moving to a smaller screen can only take its new size once it's there.
    func set(_ r: CGRect) { setSize(r.size); setOrigin(r.origin); setSize(r.size) }

    var app: AXUIElement? { var pid = pid_t(0); return AXUIElementGetPid(element, &pid) == .success ? AXUIElementCreateApplication(pid) : nil }
}

/// Moves a window on a short, calm curve. An app that can't keep up just gets the final place.
@MainActor
final class Glide {
    private var timer: Timer?
    private var finish: (() -> Void)?

    func move(_ w: AXWindow, to end: CGRect, animated: Bool) {
        finish?()
        // Chromium and some others animate on their own while this is on, and fight every step.
        let app = w.app
        let enhanced: Bool = app.flatMap { AXWindow.get($0, "AXEnhancedUserInterface") } ?? false
        if enhanced, let app { AXUIElementSetAttributeValue(app, "AXEnhancedUserInterface" as CFString, kCFBooleanFalse) }
        let done = {
            w.set(end)
            if enhanced, let app { AXUIElementSetAttributeValue(app, "AXEnhancedUserInterface" as CFString, kCFBooleanTrue) }
        }
        guard animated, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion, let start = w.frame, start != end else { done(); return }
        let began = CACurrentMediaTime(), length = 0.2
        finish = { [weak self] in self?.timer?.invalidate(); self?.timer = nil; self?.finish = nil; done() }
        let resizes = w.canResize
        let t = Timer(timeInterval: 1 / 60, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                let x = (CACurrentMediaTime() - began) / length
                if x >= 1 { self?.finish?(); return }
                let k = 1 - pow(1 - x, 3)
                func mix(_ a: CGFloat, _ b: CGFloat) -> CGFloat { (a + (b - a) * k).rounded() }
                let before = CACurrentMediaTime()
                w.setOrigin(CGPoint(x: mix(start.minX, end.minX), y: mix(start.minY, end.minY)))
                if resizes { w.setSize(CGSize(width: mix(start.width, end.width), height: mix(start.height, end.height))) }
                if CACurrentMediaTime() - before > 0.03 { self?.finish?() }
            }
        }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }
}
