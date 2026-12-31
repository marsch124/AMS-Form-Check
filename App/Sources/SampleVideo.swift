import Foundation
import CoreGraphics
import AVFoundation
#if canImport(UIKit)
import UIKit
#else
import AppKit
#endif

// The invented sample clips for pictures, tests and the `-demo` start: a drawn figure that moves.
// Names used by the sample data: "golf-a", "golf-b", "swim-a", "run-a". Nobody real is ever shown.
// The figure is worked out once (`Figure`); the video draws it and `pose` hands out its joints, so both always match.
enum SampleVideo {
    /// 🚨 Raise this when the drawing changes: the videos kept on the device are then made again.
    static let version = 1
    static let size = CGSize(width: 540, height: 720)
    static let length = 3.0, rate = 60

    /// The drawn video for a sample name (made once, kept in the caches folder); nil when it cannot be made.
    static func url(_ name: String) async -> URL? {
        guard ["golf-a", "golf-b", "swim-a", "run-a"].contains(name) else { return nil }
        return await Maker.shared.url(name)
    }
    /// Where the drawn figure's joints are at a time — the very figure the video shows, so the stick figure
    /// can be laid over a sample clip without looking for a body.
    static func pose(_ name: String, at seconds: Double) -> Pose {
        Pose(joints: figure(name, seconds).joints.mapValues { CGPoint(x: $0.x / Figure.wide, y: $0.y) })
    }

    /// One picture of the sample, drawn directly.
    static func picture(_ name: String, at seconds: Double) -> CGImage? {
        guard let c = CGContext(data: nil, width: Int(size.width), height: Int(size.height), bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
        else { return nil }
        draw(name, seconds, in: c)
        return c.makeImage()
    }
    /// The drawn body as a white patch on black, for the outline of last time.
    static func shadow(_ name: String, at seconds: Double) -> CGImage? {
        let w = Int(size.width), h = Int(size.height), f = figure(name, seconds)
        guard let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return nil }
        c.setFillColor(gray: 0, alpha: 1); c.fill(CGRect(x: 0, y: 0, width: w, height: h))
        c.translateBy(x: 0, y: CGFloat(h)); c.scaleBy(x: CGFloat(h), y: -CGFloat(h))
        c.setLineCap(.round); c.setLineJoin(.round)
        c.setStrokeColor(gray: 1, alpha: 1); c.setFillColor(gray: 1, alpha: 1)
        func line(_ names: [String], _ thick: Double) { c.setLineWidth(thick); c.addLines(between: names.map { f[$0] }); c.strokePath() }
        for s in ["left", "right"] { line([s + "Hip", s + "Knee", s + "Ankle"], 0.055); line([s + "Shoulder", s + "Elbow", s + "Wrist"], 0.050) }
        c.setLineWidth(0.075); c.addLines(between: ["rightShoulder", "leftShoulder", "leftHip", "rightHip"].map { f[$0] }); c.closePath(); c.drawPath(using: .fillStroke)
        c.setLineWidth(0.04); c.addLines(between: [f["neck"], f.head]); c.strokePath()
        c.fillEllipse(in: CGRect(x: f.head.x - 0.05, y: f.head.y - 0.05, width: 0.10, height: 0.10))
        return c.makeImage()
    }
    /// The still picture for lists: a telling moment of the movement.
    static func still(_ name: String) async -> PlatformImage? {
        guard let image = await Task.detached(operation: { picture(name, at: name.hasPrefix("golf") ? 1.4 : 1.8) }).value else { return nil }
        #if canImport(UIKit)
        return UIImage(cgImage: image)
        #else
        return NSImage(cgImage: image, size: size)
        #endif
    }

    // MARK: The figure

    /// All lengths are in parts of the picture's height; the picture is `wide` across.
    struct Figure {
        static let wide = 0.75
        var joints: [String: CGPoint] = [:]
        var head = CGPoint.zero
        /// Golf only.
        var clubEnd: CGPoint?
        var ball: CGPoint?
        subscript(_ n: String) -> CGPoint { joints[n] ?? .zero }
    }

    static func figure(_ name: String, _ t: Double) -> Figure {
        let t = min(max(t, 0), length)
        if name.hasPrefix("swim") { return swimmer(t) }
        if name.hasPrefix("run") { return runner(t) }
        return golfer(t, loose: name == "golf-b")
    }

