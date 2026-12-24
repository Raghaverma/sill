import CoreGraphics
import Foundation

/// Compares a drawing with the shapes it knows. It would rather say nothing than guess.
enum StrokeMatcher {
    static let count = 48
    static let accept = 0.115
    static let margin = 0.02

    static let circle: [CGPoint] = (0...40).map { let a = Double($0) / 40 * 2 * .pi; return CGPoint(x: 0.5 + 0.4 * sin(a), y: 0.5 + 0.4 * cos(a)) }
    static let tick = [CGPoint(x: 0.1, y: 0.5), CGPoint(x: 0.35, y: 0.15), CGPoint(x: 0.9, y: 0.9)]
    static let zed = [CGPoint(x: 0.15, y: 0.9), CGPoint(x: 0.85, y: 0.9), CGPoint(x: 0.15, y: 0.1), CGPoint(x: 0.85, y: 0.1)]

    static func match(_ stroke: [CGPoint], in shapes: [PadShape]) -> PadShape? {
        guard length(stroke) > 0.25, let s = normal(stroke) else { return nil }
        let ranked = shapes.compactMap { shape in shape.samples.compactMap { normal($0).map { distance(s, $0) } }.min().map { (shape, $0) } }.sorted { $0.1 < $1.1 }
        guard let best = ranked.first, best.1 < accept else { return nil }
        if ranked.count > 1, ranked[1].1 - best.1 < margin { return nil }
        return best.0
    }

    /// A known shape that a new one would be mistaken for.
    static func clash(_ stroke: [CGPoint], in shapes: [PadShape]) -> PadShape? {
        guard let s = normal(stroke) else { return nil }
        return shapes.first { $0.samples.contains { normal($0).map { distance(s, $0) < accept * 0.8 } ?? false } }
    }

    struct Normal { var points: [CGPoint]; var closed: Bool }

    static func length(_ p: [CGPoint]) -> CGFloat { zip(p, p.dropFirst()).reduce(0) { $0 + hypot($1.1.x - $1.0.x, $1.1.y - $1.0.y) } }

    /// Evenly spaced points, centred, with the longer side one unit. The proportions stay, so a line is never a square.
    static func normal(_ raw: [CGPoint]) -> Normal? {
        guard raw.count > 1 else { return nil }
        let total = length(raw)
        guard total > 0.0001 else { return nil }
        let step = total / CGFloat(count - 1)
        var out = [raw[0]], carried: CGFloat = 0, prev = raw[0], i = 1
        while i < raw.count, out.count < count {
            let d = hypot(raw[i].x - prev.x, raw[i].y - prev.y)
            if d > 0, carried + d >= step {
                let t = (step - carried) / d
                prev = CGPoint(x: prev.x + t * (raw[i].x - prev.x), y: prev.y + t * (raw[i].y - prev.y))
                out.append(prev)
                carried = 0
            } else { carried += d; prev = raw[i]; i += 1 }
        }
        while out.count < count { out.append(raw[raw.count - 1]) }
        let xs = out.map(\.x), ys = out.map(\.y)
        let size = max(xs.max()! - xs.min()!, ys.max()! - ys.min()!)
        guard size > 0.0001 else { return nil }
        let cx = xs.reduce(0, +) / CGFloat(count), cy = ys.reduce(0, +) / CGFloat(count)
        let pts = out.map { CGPoint(x: ($0.x - cx) / size, y: ($0.y - cy) / size) }
        return Normal(points: pts, closed: hypot(pts[0].x - pts[count - 1].x, pts[0].y - pts[count - 1].y) < 0.28)
    }

    /// The mean gap between two drawings. Closed shapes may start anywhere and go either way round.
    static func distance(_ a: Normal, _ b: Normal) -> Double {
        guard a.closed == b.closed else { return 1 }
        var best = Double.infinity
        let shifts = a.closed ? Array(stride(from: 0, to: count, by: 3)) : [0]
        let ways = a.closed ? [b.points, b.points.reversed()] : [b.points]
        for way in ways {
            for shift in shifts {
                for turn in [-0.25, -0.12, 0, 0.12, 0.25] {
                    let c = cos(turn), s = sin(turn)
                    var sum = 0.0
                    for i in 0..<count {
                        let p = a.points[i], q = way[(i + shift) % count]
                        sum += hypot(p.x * c - p.y * s - q.x, p.x * s + p.y * c - q.y)
                        if sum / Double(count) > best { break }
                    }
                    best = min(best, sum / Double(count))
                }
            }
        }
        return best
    }
}
