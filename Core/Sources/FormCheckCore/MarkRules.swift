import Foundation

/// A spot on the picture, in parts of it: x and y from 0 (left, top) to 1 (right, bottom).
public struct MarkPoint: Equatable, Sendable {
    public var x: Double, y: Double
    public init(_ x: Double, _ y: Double) { self.x = x; self.y = y }
    /// The same spot, kept inside the picture (a number that is no number becomes 0, so a clip can always be saved).
    public var inside: MarkPoint { MarkPoint(Self.keep(x), Self.keep(y)) }
    private static func keep(_ v: Double) -> Double { v.isFinite ? min(max(v, 0), 1) : 0 }
}

/// The rules of drawing on a clip. No screen here.
/// `aspect` is the picture's width divided by its height. A tenth of the width and a tenth of the height are not equally
/// long, so every length and angle is measured in the picture's real shape. Lengths are in parts of the picture's HEIGHT.
public enum MarkRules {
    /// Freehand: points closer than this are dropped, and a stroke never keeps more than this many.
    public static let freeGap = 0.006
    public static let freeCap = 200

    // MARK: Points

    public static func points(_ m: Mark) -> [MarkPoint] {
        stride(from: 0, to: m.points.count - 1, by: 2).map { MarkPoint(m.points[$0], m.points[$0 + 1]) }
    }
    public static func flat(_ p: [MarkPoint]) -> [Double] { p.flatMap { [$0.x, $0.y] } }

    private static func shape(_ aspect: Double) -> Double { aspect.isFinite && aspect > 0 ? aspect : 1 }

    public static func distance(_ a: MarkPoint, _ b: MarkPoint, aspect: Double) -> Double {
        hypot((a.x - b.x) * shape(aspect), a.y - b.y)
    }

    // MARK: Measures

    /// The angle at the corner (the second of three points), 0…180 whole degrees; nil when a leg has no length.
    public static func degrees(_ p: [MarkPoint], aspect: Double) -> Int? {
        guard p.count >= 3 else { return nil }
        let k = shape(aspect)
        let ax = (p[0].x - p[1].x) * k, ay = p[0].y - p[1].y
        let bx = (p[2].x - p[1].x) * k, by = p[2].y - p[1].y
        guard hypot(ax, ay) > 1e-9, hypot(bx, by) > 1e-9 else { return nil }
        return Int((abs(atan2(ax * by - ay * bx, ax * bx + ay * by)) * 180 / .pi).rounded())
    }
    /// "152°"
    public static func degreesText(_ d: Int) -> String { "\(d)°" }

    /// A circle's radius (centre to the point on the ring), in parts of the picture's height.
    public static func radius(_ p: [MarkPoint], aspect: Double) -> Double {
        p.count >= 2 ? distance(p[0], p[1], aspect: aspect) : 0
    }

    // MARK: What is under the finger

    /// How far a spot is from a mark's stroke; nil for a mark without points.
    public static func distance(from p: MarkPoint, to m: Mark, aspect: Double) -> Double? {
        let q = points(m)
        guard let first = q.first else { return nil }
        guard q.count > 1 else { return distance(p, first, aspect: aspect) }
        if m.knownKind == .circle { return abs(distance(p, first, aspect: aspect) - radius(q, aspect: aspect)) }
        return zip(q, q.dropFirst()).map { toSegment(p, $0, $1, aspect: aspect) }.min()
    }

    private static func toSegment(_ p: MarkPoint, _ a: MarkPoint, _ b: MarkPoint, aspect: Double) -> Double {
        let k = shape(aspect)
        let dx = (b.x - a.x) * k, dy = b.y - a.y, px = (p.x - a.x) * k, py = p.y - a.y
        let long = dx * dx + dy * dy
        let t = long > 0 ? min(max((px * dx + py * dy) / long, 0), 1) : 0
        return hypot(px - t * dx, py - t * dy)
    }

    /// The marks within `tolerance` of a spot, the nearest first; equally near = the newest first.
    public static func hits(_ marks: [Mark], at p: MarkPoint, aspect: Double, tolerance: Double) -> [String] {
        var near: [(index: Int, away: Double)] = []
        for (i, m) in marks.enumerated() {
            if let d = distance(from: p, to: m, aspect: aspect), d <= tolerance { near.append((i, d)) }
        }
        near.sort { a, b in a.away == b.away ? a.index > b.index : a.away < b.away }
        return near.map { marks[$0.index].id }
    }

