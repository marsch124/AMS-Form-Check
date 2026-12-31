import SwiftUI
import FormCheckCore

// STUB — the stick figure: where the body's joints are in one picture of the video.

/// The joints found in one picture, each in parts of the picture (x and y from 0 to 1, top left = 0,0).
/// Names: nose, neck, leftShoulder, rightShoulder, leftElbow, rightElbow, leftWrist, rightWrist, root,
/// leftHip, rightHip, leftKnee, rightKnee, leftAnkle, rightAnkle. A joint that was not seen is left out.
struct Pose: Equatable, Sendable {
    var joints: [String: CGPoint]
}

enum PoseFinder {
    /// Finds the largest person in the picture; nil when nobody is seen. Works off the main thread.
    static func find(in image: CGImage) async -> Pose? { nil }
}

/// Draws the stick figure. Laid exactly over the video picture by its parent, like `MarksLayer`.
struct SkeletonLayer: View {
    var pose: Pose?
    var body: some View { Color.clear.allowsHitTesting(false) }
}
