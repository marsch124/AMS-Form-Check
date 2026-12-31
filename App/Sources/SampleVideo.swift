import Foundation
import CoreGraphics

// STUB — the invented sample clips for pictures, tests and the `-demo` start: a drawn figure that moves.
// Names used by the sample data: "golf-a", "golf-b", "swim-a", "run-a".
enum SampleVideo {
    /// The drawn video for a sample name (made once, kept in the caches folder); nil when it cannot be made.
    static func url(_ name: String) async -> URL? { nil }
    /// Where the drawn figure's joints are at a time — the very figure the video shows, so the stick figure
    /// can be laid over a sample clip without looking for a body.
    static func pose(_ name: String, at seconds: Double) -> Pose { Pose(joints: [:]) }
}