    /// From a point, `length` long, at an angle in degrees: 0 is straight down, plus turns towards the right.
    private static func out(_ p: CGPoint, _ length: Double, _ degrees: Double) -> CGPoint {
        let a = degrees * .pi / 180
        return CGPoint(x: p.x + length * sin(a), y: p.y + length * cos(a))
    }

    /// A smooth curve through points (time, value) that never swings past them.
    private static func curve(_ keys: [(Double, Double)], _ t: Double) -> Double {
        guard let first = keys.first, let last = keys.last else { return 0 }
        if t <= first.0 { return first.1 }
        if t >= last.0 { return last.1 }
        let i = max(0, (keys.firstIndex { $0.0 > t } ?? 1) - 1)
        func slope(_ k: Int) -> Double { (keys[k + 1].1 - keys[k].1) / (keys[k + 1].0 - keys[k].0) }
        func tangent(_ k: Int) -> Double {
            if k == 0 || k == keys.count - 1 { return 0 }
            let a = slope(k - 1), b = slope(k)
            return a * b <= 0 ? 0 : 2 * a * b / (a + b)
        }
        let h = keys[i + 1].0 - keys[i].0, u = (t - keys[i].0) / h, u2 = u * u, u3 = u2 * u
        return (2 * u3 - 3 * u2 + 1) * keys[i].1 + (u3 - 2 * u2 + u) * h * tangent(i)
            + (3 * u2 - 2 * u3) * keys[i + 1].1 + (u3 - u2) * h * tangent(i + 1)
    }
    /// The same for a movement that repeats: the keys run from 0 to 1 and end where they start (or a full turn on).
    private static func loop(_ keys: [(Double, Double)], _ phase: Double) -> Double {
        let turn = keys[keys.count - 1].1 - keys[0].1
        let before = keys.dropLast().suffix(2).map { ($0.0 - 1, $0.1 - turn) }
        let after = keys.dropFirst().prefix(2).map { ($0.0 + 1, $0.1 + turn) }
        return curve(before + keys + after, phase - floor(phase))
    }

