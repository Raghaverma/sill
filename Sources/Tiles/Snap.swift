import CoreGraphics

/// Every place Tiles can put a window. Rectangles here have their origin at the top left, as Accessibility does.
enum Snap: String, Codable, CaseIterable, Identifiable {
    case leftHalf, rightHalf, centerHalf, topHalf, bottomHalf
    case topLeft, topRight, bottomLeft, bottomRight
    case firstThird, centerThird, lastThird, firstTwoThirds, centerTwoThirds, lastTwoThirds
    case firstFourth, secondFourth, thirdFourth, lastFourth, firstThreeFourths, centerThreeFourths, lastThreeFourths
    case topLeftSixth, topCenterSixth, topRightSixth, bottomLeftSixth, bottomCenterSixth, bottomRightSixth
    case maximize, almostMaximize, maximizeHeight, maximizeWidth, larger, smaller
    case center, restore, moveLeft, moveRight, moveUp, moveDown, nextDisplay, previousDisplay

    var id: String { rawValue }

    var title: String {
        switch self {
        case .leftHalf: "Left half"; case .rightHalf: "Right half"; case .centerHalf: "Centre half"; case .topHalf: "Top half"; case .bottomHalf: "Bottom half"
        case .topLeft: "Top left"; case .topRight: "Top right"; case .bottomLeft: "Bottom left"; case .bottomRight: "Bottom right"
        case .firstThird: "First third"; case .centerThird: "Centre third"; case .lastThird: "Last third"
        case .firstTwoThirds: "First two thirds"; case .centerTwoThirds: "Centre two thirds"; case .lastTwoThirds: "Last two thirds"
        case .firstFourth: "First fourth"; case .secondFourth: "Second fourth"; case .thirdFourth: "Third fourth"; case .lastFourth: "Last fourth"
        case .firstThreeFourths: "First three fourths"; case .centerThreeFourths: "Centre three fourths"; case .lastThreeFourths: "Last three fourths"
        case .topLeftSixth: "Top left sixth"; case .topCenterSixth: "Top centre sixth"; case .topRightSixth: "Top right sixth"
        case .bottomLeftSixth: "Bottom left sixth"; case .bottomCenterSixth: "Bottom centre sixth"; case .bottomRightSixth: "Bottom right sixth"
        case .maximize: "Maximise"; case .almostMaximize: "Almost maximise"; case .maximizeHeight: "Full height"; case .maximizeWidth: "Full width"
        case .larger: "Larger"; case .smaller: "Smaller"; case .center: "Centre"; case .restore: "Put back"
        case .moveLeft: "Move to left edge"; case .moveRight: "Move to right edge"; case .moveUp: "Move to top edge"; case .moveDown: "Move to bottom edge"
        case .nextDisplay: "Next display"; case .previousDisplay: "Previous display"
        }
    }

    static let groups: [(String, [Snap])] = [
        ("Halves", [.leftHalf, .rightHalf, .centerHalf, .topHalf, .bottomHalf]),
        ("Corners", [.topLeft, .topRight, .bottomLeft, .bottomRight]),
        ("Thirds", [.firstThird, .centerThird, .lastThird, .firstTwoThirds, .centerTwoThirds, .lastTwoThirds]),
        ("Fourths", [.firstFourth, .secondFourth, .thirdFourth, .lastFourth, .firstThreeFourths, .centerThreeFourths, .lastThreeFourths]),
        ("Sixths", [.topLeftSixth, .topCenterSixth, .topRightSixth, .bottomLeftSixth, .bottomCenterSixth, .bottomRightSixth]),
        ("Size", [.maximize, .almostMaximize, .maximizeHeight, .maximizeWidth, .larger, .smaller]),
        ("Place", [.center, .restore, .moveLeft, .moveRight, .moveUp, .moveDown, .nextDisplay, .previousDisplay])
    ]

