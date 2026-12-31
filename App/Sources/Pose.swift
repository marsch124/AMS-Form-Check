import SwiftUI
import Vision
import FormCheckCore

// The stick figure: where the body's joints are in one picture of the video.

/// The joints found in one picture, each in parts of the picture (x and y from 0 to 1, top left = 0,0).
/// Names: nose, neck, leftShoulder, rightShoulder, leftElbow, rightElbow, leftWrist, rightWrist, root,
/// leftHip, rightHip, leftKnee, rightKnee, leftAnkle, rightAnkle. A joint that was not seen is left out.
struct Pose: Equatable, Sendable {
    var joints: [String: CGPoint]
    /// The same joints for the sums in `PoseRules`.
    var points: [String: BodyPoint] { joints.mapValues { BodyPoint($0.x, $0.y) } }
}

enum PoseFinder {
    /// A joint the finder is less sure of than this is left out.
    private static let sure: Float = 0.3
    private static let names: [(VNHumanBodyPoseObservation.JointName, String)] = [
        (.nose, "nose"), (.neck, "neck"), (.root, "root"),
        (.leftShoulder, "leftShoulder"), (.rightShoulder, "rightShoulder"), (.leftElbow, "leftElbow"), (.rightElbow, "rightElbow"),
        (.leftWrist, "leftWrist"), (.rightWrist, "rightWrist"), (.leftHip, "leftHip"), (.rightHip, "rightHip"),
        (.leftKnee, "leftKnee"), (.rightKnee, "rightKnee"), (.leftAnkle, "leftAnkle"), (.rightAnkle, "rightAnkle"),
    ]
    /// One picture after the other, never on the screen's thread.
    private static let queue = DispatchQueue(label: "FormCheck.pose", qos: .userInitiated)

    /// Finds the largest person in the picture; nil when nobody is seen. Works off the main thread.
    static func find(in image: CGImage) async -> Pose? {
        if Task.isCancelled { return nil }
        return await withCheckedContinuation { done in
            queue.async { done.resume(returning: autoreleasepool { look(at: image) }) }
        }
    }

    private static func look(at image: CGImage) -> Pose? {
        let request = VNDetectHumanBodyPoseRequest()
        // The simulator often cannot do this: then nobody is seen.
        guard (try? VNImageRequestHandler(cgImage: image, options: [:]).perform([request])) != nil else { return nil }
        var best: (pose: Pose, score: Double)?
        for person in request.results ?? [] {
            guard let seen = try? person.recognizedPoints(.all) else { continue }
            var joints: [String: CGPoint] = [:], trust = 0.0
            for (key, name) in names {
                guard let p = seen[key], p.confidence >= sure else { continue }
                // Vision counts upwards from the bottom; the app counts down from the top.
                joints[name] = CGPoint(x: p.location.x, y: 1 - p.location.y)
                trust += Double(p.confidence)
            }
            // Two or three stray joints are not a person.
            guard joints.count >= 4 else { continue }
            let x = joints.values.map { Double($0.x) * Double(image.width) }, y = joints.values.map { Double($0.y) * Double(image.height) }
            // The longest side of the body in the picture, weighed by how sure the finder is of it.
            let score = max(x.max()! - x.min()!, y.max()! - y.min()!) * trust
            if best == nil || score > best!.score { best = (Pose(joints: joints), score) }
        }
        return best?.pose
    }
}

/// Draws the stick figure: white bones with a thin dark edge, amber joints, a ring for the head.
/// Laid exactly over the video picture by its parent, like `MarksLayer`. It never takes a touch.
struct SkeletonLayer: View {
    var pose: Pose?

    private static let bones: [(String, String)] = [
        ("neck", "leftShoulder"), ("leftShoulder", "leftElbow"), ("leftElbow", "leftWrist"),
        ("neck", "rightShoulder"), ("rightShoulder", "rightElbow"), ("rightElbow", "rightWrist"),
        ("neck", "root"), ("root", "leftHip"), ("leftHip", "leftKnee"), ("leftKnee", "leftAnkle"),
        ("root", "rightHip"), ("rightHip", "rightKnee"), ("rightKnee", "rightAnkle"),
    ]

    var body: some View {
        Canvas { g, size in
            guard let pose else { return }
            let j = pose.joints.mapValues { CGPoint(x: $0.x * size.width, y: $0.y * size.height) }
            let w = min(max(min(size.width, size.height) * 0.009, 2), 5)

            var lines = Path()
            for (a, b) in Self.bones { if let p = j[a], let q = j[b] { lines.move(to: p); lines.addLine(to: q) } }
            if let head = j["nose"] {
                // The ring is as large as the neck says; without a neck, a small one.
                let toNeck = j["neck"].map { hypot($0.x - head.x, $0.y - head.y) } ?? 0
                let r = max(toNeck * 0.6, w * 3)
                lines.addEllipse(in: CGRect(x: head.x - r, y: head.y - r, width: 2 * r, height: 2 * r))
                if let n = j["neck"], toNeck > r {
                    lines.move(to: n)
                    lines.addLine(to: CGPoint(x: head.x + (n.x - head.x) * r / toNeck, y: head.y + (n.y - head.y) * r / toNeck))
                }
            }
            g.stroke(lines, with: .color(.black.opacity(0.6)), style: StrokeStyle(lineWidth: w + 2, lineCap: .round, lineJoin: .round))
            g.stroke(lines, with: .color(.white), style: StrokeStyle(lineWidth: w, lineCap: .round, lineJoin: .round))

            for (name, p) in j where name != "nose" {
                let r = w * 1.3
                let dot = Path(ellipseIn: CGRect(x: p.x - r, y: p.y - r, width: 2 * r, height: 2 * r))
                g.fill(dot, with: .color(Theme.figure))
                g.stroke(dot, with: .color(.black.opacity(0.6)), lineWidth: 1)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