    /// A right-handed golfer seen from the front: his right side is on the left of the picture, the target on the right.
    /// Address, top of the backswing at 1.4 s, impact at 1.8 s, finish. `loose`: the head moves more, the hips turn less.
    private static func golfer(_ t: Double, loose: Bool) -> Figure {
        func k(_ v: [Double]) -> Double { curve(Array(zip([0.4, 1.4, 1.62, 1.8, 2.35], v)), t) }
        let middle = Figure.wide / 2
        var f = Figure()
        // The body: where the hips are, how wide the hips and shoulders look from the front as they turn.
        let hipX = middle + (loose ? k([0, -0.030, -0.012, 0.008, 0.025]) : k([0, -0.012, 0.012, 0.028, 0.050]))
        let hipHalf = loose ? k([0.046, 0.043, 0.045, 0.044, 0.038]) : k([0.046, 0.036, 0.043, 0.038, 0.024])
        let hipTilt = k([0, 0.004, -0.004, -0.010, -0.004])
        let chestX = middle + (loose ? k([0, -0.034, -0.012, 0.004, 0.036]) : k([0, -0.012, -0.006, -0.002, 0.040]))
        let chestHalf = k([0.066, 0.040, 0.052, 0.062, 0.036])
        let chestTilt = k([-0.012, 0.030, 0.010, -0.026, -0.008])
        let headX = middle + (loose ? k([0, -0.050, -0.020, 0.014, 0.060]) : k([0, -0.006, -0.008, -0.010, 0.030]))
        let headY = 0.22 + (loose ? k([0, 0.022, 0.030, 0.006, -0.004]) : k([0, 0.002, 0.004, 0.002, -0.006]))
        let hipY = 0.55, chestY = 0.328 + (headY - 0.22) * 0.6
        f.head = CGPoint(x: headX, y: headY)
        f.joints["nose"] = CGPoint(x: headX + k([0, 0.004, 0.002, -0.004, 0.022]), y: headY + 0.008)
        f.joints["neck"] = CGPoint(x: (chestX * 2 + headX) / 3, y: chestY - 0.028)
        f.joints["root"] = CGPoint(x: hipX, y: hipY)
        f.joints["rightHip"] = CGPoint(x: hipX - hipHalf, y: hipY - hipTilt)
        f.joints["leftHip"] = CGPoint(x: hipX + hipHalf, y: hipY + hipTilt)
        let right = CGPoint(x: chestX - chestHalf, y: chestY - chestTilt), left = CGPoint(x: chestX + chestHalf, y: chestY + chestTilt)
        f.joints["rightShoulder"] = right
        f.joints["leftShoulder"] = left
        // The legs: the feet stay, the right heel comes up after impact.
        let heel = k([0, 0, 0, 0.006, 0.040])
        let rightFoot = CGPoint(x: middle - 0.105 + heel * 0.7, y: 0.865 - heel), leftFoot = CGPoint(x: middle + 0.105, y: 0.865)
        f.joints["rightAnkle"] = rightFoot
        f.joints["leftAnkle"] = leftFoot
        let r = f["rightHip"], l = f["leftHip"]
        f.joints["rightKnee"] = CGPoint(x: (r.x + rightFoot.x) / 2 + k([-0.006, -0.002, 0.004, 0.020, 0.050]), y: (r.y + rightFoot.y) / 2 + 0.003)
        f.joints["leftKnee"] = CGPoint(x: (l.x + leftFoot.x) / 2 + k([0.006, -0.026, -0.004, 0.004, 0]), y: (l.y + leftFoot.y) / 2 + 0.003)
        // The arms swing round the chest, the club round the hands (its wrists stay cocked until just before impact).
        let swing = k([0, loose ? -158 : -146, -74, 4, 150])
        let hands = out(CGPoint(x: chestX, y: chestY), k([0.222, 0.200, 0.205, 0.226, 0.165]), swing)
        let club = k([2, loose ? -262 : -246, -168, 4, 262])
        f.joints["leftWrist"] = out(hands, 0.006, club + 180)
        f.joints["rightWrist"] = out(hands, 0.012, club)
        f.joints["rightElbow"] = elbow(right, f["rightWrist"], k([0.35, -1, -0.8, 0.25, 0.05]))
        f.joints["leftElbow"] = elbow(left, f["leftWrist"], k([-0.25, 0.08, 0, -0.1, 0.9]))
        f.clubEnd = out(hands, 0.325, club)
        if t < 1.8 { f.ball = CGPoint(x: middle + 0.022, y: 0.884) }
        else if t < 1.95 { f.ball = CGPoint(x: middle + 0.022 + (t - 1.8) * 3.2, y: 0.884 - (t - 1.8) * 0.9) }
        return f
    }
    /// The elbow between a shoulder and a wrist; `side` −1…1 says how far, and to which side, it points out.
    private static func elbow(_ s: CGPoint, _ w: CGPoint, _ side: Double) -> CGPoint {
        let dx = w.x - s.x, dy = w.y - s.y, d = max(hypot(dx, dy), 0.001), part = 0.122
        let h = sqrt(max(0, part * part - d * d / 4)) + 0.012
        return CGPoint(x: (s.x + w.x) / 2 - dy / d * h * side, y: (s.y + w.y) / 2 + dx / d * h * side)
    }

    /// A swimmer seen from the side, swimming to the right: freestyle, one cycle in 1.5 s. The right hand (near side)
    /// enters the water at 0.3 and 1.8 s.
    private static func swimmer(_ t: Double) -> Figure {
        let cycle = (t - 0.3) / 1.5
        var f = Figure()
        let sway = 0.004 * sin(cycle * 4 * .pi)
        let chest = CGPoint(x: 0.465, y: 0.500 + sway), hip = CGPoint(x: 0.300, y: 0.516 + sway * 0.5)
        f.head = CGPoint(x: 0.530, y: 0.494 + sway)
        f.joints["nose"] = CGPoint(x: 0.552, y: 0.514 + sway)
        f.joints["neck"] = CGPoint(x: 0.487, y: 0.497 + sway)
        f.joints["root"] = hip
        for (side, start, off) in [("right", 0.0, 0.004), ("left", 0.5, -0.004)] {
            let p = cycle + start
            let shoulder = CGPoint(x: chest.x, y: chest.y + off)
            // Angles from straight ahead, turning down: reach, catch with a high elbow, push, out, over the water.
            let upper = loop([(0, 4), (0.18, 14), (0.32, 55), (0.46, 120), (0.56, 172), (0.70, 232), (0.84, 292), (1, 364)], p)
            let fore = loop([(0, 8), (0.18, 62), (0.32, 98), (0.46, 116), (0.56, 150), (0.70, 112), (0.84, 58), (1, 8)], p)
            let elbow = out(shoulder, 0.080, 90 - upper)
            f.joints[side + "Shoulder"] = shoulder
            f.joints[side + "Elbow"] = elbow
            f.joints[side + "Wrist"] = out(elbow, 0.076, 90 - fore)
            let kick = sin((p * 3) * 2 * .pi), late = sin((p * 3 - 0.18) * 2 * .pi)
            let h = CGPoint(x: hip.x, y: hip.y + off), knee = out(h, 0.098, -90 + 7 + kick * 7)
            f.joints[side + "Hip"] = h
            f.joints[side + "Knee"] = knee
            f.joints[side + "Ankle"] = out(knee, 0.094, -90 - 5 + late * 13)
        }
        return f
    }