    static let defaultShortcuts: [Snap: KeyCombo] = {
        func k(_ c: Int, _ cmd: Bool = false) -> KeyCombo { KeyCombo(code: c, control: true, option: true, command: cmd) }
        return [.leftHalf: k(123), .rightHalf: k(124), .topHalf: k(126), .bottomHalf: k(125),
                .topLeft: k(32), .topRight: k(34), .bottomLeft: k(38), .bottomRight: k(40),
                .firstThird: k(2), .centerThird: k(3), .lastThird: k(5), .firstTwoThirds: k(14), .centerTwoThirds: k(15), .lastTwoThirds: k(17),
                .maximize: k(36), .center: k(8), .restore: k(51), .larger: k(24), .smaller: k(27),
                .nextDisplay: k(124, true), .previousDisplay: k(123, true)]
    }()

    /// Fractions of the screen: x, y, width, height. Nil for places that depend on the window's own size.
    private var unit: (CGFloat, CGFloat, CGFloat, CGFloat)? {
        let t: CGFloat = 1 / 3, f: CGFloat = 1 / 4
        return switch self {
        case .leftHalf: (0, 0, 0.5, 1); case .rightHalf: (0.5, 0, 0.5, 1); case .centerHalf: (0.25, 0, 0.5, 1)
        case .topHalf: (0, 0, 1, 0.5); case .bottomHalf: (0, 0.5, 1, 0.5)
        case .topLeft: (0, 0, 0.5, 0.5); case .topRight: (0.5, 0, 0.5, 0.5); case .bottomLeft: (0, 0.5, 0.5, 0.5); case .bottomRight: (0.5, 0.5, 0.5, 0.5)
        case .firstThird: (0, 0, t, 1); case .centerThird: (t, 0, t, 1); case .lastThird: (2 * t, 0, t, 1)
        case .firstTwoThirds: (0, 0, 2 * t, 1); case .centerTwoThirds: (t / 2, 0, 2 * t, 1); case .lastTwoThirds: (t, 0, 2 * t, 1)
        case .firstFourth: (0, 0, f, 1); case .secondFourth: (f, 0, f, 1); case .thirdFourth: (2 * f, 0, f, 1); case .lastFourth: (3 * f, 0, f, 1)
        case .firstThreeFourths: (0, 0, 3 * f, 1); case .centerThreeFourths: (f / 2, 0, 3 * f, 1); case .lastThreeFourths: (f, 0, 3 * f, 1)
        case .topLeftSixth: (0, 0, t, 0.5); case .topCenterSixth: (t, 0, t, 0.5); case .topRightSixth: (2 * t, 0, t, 0.5)
        case .bottomLeftSixth: (0, 0.5, t, 0.5); case .bottomCenterSixth: (t, 0.5, t, 0.5); case .bottomRightSixth: (2 * t, 0.5, t, 0.5)
        case .maximize: (0, 0, 1, 1); case .almostMaximize: (0.05, 0.05, 0.9, 0.9)
        default: nil
        }
    }

    var cycles: Bool { [.leftHalf, .rightHalf, .topHalf, .bottomHalf, .topLeft, .topRight, .bottomLeft, .bottomRight].contains(self) }