    /// The points that can be taken hold of. A freehand stroke has none: it moves as a whole.
    public static func handles(_ m: Mark) -> [MarkPoint] { m.knownKind == .free ? [] : points(m) }

    /// Which handle is under a spot, the nearest first; equally near = the later one (a tiny circle can grow again).
    public static func handle(of m: Mark, at p: MarkPoint, aspect: Double, tolerance: Double) -> Int? {
        var best: Int?
        var away = tolerance
        for (i, h) in handles(m).enumerated() {
            let d = distance(p, h, aspect: aspect)
            if d <= away { best = i; away = d }
        }
        return best
    }

    // MARK: Moving

    /// The whole mark moved; it stops at the picture's edge and keeps its shape.
    public static func moved(_ m: Mark, dx: Double, dy: Double) -> Mark {
        let p = points(m).map(\.inside)
        guard let x0 = p.map(\.x).min(), let x1 = p.map(\.x).max(),
              let y0 = p.map(\.y).min(), let y1 = p.map(\.y).max(), dx.isFinite, dy.isFinite else { return m }
        let mx = min(max(dx, -x0), 1 - x1), my = min(max(dy, -y0), 1 - y1)
        var out = m
        out.points = flat(p.map { MarkPoint($0.x + mx, $0.y + my).inside })
        return out
    }

    /// One point moved to a new spot inside the picture. A circle's centre takes the whole circle along.
    public static func movedPoint(_ m: Mark, _ index: Int, to spot: MarkPoint) -> Mark {
        var p = points(m)
        guard p.indices.contains(index) else { return m }
        if m.knownKind == .circle, index == 0 { return moved(m, dx: spot.x - p[0].x, dy: spot.y - p[0].y) }
        p[index] = spot.inside
        var out = m
        out.points = flat(p)
        return out
    }

    // MARK: Finishing a stroke

    /// A freehand stroke with fewer points: none closer than `gap` to the one before, at most `cap`; both ends stay.
    public static func thinned(_ p: [MarkPoint], aspect: Double, gap: Double = freeGap, cap: Int = freeCap) -> [MarkPoint] {
        guard p.count > 2, let first = p.first, let last = p.last else { return p }
        var out = [first]
        for q in p.dropFirst().dropLast() where distance(q, out[out.count - 1], aspect: aspect) >= gap { out.append(q) }
        if out.count > 1, distance(last, out[out.count - 1], aspect: aspect) < gap { out.removeLast() }
        out.append(last)
        guard cap >= 2, out.count > cap else { return out }
        return (0..<cap).map { out[$0 * (out.count - 1) / (cap - 1)] }
    }

    /// Held still = straight: a line from the first to the last point.
    public static func straightened(_ p: [MarkPoint]) -> [MarkPoint] {
        guard p.count > 2, let first = p.first, let last = p.last else { return p }
        return [first, last]
    }

    /// The points to keep when a stroke ends; nil = too short, nothing is made.
    /// `held`: the finger rested at the end, so a freehand stroke becomes straight (a closed loop stays as drawn).
    public static func finished(_ kind: MarkKind, _ p: [MarkPoint], aspect: Double, held: Bool = false, shortest: Double) -> [MarkPoint]? {
        let p = p.map(\.inside)
        guard let first = p.first, let last = p.last, p.count >= 2 else { return nil }
        switch kind {
        case .line, .arrow, .circle:
            return distance(first, last, aspect: aspect) >= shortest ? [first, last] : nil
        case .angle:
            guard p.count >= 3, distance(p[0], p[1], aspect: aspect) >= shortest, distance(p[1], p[2], aspect: aspect) >= shortest else { return nil }
            return Array(p.prefix(3))
        case .free:
            guard p.contains(where: { distance(first, $0, aspect: aspect) >= shortest }) else { return nil }
            if held, distance(first, last, aspect: aspect) >= shortest { return straightened(p) }
            return thinned(p, aspect: aspect)
        }
    }
}