    /// A runner seen from the side, running to the right: 0.72 s for two steps. The right foot (near side) lands at 1.8 s.
    private static func runner(_ t: Double) -> Figure {
        let cycle = (t - 1.8) / 0.72
        var f = Figure()
        let hip = CGPoint(x: 0.365, y: 0.562 + 0.010 * cos((cycle * 2 - 0.35) * 2 * .pi))
        let chest = out(hip, 0.222, 180 - 7), neck = out(hip, 0.250, 180 - 7)
        f.head = CGPoint(x: neck.x + 0.014, y: neck.y - 0.072)
        f.joints["nose"] = CGPoint(x: f.head.x + 0.032, y: f.head.y + 0.006)
        f.joints["neck"] = neck
        f.joints["root"] = hip
        for (side, start, off) in [("right", 0.0, -0.004), ("left", 0.5, 0.004)] {
            let p = cycle + start
            let thigh = loop([(0, 27), (0.20, 6), (0.40, -21), (0.52, -13), (0.70, 26), (0.85, 40), (1, 27)], p)
            let shin = loop([(0, 4), (0.20, -14), (0.40, -44), (0.52, -92), (0.70, -78), (0.85, -14), (1, 4)], p)
            let h = CGPoint(x: hip.x + off, y: hip.y), knee = out(h, 0.156, thigh)
            f.joints[side + "Hip"] = h
            f.joints[side + "Knee"] = knee
            f.joints[side + "Ankle"] = out(knee, 0.152, shin)
            // The arm swings against the leg on its side.
            let upper = -8 - 30 * cos((p - 0.92) * 2 * .pi), shoulder = CGPoint(x: chest.x + off, y: chest.y)
            let elbow = out(shoulder, 0.112, upper)
            f.joints[side + "Shoulder"] = shoulder
            f.joints[side + "Elbow"] = elbow
            f.joints[side + "Wrist"] = out(elbow, 0.100, upper + 92 + upper * 0.3)
        }
        return f
    }

    // MARK: Drawing

    private static func colour(_ hex: UInt32, _ alpha: Double = 1) -> CGColor {
        CGColor(red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255, blue: Double(hex & 0xFF) / 255, alpha: alpha)
    }

