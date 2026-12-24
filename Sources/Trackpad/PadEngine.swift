import CoreGraphics

struct PadTouch: Equatable { var id: Int32; var x: CGFloat; var y: CGFloat }

/// Turns touches into slides, presses and drawings. Origin at the bottom left, both sides 0 to 1. Holds no system code, so it can be tested.
struct PadEngine {
    enum Side: Equatable { case left, right, bottom }
    enum Zone: Equatable { case slider(Side), button(Int), draw }
    enum Output: Equatable {
        case slide(Side, CGFloat)
        case press(Int)
        case drew([CGPoint])
        case tick
    }

    static let edge: CGFloat = 0.11
    static let top: CGFloat = 0.80
    /// Trackpads are wider than tall; shapes are matched in real proportions.
    static let aspect: CGFloat = 1.55

    private(set) var zone: Zone?
    private(set) var path: [CGPoint] = []
    private var finger: Int32 = -1
    private var last = CGPoint.zero
    private var spoiled = false

    static func zone(at p: CGPoint, in l: PadLayout) -> Zone {
        if p.x < edge, l.left != .off { return .slider(.left) }
        if p.x > 1 - edge, l.right != .off { return .slider(.right) }
        if p.y < 0.14, l.bottom != .off { return .slider(.bottom) }
        if p.y > top, !l.buttons.isEmpty { return .button(button(at: p, in: l)) }
        return .draw
    }

    static func button(at p: CGPoint, in l: PadLayout) -> Int {
        let from = l.left == .off ? 0 : edge, to = l.right == .off ? 1 : 1 - edge
        return min(max(Int((p.x - from) / (to - from) * CGFloat(l.buttons.count)), 0), l.buttons.count - 1)
    }

    /// True while the finger moving is Sill's business and the pointer should hold still.
    var holdsPointer: Bool { zone != nil && !spoiled }
    /// A click on a slider or button is swallowed. One in the middle is the Mac's own.
    var holdsClick: Bool { if let zone, zone != .draw, !spoiled { true } else { false } }

    mutating func reset() { zone = nil; path = []; finger = -1; spoiled = false }

    mutating func touches(_ t: [PadTouch], in l: PadLayout) -> [Output] {
        // A second finger means scrolling or a gesture: let go until every finger is up.
        if t.count > 1 { zone = nil; path = []; spoiled = true; return [] }
        guard let f = t.first else {
            defer { reset() }
            guard !spoiled, let zone else { return [] }
            switch zone {
            case .button(let i): return Self.zone(at: last, in: l) == zone || last.y > Self.top - 0.08 ? [.press(i)] : []
            case .draw: return StrokeMatcher.length(path) > 0.25 ? [.drew(path)] : []
            case .slider: return []
            }
        }
        guard !spoiled else { return [] }
        let p = CGPoint(x: f.x, y: f.y)
        guard f.id == finger else {
            finger = f.id
            last = p
            zone = Self.zone(at: p, in: l)
            path = zone == .draw ? [CGPoint(x: p.x * Self.aspect, y: p.y)] : []
            if case .button = zone { return [.tick] }
            return []
        }
        defer { last = p }
        switch zone {
        case .slider(let side):
            let d = side == .bottom ? p.x - last.x : p.y - last.y
            return d == 0 ? [] : [.slide(side, d)]
        case .button(let i):
            // Sliding along the row moves to the next button.
            guard p.y > Self.top - 0.08 else { return [] }
            let now = Self.button(at: p, in: l)
            if now != i { zone = .button(now); return [.tick] }
            return []
        case .draw:
            if let e = path.last, hypot(p.x * Self.aspect - e.x, p.y - e.y) > 0.006 { path.append(CGPoint(x: p.x * Self.aspect, y: p.y)) }
            return []
        case nil: return []
        }
    }
}
