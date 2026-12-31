import SwiftUI
import AVFoundation
import FormCheckCore

// STUB — the Photos side of Form Check. Every signature here is a contract other files are written against.
// The videos stay in Photos; a clip only holds the video's iCloud Photos name (`Clip.cloudID`).

#if canImport(UIKit)
typealias PlatformImage = UIImage
#else
typealias PlatformImage = NSImage
#endif

@MainActor
final class Library: ObservableObject {
    static let shared = Library()
    enum Access: Equatable { case unknown, allowed, limited, denied }
    /// What Photos allows this app. `limited` is not enough: the app must see the whole library to find its clips.
    @Published private(set) var access: Access = .unknown

    /// Asks for access to Photos when it was never asked; otherwise just reads the answer.
    @discardableResult func askAccess() async -> Access { access }

    /// What is known about a video that has just come in.
    struct Saved: Equatable {
        var cloudID: String
        var seconds: Double
        var fps: Double
        var takenAt: Date
    }
    enum LibraryError: Error { case noAccess, notAVideo, failed(String) }

    /// Puts a video file into Photos (album "Form Check") and returns what the clip needs.
    func add(fileAt url: URL) async throws -> Saved { throw LibraryError.failed("not built yet") }
    /// A video that is already in Photos (picked there): nothing is copied.
    func adopt(localIdentifier: String) async throws -> Saved { throw LibraryError.failed("not built yet") }

    enum Found { case asset(AVAsset), missing, noAccess, failed(String) }
    /// The video of a clip, ready to play. A video that is only in iCloud is fetched; `progress` runs 0…1 meanwhile.
    /// A sample clip (`clip.sample` not empty) plays the drawn sample video and needs no Photos access.
    func video(for clip: Clip, progress: (@MainActor (Double) -> Void)? = nil) async -> Found { .missing }
    /// A small still picture of the clip for lists, about `side` points on its longer side.
    func thumbnail(for clip: Clip, side: CGFloat) async -> PlatformImage? { nil }
    /// Removes the clips' videos from Photos (Photos asks the person itself). True when they are gone
    /// (or were gone already); false when the person said no or it failed.
    func remove(_ clips: [Clip]) async -> Bool { false }
}
