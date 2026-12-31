import Foundation

// Golf: finding the hit in the sound of a take, the cut around it, and the four stills of a swing.
// Pure sums, no camera and no screen.

/// Listens to a take and keeps only how loud it was, in steps of 5 ms. The sound itself is never kept.
public struct HitFinder: Sendable {
    public static let step = 0.005
    /// How loud each step was (its loudest sample, 0…1). Step 0 begins at `origin` on the camera's clock.
    private(set) var levels: [Float] = []
    private var origin: Double?
    public init() {}

    /// Adds samples (−1…1) whose first one was heard at `time`, in seconds on any steady clock.
    public mutating func add(_ samples: UnsafeBufferPointer<Float>, rate: Double, at time: Double) {
        guard rate > 0, time.isFinite, !samples.isEmpty else { return }
        let origin = self.origin ?? time
        self.origin = origin
        for (i, v) in samples.enumerated() {
            let k = Int((time - origin + Double(i) / rate) / Self.step)
            // Two minutes at most; a clock that jumps must not fill the memory.
            guard k >= 0, k < 24_000 else { continue }
            if k >= levels.count { levels.append(contentsOf: repeatElement(0, count: k - levels.count + 1)) }
            levels[k] = max(levels[k], abs(v))
        }
    }

    /// Before this the app's own start tone is still in the air; nobody hits the ball that early.
    public static let quiet = 1.2
    /// From the ball to an iPhone about three metres away.
    static let travel = 0.008

    /// The hit, in seconds after `start` (the same clock as `add`); nil when nothing sounded like one.
    /// A hit is sudden (far louder than the moment before), and gone again at once. Of several, the loudest: his own
    /// ball is nearest to the iPhone.
    /// `length` is the film's: its last 0.3 s are left out, where a finger presses Stop on the iPhone itself.
    public func hit(from start: Double, length: Double = .infinity) -> Double? {
        guard let origin else { return nil }
        let first = max(Int((start + Self.quiet - origin) / Self.step), 60)
        guard levels.count > first + 30 else { return nil }
        let end = length.isFinite && length > 0 ? min(levels.count - 28, Int(max(0, start + min(length, 200) - 0.3 - origin) / Self.step)) : levels.count - 28
        guard end > first else { return nil }
        var best: (at: Int, level: Float)?
        for i in first..<end {
            let l = levels[i]
            guard l > 0.02, l > (best?.level ?? 0), l >= levels[i - 1], l >= levels[i + 1] else { continue }
            // The usual loudness of the 0.28 s that ended 20 ms ago.
            let before = levels[(i - 60)..<(i - 4)].sorted()[28]
            guard l > 6 * before else { continue }
            // 60 to 140 ms later it is quiet again: a voice or a tone is not.
            let after = levels[(i + 12)..<(i + 28)].reduce(0, +) / 16
            guard after < 0.35 * l else { continue }
            best = (i, l)
        }
        guard let best else { return nil }
        var i = best.at
        while i > 0, best.at - i < 3, levels[i - 1] > 0.3 * best.level { i -= 1 }
        return max(0, origin + Double(i) * Self.step - start - Self.travel)
    }
}

public enum Swing {
    /// What stays of a take: the swing up to the hit, and the follow-through.
    public static let before = 2.5, after = 1.7
    /// Puts the cut and the key moment of a clip around the hit. A hit outside the video changes nothing.
    /// Says whether it was cut.
    @discardableResult public static func cut(_ clip: inout Clip, at hit: Double) -> Bool {
        guard hit > 0, hit < clip.seconds else { return false }
        clip.moment = hit
        clip.trimStart = max(0, hit - before)
        clip.trimEnd = hit + after < clip.seconds - 0.05 ? hit + after : 0
        return true
    }
    /// Sets the key moment. Stills he had moved belong to the old one: after more than a small correction they are
    /// looked for again.
    public static func setMoment(_ clip: inout Clip, to t: Double) {
        if clip.moment.map({ abs($0 - t) > 0.1 }) ?? true { clip.stills = [] }
        clip.moment = t
    }

    /// The four stills of a swing.
    public enum Still: Int, CaseIterable, Identifiable, Sendable {
        case start, top, impact, finish
        public var id: Int { rawValue }
        public var title: String { switch self { case .start: "Start"; case .top: "Top"; case .impact: "Impact"; case .finish: "Finish" } }
    }

    /// Where the hands were at a time: x and y in the same unit.
    public struct Hands: Equatable, Sendable {
        public var time: Double, x: Double, y: Double
        public init(time: Double, x: Double, y: Double) { self.time = time; self.x = x; self.y = y }
    }

    /// Where the four stills stand, in seconds: what he set himself, else what the hands say, else the usual times
    /// around the impact. Always inside the played part and in their order (unless he set them otherwise).
    public static func stills(of clip: Clip, hands: [Hands] = []) -> [Double] {
        let r = Trim.range(of: clip), impact = Beside.moment(of: clip)
        func inside(_ t: Double, _ low: Double, _ high: Double) -> Double { min(max(t, low), max(low, high)) }
        if clip.stills.count == 3 { return [clip.stills[0], clip.stills[1], impact, clip.stills[2]].map { inside($0, 0, clip.seconds > 0 ? clip.seconds : .greatestFiniteMagnitude) } }
        let found = look(hands, impact: impact)
        let top = inside(found?.top ?? impact - 0.28, r.start, impact)
        let start = inside(found?.start ?? top - 0.85, r.start, top)
        let finish = inside(found?.finish ?? impact + 0.9, impact, r.end)
        return [start, top, impact, finish]
    }

    /// From the way of the hands. At the impact they are back where they started; the top is where they were furthest
    /// from there, the start is where they left it, the finish is where they come to rest.
    static func look(_ hands: [Hands], impact: Double) -> (start: Double, top: Double, finish: Double?)? {
        let all = hands.sorted { $0.time < $1.time }
        guard let at = all.min(by: { abs($0.time - impact) < abs($1.time - impact) }), abs(at.time - impact) < 0.15 else { return nil }
        // One picture where another hand was found must not count: hands get only a little further than in the
        // picture before or after.
        let away: [(t: Double, d: Double)] = all.indices.map { i in
            func d(_ k: Int) -> Double { let h = all[min(max(k, 0), all.count - 1)]; return hypot(h.x - at.x, h.y - at.y) }
            return (all[i].time, min(d(i), 1.4 * max(i > 0 ? d(i - 1) : 0, i + 1 < all.count ? d(i + 1) : 0)))
        }
        let back = away.filter { $0.t > impact - 2.2 && $0.t < impact - 0.05 }
        guard back.count >= 6, let top = back.max(by: { $0.d < $1.d }), top.d > 0.02 else { return nil }
        let start = back.last { $0.t < top.t && $0.d < 0.15 * top.d }?.t ?? back[0].t
        let through = away.filter { $0.t > impact + 0.15 }
        let far = through.map(\.d).max() ?? 0
        let finish = through.count >= 4 && far > 0.02 ? through.first { $0.d >= 0.96 * far }?.t : nil
        return (start, top.t, finish)
    }
}