    /// Draws one picture into a context of `size` pixels.
    static func draw(_ name: String, _ t: Double, in c: CGContext) {
        let f = figure(name, t), swim = name.hasPrefix("swim"), run = name.hasPrefix("run"), golf = !swim && !run
        let h = size.height, w = size.width
        c.saveGState()
        defer { c.restoreGState() }
        // From here on: top left is 0,0 and one unit is the picture's height.
        c.translateBy(x: 0, y: h)
        c.scaleBy(x: h, y: -h)
        c.setLineCap(.round)
        c.setLineJoin(.round)
        let all = CGRect(x: 0, y: 0, width: w / h, height: 1)
        func fill(_ r: CGRect, _ k: CGColor) { c.setFillColor(k); c.fill(r) }
        func line(_ points: [CGPoint], _ thick: Double, _ k: CGColor) {
            c.setStrokeColor(k); c.setLineWidth(thick); c.addLines(between: points); c.strokePath()
        }
        func dot(_ p: CGPoint, _ r: Double, _ k: CGColor) { c.setFillColor(k); c.fillEllipse(in: CGRect(x: p.x - r, y: p.y - r, width: 2 * r, height: 2 * r)) }

        let water = 0.492
        if golf {
            fill(all, colour(0xD5E6CE))
            fill(CGRect(x: 0, y: 0.80, width: all.width, height: 0.20), colour(0xB3D0A4))
        } else if swim {
            fill(all, colour(0xDCE7F8))
            fill(CGRect(x: 0, y: water, width: all.width, height: 1 - water), colour(0xA9C4EE))
        } else {
            fill(all, colour(0xF1E4CD))
            fill(CGRect(x: 0, y: 0.892, width: all.width, height: 0.108), colour(0xDCC59B))
            line([CGPoint(x: 0, y: 0.892), CGPoint(x: all.width, y: 0.892)], 0.006, colour(0xA88450))
            // Marks on the ground pass by, so it is plain that he moves.
            var x = 0.25 - (t * 0.95).truncatingRemainder(dividingBy: 0.25)
            while x < all.width + 0.1 { line([CGPoint(x: x, y: 0.935), CGPoint(x: x - 0.05, y: 0.935)], 0.006, colour(0xBF9F6A)); x += 0.25 }
        }

        let skin: UInt32 = 0xE2B08A, skinFar: UInt32 = 0xC08F6B
        let shirt: UInt32 = golf ? 0x34488C : run ? 0xB8620F : skin, shirtFar: UInt32 = golf ? 0x2A3A72 : run ? 0x94500C : skinFar
        let legs: UInt32 = golf ? 0x454A58 : skin, legsFar: UInt32 = golf ? 0x383C48 : skinFar
        let limb = 0.045            // 6 % of the picture's width
        func leg(_ s: String, _ far: Bool) {
            line([f[s + "Hip"], f[s + "Knee"], f[s + "Ankle"]], limb, colour(far ? legsFar : legs))
            let a = f[s + "Ankle"], k = f[s + "Knee"]
            if run {
                line([f[s + "Hip"], CGPoint(x: (f[s + "Hip"].x * 0.45 + k.x * 0.55), y: f[s + "Hip"].y * 0.45 + k.y * 0.55)], limb * 1.15, colour(far ? 0x2E3345 : 0x3B4159))
                let turn = atan2(a.x - k.x, a.y - k.y) * 180 / .pi
                line([a, out(a, 0.046, turn + 84)], 0.030, colour(far ? 0x2F55A0 : 0x3D6BC6))
            } else if golf {
                line([a, CGPoint(x: a.x + (s == "left" ? 0.024 : -0.018), y: a.y + 0.014)], 0.030, colour(0xF7F7F4))
            } else {
                line([a, CGPoint(x: a.x - 0.030, y: a.y + 0.006)], 0.022, colour(far ? skinFar : skin))
            }
        }
        func arm(_ s: String, _ far: Bool) {
            let a = f[s + "Shoulder"], e = f[s + "Elbow"], w = f[s + "Wrist"]
            line([a, e, w], limb * 0.86, colour(far ? skinFar : skin))
            if !swim { line([a, CGPoint(x: a.x * 0.35 + e.x * 0.65, y: a.y * 0.35 + e.y * 0.65)], limb, colour(far ? shirtFar : shirt)) }
            dot(w, 0.021, colour(far ? skinFar : skin))
        }
        func body() {
            let ls = f["leftShoulder"], rs = f["rightShoulder"], lh = f["leftHip"], rh = f["rightHip"]
            c.setFillColor(colour(shirt)); c.setStrokeColor(colour(shirt)); c.setLineWidth(golf ? 0.050 : 0.078)
            c.addLines(between: [rs, ls, lh, rh]); c.closePath(); c.drawPath(using: .fillStroke)
            if swim { line([f["root"], CGPoint(x: f["root"].x + 0.030, y: f["root"].y)], 0.080, colour(0x3A3F78)) }
            if golf { line([rh, lh], 0.052, colour(legs)) }
        }
        func head() {
            line([f["neck"], f.head], 0.036, colour(skin))
            dot(f.head, 0.044, colour(skin))
            if swim {
                c.saveGState(); c.clip(to: CGRect(x: 0, y: 0, width: all.width, height: f.head.y + 0.004))
                dot(f.head, 0.046, colour(0xF0C230)); c.restoreGState()
            } else {
                c.saveGState(); c.clip(to: CGRect(x: 0, y: 0, width: all.width, height: f.head.y - 0.012))
                dot(f.head, 0.046, colour(golf ? 0xF7F7F4 : 0x5A4230)); c.restoreGState()
                if golf { line([CGPoint(x: f.head.x - 0.040, y: f.head.y - 0.012), CGPoint(x: f.head.x + 0.040, y: f.head.y - 0.012)], 0.010, colour(0xF7F7F4)) }
            }
            if golf { dot(f["nose"], 0.006, colour(skinFar)) } else { dot(CGPoint(x: f.head.x + 0.042, y: f.head.y + 0.008), 0.009, colour(skin)) }
        }
        func club() {
            guard let end = f.clubEnd else { return }
            let hands = f["leftWrist"]
            line([hands, end], 0.008, colour(0x5B5F66))
            let a = atan2(end.x - hands.x, end.y - hands.y) * 180 / .pi
            line([end, out(end, 0.026, a + 80)], 0.024, colour(0x23262C))
        }

        if golf {
            if let ball = f.ball { dot(ball, 0.011, colour(0xFFFFFF)) }
            // At the top and in the finish the club is behind the body.
            let behind = t > 1.1 && t < 1.55 || t > 2.05
            if behind { club() }
            leg("right", false); leg("left", false); body(); head()
            if !behind { club() }
            arm("right", false); arm("left", false)
        } else {
            arm("left", true); leg("left", true)
            if swim { leg("right", false); body(); head() } else { body(); leg("right", false); head() }
            arm("right", false)
        }
        if swim {
            // The water lies thinly over all that is under it, and its line runs across.
            fill(CGRect(x: 0, y: water, width: all.width, height: 1 - water), colour(0x5C8DE0, 0.24))
            var points: [CGPoint] = []
            for i in 0...60 { let x = Double(i) / 60 * all.width; points.append(CGPoint(x: x, y: water + 0.004 * sin(x * 34 + t * 5))) }
            line(points, 0.007, colour(0x3E6FCB))
        }
    }

