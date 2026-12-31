import SwiftUI
import AVFoundation
import FormCheckCore

/// Brings videos in one after the other and says how far it is.
@MainActor
final class FilmBringIn: ObservableObject {
    enum Source: Sendable { case photos(String), file(URL), unknown }
    /// "Bringing in 2 of 3 …"
    @Published private(set) var progress: String?
    /// What went wrong, or that a video was here already.
    @Published var note: String?

    var working: Bool { progress != nil }

    /// Gives back the clips that came in (or were here already).
    func bring(_ sources: [Source], movementID: String, personID: String, asModel: Bool, store: Store) async -> [String] {
        guard !working, !sources.isEmpty else { return [] }
        note = nil
        var ids: [String] = [], already = 0, failed = 0, why = ""
        for (i, source) in sources.enumerated() {
            progress = "Bringing in \(i + 1) of \(sources.count) …"
            do {
                let s: Library.Saved
                switch source {
                case .photos(let id): s = try await Library.shared.adopt(localIdentifier: id)
                case .file(let url): s = try await fromFile(url)
                case .unknown: throw Library.LibraryError.failed("Photos did not say which video this is.")
                }
                if let old = store.all.liveClips.first(where: { $0.cloudID == s.cloudID && $0.movementID == movementID && $0.isModel == asModel && (asModel || $0.personID == personID) }) {
                    already += 1
                    ids.append(old.id)
                    continue
                }
                var clip = Clip(personID: personID, movementID: movementID, cloudID: s.cloudID, takenAt: s.takenAt, seconds: s.seconds, fps: s.fps)
                clip.isModel = asModel
                guard store.saveClip(clip) else { throw Library.LibraryError.failed("Form Check could not put the video on its list.") }
                ids.append(clip.id)
            } catch {
                failed += 1
                why = Library.shared.words(for: error)
                // Without access to Photos the others would fail the same way.
                if case .noAccess? = error as? Library.LibraryError { failed = sources.count - i; break }
            }
        }
        progress = nil
        var lines: [String] = []
        if failed > 0 { lines.append(sources.count == 1 ? why : "\(failed) of \(sources.count) did not come in. \(why)") }
        if already > 0 { lines.append(sources.count == 1 ? "This video was here already." : "\(already) of \(sources.count) \(already == 1 ? "was" : "were") here already.") }
        note = lines.isEmpty ? nil : lines.joined(separator: " ")
        return ids
    }

    private func fromFile(_ url: URL) async throws -> Library.Saved {
        let open = url.startAccessingSecurityScopedResource()
        defer { if open { url.stopAccessingSecurityScopedResource() } }
        // A file that is only in iCloud Drive is fetched first.
        let problem: Error? = await withCheckedContinuation { c in
            DispatchQueue.global(qos: .userInitiated).async {
                var error: NSError?, inner: Error?
                NSFileCoordinator().coordinate(readingItemAt: url, options: .withoutChanges, error: &error) { ready in
                    do { try FileHandle(forReadingFrom: ready).close() } catch { inner = error }
                }
                c.resume(returning: error ?? inner)
            }
        }
        if problem != nil {
            throw Library.LibraryError.failed("The file \"\(url.lastPathComponent)\" could not be opened. If it is in iCloud, check the internet connection.")
        }
        return try await Library.shared.add(fileAt: url)
    }
}
