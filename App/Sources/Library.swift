import SwiftUI
import AVFoundation
import Photos
import FormCheckCore

// The Photos side of Form Check. The videos stay in Photos; a clip only holds the video's iCloud Photos name
// (`Clip.cloudID`), which is the same on every device. The slow work with Photos sits in LibraryPhotos.swift, off
// the main thread.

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

    /// Clips that point to a video by its name on this device only start with this: Photos had no iCloud name yet.
    nonisolated static let localMark = "local:"
    /// Tests and the demo never touch the real Photos library.
    nonisolated static var offLimits: Bool { Store.isDemo || Store.isUITesting }

    /// Clip name → name on this device, for the videos found since the app started.
    private var known: [String: String] = [:]
    private let pictures = NSCache<NSString, PlatformImage>()

    private init() {
        pictures.countLimit = 300
        readAccess()
        // He may have changed the answer in the device's Settings and come back.
        #if canImport(UIKit)
        let back = UIApplication.didBecomeActiveNotification
        #else
        let back = NSApplication.didBecomeActiveNotification
        #endif
        NotificationCenter.default.addObserver(forName: back, object: nil, queue: .main) { _ in
            Task { @MainActor in Library.shared.readAccess() }
        }
    }

    // MARK: Access

    private func readAccess() {
        let now: Access = Store.isDemo ? .allowed : Library.offLimits ? .unknown : LibraryPhotos.access()
        if access != now { access = now }
    }

    /// Asks for access to Photos when it was never asked; otherwise just reads the answer.
    @discardableResult func askAccess() async -> Access {
        if !Library.offLimits, LibraryPhotos.access() == .unknown { await LibraryPhotos.ask() }
        readAccess()
        return access
    }

    /// What to say when Photos is not open to the app.
    static func accessWords(_ a: Access) -> String {
        #if os(macOS)
        let way = "Open System Settings, Privacy & Security, Photos, and allow Form Check full access."
        #else
        let way = "Open Settings, Apps, Form Check, Photos, and choose Full Access."
        #endif
        return (a == .limited ? "Photos shows Form Check only some of your videos. " : "Photos is closed to Form Check. ") + way
    }

    // MARK: Bringing videos in

    /// What is known about a video that has just come in.
    struct Saved: Equatable {
        var cloudID: String
        var seconds: Double
        var fps: Double
        var takenAt: Date
    }
    enum LibraryError: Error { case noAccess, notAVideo, failed(String) }

    /// Any error from `add` or `adopt` in plain words.
    func words(for error: Error) -> String {
        switch error as? LibraryError {
        case .noAccess: Library.accessWords(access)
        case .notAVideo: "This is not a video Form Check can play."
        case .failed(let why): why
        case nil: LibraryPhotos.words(error)
        }
    }

    /// Puts a video file into Photos (album "Form Check") and returns what the clip needs.
    /// `inPhotos` is told the video's name at once, before the album and the iCloud name are looked after.
    func add(fileAt url: URL, inPhotos: (String) -> Void = { _ in }) async throws -> Saved {
        guard !Library.offLimits else { throw LibraryError.failed("Photos is not used in the demo.") }
        let now = await askAccess()
        // With "only some videos" the app may still add its own: better a saved take than a lost one.
        guard now == .allowed || now == .limited else { throw LibraryError.noAccess }
        let facts = try await LibraryPhotos.facts(of: AVURLAsset(url: url))
        let local = try await LibraryPhotos.add(fileAt: url, album: false)
        inPhotos(local)
        if now == .allowed { await LibraryPhotos.putInAlbum(local) }
        return await saved(local, facts)
    }

    /// A video that is already in Photos (picked there): nothing is copied, it only joins the album.
    /// `progress` runs 0…1 while a video that is only in iCloud is fetched.
    func adopt(localIdentifier: String, progress: (@MainActor (Double) -> Void)? = nil) async throws -> Saved {
        guard !Library.offLimits else { throw LibraryError.failed("Photos is not used in the demo.") }
        let now = await askAccess()
        guard now == .allowed || now == .limited else { throw LibraryError.noAccess }
        guard let asset = await LibraryPhotos.asset(localIdentifier) else {
            throw now == .limited ? LibraryError.noAccess : LibraryError.failed("Photos could not find this video.")
        }
        guard asset.mediaType == .video else { throw LibraryError.notAVideo }
        var facts = try await LibraryPhotos.facts(of: LibraryPhotos.video(asset, progress: progress))
        if let day = asset.creationDate { facts.takenAt = day }
        if now == .allowed { await LibraryPhotos.putInAlbum(localIdentifier) }
        return await saved(localIdentifier, facts)
    }

    private func saved(_ local: String, _ facts: LibraryPhotos.Facts) async -> Saved {
        let cloud = await LibraryPhotos.cloudName(ofLocal: local)
        let id = cloud ?? Library.localMark + local
        known[id] = local
        return Saved(cloudID: id, seconds: facts.seconds, fps: facts.fps, takenAt: facts.takenAt ?? Date())
    }

    /// The iCloud name of a clip that so far only has this device's name; nil while there is none, and on every
    /// device but the one that brought the video in.
    func betterID(for clip: Clip) async -> String? {
        guard clip.cloudID.hasPrefix(Library.localMark), !Library.offLimits, access == .allowed else { return nil }
        let local = String(clip.cloudID.dropFirst(Library.localMark.count))
        guard await LibraryPhotos.asset(local) != nil, let cloud = await LibraryPhotos.cloudName(ofLocal: local) else { return nil }
        known[cloud] = local
        return cloud
    }

    // MARK: Finding videos

    enum Found { case asset(AVAsset), missing, noAccess, failed(String) }
    private enum Look { case asset(PHAsset), missing, noAccess, failed(String) }

    /// The video in Photos a clip points to.
    private func look(_ id: String) async -> Look {
        guard !Library.offLimits, !id.isEmpty else { return .missing }
        readAccess()
        guard access == .allowed || access == .limited else { return .noAccess }
        // Not there: with "only some videos" it may well exist, the app just does not see it.
        let none: Look = access == .limited ? .noAccess : .missing
        if let local = known[id] {
            if let asset = await LibraryPhotos.asset(local) { return .asset(asset) }
            known[id] = nil
        }
        let local: String
        if id.hasPrefix(Library.localMark) {
            local = String(id.dropFirst(Library.localMark.count))
        } else {
            switch await LibraryPhotos.localName(ofCloud: id) {
            case .success(let name?): local = name
            case .success(nil): return none
            case .failure(let error): return access == .limited ? .noAccess : .failed(LibraryPhotos.words(error))
            }
        }
        guard let asset = await LibraryPhotos.asset(local) else { return none }
        known[id] = local
        return .asset(asset)
    }

    /// The video of a clip, ready to play. A video that is only in iCloud is fetched; `progress` runs 0…1 meanwhile.
    /// A sample clip (`clip.sample` not empty) plays the drawn sample video and needs no Photos access.
    func video(for clip: Clip, progress: (@MainActor (Double) -> Void)? = nil) async -> Found {
        if !clip.sample.isEmpty {
            guard let url = await SampleVideo.url(clip.sample) else { return .failed("The sample video could not be drawn.") }
            return .asset(AVURLAsset(url: url))
        }
        if clip.isGuest { return await TogetherLink.shared.video(clip.id, progress: progress) }
        await askAccess()
        switch await look(clip.cloudID) {
        case .missing: return .missing
        case .noAccess: return .noAccess
        case .failed(let why): return .failed(why)
        case .asset(let asset):
            do { return .asset(try await LibraryPhotos.video(asset, progress: progress)) }
            catch { return .failed(LibraryPhotos.words(error)) }
        }
    }

    func forgetPictures() { pictures.removeAllObjects() }

    /// A small still picture of the clip for lists, about `side` points on its longer side.
    func thumbnail(for clip: Clip, side: CGFloat) async -> PlatformImage? {
        let key = "\(clip.sample)|\(clip.cloudID)|\(Int(side))" as NSString
        if let ready = pictures.object(forKey: key) { return ready }
        var image: PlatformImage?
        if !clip.sample.isEmpty {
            image = await SampleVideo.still(clip.sample)
        } else if clip.isGuest {
            image = TogetherLink.shared.still(clip.id)
        } else if case .asset(let asset) = await look(clip.cloudID) {
            image = await LibraryPhotos.picture(asset, pixels: side * 2)
        }
        if let image { pictures.setObject(image, forKey: key) }
        return image
    }

    /// The clips whose video the last `remove` could not find on this device. Those videos were NOT removed: they may
    /// still be in Photos on another device, or on their way here. Their clips stay on the list.
    private(set) var notFound: Set<String> = []

    /// Removes the clips' videos from Photos, as far as this device can find them (Photos asks the person itself).
    /// False only when Photos refused or the person said no; how many were not here is in `notFound`.
    /// A video that one of `others` uses stays, also when the two clips know it by different names.
    func remove(_ clips: [Clip], others: [Clip]) async -> Bool {
        notFound = []
        let real = clips.filter { $0.sample.isEmpty && !$0.cloudID.isEmpty && !$0.isGuest }
        if real.isEmpty { return true }
        guard !Library.offLimits else { return false }
        await askAccess()
        var assets: [String: PHAsset] = [:]
        for clip in real {
            switch await look(clip.cloudID) {
            case .asset(let a):
                if others.contains(where: { $0.cloudID == Library.localMark + a.localIdentifier }) { continue }
                if clip.cloudID.hasPrefix(Library.localMark), others.contains(where: { !$0.cloudID.hasPrefix(Library.localMark) }),
                   let cloud = await LibraryPhotos.cloudName(ofLocal: a.localIdentifier), others.contains(where: { $0.cloudID == cloud }) { continue }
                assets[a.localIdentifier] = a
            case .missing: notFound.insert(clip.id)
            // Not known to be gone: nothing is removed, so no clip is dropped by mistake.
            case .noAccess, .failed: return false
            }
        }
        if assets.isEmpty { return true }
        guard await LibraryPhotos.delete(Array(assets.values)) else { return false }
        for clip in real { known[clip.cloudID] = nil }
        pictures.removeAllObjects()
        return true
    }
}