    /// Where the window goes. `step` counts repeats of the same shortcut: a half, then two thirds, then a third.
    func rect(in a: CGRect, from w: CGRect, step: Int = 0, gap: CGFloat = 0) -> CGRect? {
        if var (x, y, dx, dy) = unit {
            if cycles {
                let sizes: [CGFloat] = [1 / 2, 2 / 3, 1 / 3]
                let size = sizes[step % 3]
                if self == .topHalf || self == .bottomHalf {
                    dy = size
                    if y > 0 { y = 1 - size }
                } else {
                    dx = size
                    if x > 0 { x = 1 - size }
                }
            }
            // Round the edges, not the sizes, so neighbours always meet.
            let l = (a.minX + a.width * x).rounded(), r = (a.minX + a.width * (x + dx)).rounded()
            let t = (a.minY + a.height * y).rounded(), b = (a.minY + a.height * (y + dy)).rounded()
            let out = CGRect(x: l, y: t, width: r - l, height: b - t)
            guard gap > 0, self != .almostMaximize else { return out }
            // A full gap at the screen's edges and half of one between windows.
            func pad(_ edge: Bool) -> CGFloat { edge ? gap : gap / 2 }
            let pl = pad(x < 0.001), pr = pad(x + dx > 0.999), pt = pad(y < 0.001), pb = pad(y + dy > 0.999)
            return CGRect(x: out.minX + pl, y: out.minY + pt, width: out.width - pl - pr, height: out.height - pt - pb)
        }
        func centred(_ s: CGSize) -> CGRect {
            let s = CGSize(width: min(s.width, a.width), height: min(s.height, a.height))
            return CGRect(x: (a.midX - s.width / 2).rounded(), y: (a.midY - s.height / 2).rounded(), width: s.width, height: s.height)
        }
        switch self {
        case .maximizeHeight: return CGRect(x: w.minX, y: a.minY, width: w.width, height: a.height)
        case .maximizeWidth: return CGRect(x: a.minX, y: w.minY, width: a.width, height: w.height)
        case .larger, .smaller:
            let d = a.width * (self == .larger ? 0.06 : -0.06)
            let size = CGSize(width: min(max(w.width + d, 320), a.width), height: min(max(w.height + d * a.height / a.width, 220), a.height))
            let x = min(max(w.midX - size.width / 2, a.minX), a.maxX - size.width), y = min(max(w.midY - size.height / 2, a.minY), a.maxY - size.height)
            return CGRect(x: x.rounded(), y: y.rounded(), width: size.width.rounded(), height: size.height.rounded())
        case .center: return centred(w.size)
        case .moveLeft: return CGRect(x: a.minX + gap, y: w.minY, width: w.width, height: w.height)
        case .moveRight: return CGRect(x: a.maxX - w.width - gap, y: w.minY, width: w.width, height: w.height)
        case .moveUp: return CGRect(x: w.minX, y: a.minY + gap, width: w.width, height: w.height)
        case .moveDown: return CGRect(x: w.minX, y: a.maxY - w.height - gap, width: w.width, height: w.height)
        default: return nil
        }
    }

    /// The same share of another screen.
    static func carry(_ w: CGRect, from a: CGRect, to b: CGRect) -> CGRect {
        let sx = b.width / a.width, sy = b.height / a.height
        let size = CGSize(width: min(w.width * sx, b.width), height: min(w.height * sy, b.height))
        let x = min(max(b.minX + (w.minX - a.minX) * sx, b.minX), b.maxX - size.width)
        let y = min(max(b.minY + (w.minY - a.minY) * sy, b.minY), b.maxY - size.height)
        return CGRect(x: x.rounded(), y: y.rounded(), width: size.width.rounded(), height: size.height.rounded())
    }

    /// The place for a window dropped at a screen's edge. `p` and `s` have their origin at the top left.
    static func edge(_ p: CGPoint, in s: CGRect) -> Snap? {
        let near: CGFloat = 6, corner: CGFloat = min(110, s.height * 0.16)
        let l = p.x <= s.minX + near, r = p.x >= s.maxX - near, t = p.y <= s.minY + near, b = p.y >= s.maxY - near
        guard l || r || t || b else { return nil }
        let high = p.y < s.minY + corner, low = p.y > s.maxY - corner, west = p.x < s.minX + corner, east = p.x > s.maxX - corner
        if (l && high) || (t && west) { return .topLeft }
        if (r && high) || (t && east) { return .topRight }
        if (l && low) || (b && west) { return .bottomLeft }
        if (r && low) || (b && east) { return .bottomRight }
        if l { return .leftHalf }
        if r { return .rightHalf }
        if t { return .maximize }
        let x = (p.x - s.minX) / s.width
        return x < 1 / 3 ? .firstThird : x < 2 / 3 ? .centerThird : .lastThird
    }
}
