import Foundation

// What can be measured on the stick figure. Pure sums on joints: x and y in parts of the picture
// (0,0 = top left), and the picture's shape (width ÷ height), so an angle is right in a tall and in a wide picture.
// 🚨 The picture is flat: an angle that points towards the camera looks smaller or larger than it is.

/// One joint in parts of the picture.
public struct BodyPoint: Equatable, Sendable {
    public var x: Double, y: Double
    public init(_ x: Double, _ y: Double) { self.x = x; self.y = y }
}

/// What was measured on one picture; nil where a joint was not seen. A straight knee or elbow is 180 degrees.
public struct BodyMeasures: Equatable, Sendable {
    public var leftKnee: Double?, rightKnee: Double?
    public var leftHip: Double?, rightHip: Double?
    public var leftElbow: Double?, rightElbow: Double?
    /// How far the upper body leans from upright, in degrees (0 = upright, 90 = lying); plus = to the right of the picture.
    public var lean: Double?
    /// Where the head is, in parts of the picture.
    public var head: BodyPoint?
    public init() {}
}

/// How far the head moved across the pictures of one clip, in per cent of the body's height.
public struct HeadMove: Equatable, Sendable {
    public var sideways: Double, upDown: Double
}

public enum PoseRules {
    public static func measures(_ joints: [String: BodyPoint], aspect: Double) -> BodyMeasures {
        var m = BodyMeasures()
        guard aspect > 0, aspect.isFinite else { return m }
        func angle(_ a: String, _ corner: String, _ b: String) -> Double? {
            guard let p = joints[a], let c = joints[corner], let q = joints[b] else { return nil }
            return degrees(p, c, q, aspect: aspect)
        }
        m.leftKnee = angle("leftHip", "leftKnee", "leftAnkle"); m.rightKnee = angle("rightHip", "rightKnee", "rightAnkle")
        m.leftHip = angle("leftShoulder", "leftHip", "leftKnee"); m.rightHip = angle("rightShoulder", "rightHip", "rightKnee")
        m.leftElbow = angle("leftShoulder", "leftElbow", "leftWrist"); m.rightElbow = angle("rightShoulder", "rightElbow", "rightWrist")
        if let top = joints["neck"], let low = joints["root"] {
            let across = (top.x - low.x) * aspect, up = low.y - top.y
            if hypot(across, up) > 0.0001 { m.lean = atan2(across, up) * 180 / .pi }
        }
        m.head = joints["nose"]
        return m
    }

    /// The angle at `corner`, 0 to 180 degrees; nil when two of the points lie on each other.
    static func degrees(_ a: BodyPoint, _ corner: BodyPoint, _ b: BodyPoint, aspect: Double) -> Double? {
        let ux = (a.x - corner.x) * aspect, uy = a.y - corner.y
        let vx = (b.x - corner.x) * aspect, vy = b.y - corner.y
        guard hypot(ux, uy) > 0.0001, hypot(vx, vy) > 0.0001 else { return nil }
        return abs(atan2(ux * vy - uy * vx, ux * vx + uy * vy)) * 180 / .pi
    }

    /// The body's height in parts of the picture's height, along the body (so a bent body counts in full):
    /// nose – neck – hips – knee – ankle, which is about nine tenths of a person. Nil when a part was not seen.
    static func bodyHeight(_ j: [String: BodyPoint], aspect: Double) -> Double? {
        func length(_ names: [String]) -> Double? {
            let p = names.compactMap { j[$0] }
            guard p.count == names.count else { return nil }
            return zip(p, p.dropFirst()).reduce(0) { $0 + hypot(($1.1.x - $1.0.x) * aspect, $1.1.y - $1.0.y) }
        }
        guard let upper = length(["nose", "neck", "root"]) else { return nil }
        let legs = [length(["leftHip", "leftKnee", "leftAnkle"]), length(["rightHip", "rightKnee", "rightAnkle"])].compactMap { $0 }
        guard let leg = legs.max() else { return nil }
        let sum = (upper + leg) / 0.9
        return sum > 0.01 ? sum : nil
    }

    /// Across all pictures: the head's furthest left to its furthest right, and highest to lowest. The tallest body
    /// seen is the measure, because a limb that points at the camera looks short. Only says something about the
    /// movement when the camera stood still.
    public static func headMove(_ pictures: [[String: BodyPoint]], aspect: Double) -> HeadMove? {
        let heads = pictures.compactMap { $0["nose"] }
        guard aspect > 0, aspect.isFinite, heads.count >= 2,
              let tall = pictures.compactMap({ bodyHeight($0, aspect: aspect) }).max(),
              let l = heads.map(\.x).min(), let r = heads.map(\.x).max(),
              let t = heads.map(\.y).min(), let b = heads.map(\.y).max() else { return nil }
        return HeadMove(sideways: (r - l) * aspect / tall * 100, upDown: (b - t) / tall * 100)
    }

    /// The measurements of one picture in words; empty when nothing was seen.
    public static func words(_ m: BodyMeasures) -> String {
        var out: [String] = []
        func add(_ name: String, _ v: Double?) { if let v { out.append("\(name) \(Int(v.rounded()))°") } }
        add("left knee", m.leftKnee); add("right knee", m.rightKnee)
        add("left hip", m.leftHip); add("right hip", m.rightHip)
        add("left elbow", m.leftElbow); add("right elbow", m.rightElbow)
        if let lean = m.lean {
            let n = Int(abs(lean).rounded())
            out.append(n == 0 ? "upper body upright" : "upper body leans \(n)° from upright to the \(lean > 0 ? "right" : "left") of the picture")
        }
        if let h = m.head { out.append("head \(Int((h.x * 100).rounded()))% from the left and \(Int((h.y * 100).rounded()))% from the top") }
        return out.joined(separator: ", ")
    }

    public static func words(_ h: HeadMove) -> String {
        "Across the pictures the head moved \(Int(h.sideways.rounded()))% of the body's height sideways and \(Int(h.upDown.rounded()))% up and down."
    }
}