    // MARK: Making the video

    /// One maker for the whole app: whoever asks while a video is being made waits for that same one.
    private actor Maker {
        static let shared = Maker()
        private var making: [String: Task<URL?, Never>] = [:]
        func url(_ name: String) async -> URL? {
            guard let folder = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first else { return nil }
            let goal = folder.appendingPathComponent("sample-\(name)-v\(SampleVideo.version).mov")
            if let running = making[name] { return await running.value }
            if FileManager.default.fileExists(atPath: goal.path) { return goal }
            let work = Task.detached(priority: .userInitiated) { await SampleVideo.make(name, to: goal) }
            making[name] = work
            let result = await work.value
            making[name] = nil
            return result
        }
    }

    /// Writes beside the goal first, so a half-made video is never taken for a finished one.
    private static func make(_ name: String, to goal: URL) async -> URL? {
        let fm = FileManager.default
        try? fm.createDirectory(at: goal.deletingLastPathComponent(), withIntermediateDirectories: true)
        let part = goal.deletingLastPathComponent().appendingPathComponent("part-\(UUID().uuidString).mov")
        defer { try? fm.removeItem(at: part) }
        guard let writer = try? AVAssetWriter(outputURL: part, fileType: .mov) else { return nil }
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: Int(size.width), AVVideoHeightKey: Int(size.height),
            AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: 2_500_000, AVVideoMaxKeyFrameIntervalKey: 15],
        ])
        input.expectsMediaDataInRealTime = false
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: Int(size.width), kCVPixelBufferHeightKey as String: Int(size.height),
        ])
        guard writer.canAdd(input) else { return nil }
        writer.add(input)
        guard writer.startWriting() else { return nil }
        writer.startSession(atSourceTime: .zero)
        for i in 0..<Int(length * Double(rate)) {
            while !input.isReadyForMoreMediaData {
                if writer.status != .writing { return nil }
                try? await Task.sleep(nanoseconds: 2_000_000)
            }
            guard let pool = adaptor.pixelBufferPool else { writer.cancelWriting(); return nil }
            var made: CVPixelBuffer?
            CVPixelBufferPoolCreatePixelBuffer(nil, pool, &made)
            guard let buffer = made else { writer.cancelWriting(); return nil }
            CVPixelBufferLockBaseAddress(buffer, [])
            if let c = CGContext(data: CVPixelBufferGetBaseAddress(buffer), width: Int(size.width), height: Int(size.height), bitsPerComponent: 8,
                                 bytesPerRow: CVPixelBufferGetBytesPerRow(buffer), space: CGColorSpaceCreateDeviceRGB(),
                                 bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue) {
                draw(name, Double(i) / Double(rate), in: c)
            }
            CVPixelBufferUnlockBaseAddress(buffer, [])
            if !adaptor.append(buffer, withPresentationTime: CMTime(value: CMTimeValue(i), timescale: CMTimeScale(rate))) { writer.cancelWriting(); return nil }
        }
        writer.endSession(atSourceTime: CMTime(value: CMTimeValue(length * Double(rate)), timescale: CMTimeScale(rate)))
        input.markAsFinished()
        await writer.finishWriting()
        guard writer.status == .completed else { return nil }
        if !fm.fileExists(atPath: goal.path) { try? fm.moveItem(at: part, to: goal) }
        return fm.fileExists(atPath: goal.path) ? goal : nil
    }
}
