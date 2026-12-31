import AVFoundation
import Photos
#if canImport(UIKit)
import UIKit
#else
import AppKit
#endif

/// The work with Photos itself. Nothing in here belongs to the main thread: Photos calls back on its own threads,
/// and looking up names can take a moment.
enum LibraryPhotos {
    typealias Failure = Library.LibraryError

    /// Runs slow work away from the main thread.
    private static func off<T>(_ work: @escaping @Sendable () -> T) async -> T {
        await withCheckedContinuation { c in DispatchQueue.global(qos: .userInitiated).async { c.resume(returning: work()) } }
    }

    // MARK: Access

    static func access() -> Library.Access {
        switch PHPhotoLibrary.authorizationStatus(for: .readWrite) {
        case .authorized: .allowed
        case .limited: .limited
        case .notDetermined: .unknown
        default: .denied
        }
    }
    static func ask() async { _ = await PHPhotoLibrary.requestAuthorization(for: .readWrite) }

    // MARK: Names

    static func asset(_ local: String) async -> PHAsset? {
        await off {
            let o = PHFetchOptions()
            o.includeHiddenAssets = true
            return PHAsset.fetchAssets(withLocalIdentifiers: [local], options: o).firstObject
        }
    }

    /// The name that is the same on every device; nil while Photos has none that leads back to this very video.
    static func cloudName(ofLocal local: String) async -> String? {
        await off {
            guard case .success(let cloud)? = PHPhotoLibrary.shared().cloudIdentifierMappings(forLocalIdentifiers: [local])[local] else { return nil }
            let name = cloud.stringValue
            guard !name.isEmpty, case .success(let back?) = localNow(name), back == local else { return nil }
            return name
        }
    }

    /// This device's name for an iCloud name: nil = no such video here; an error = Photos could not say.
    static func localName(ofCloud name: String) async -> Result<String?, Error> { await off { localNow(name) } }

    private static func localNow(_ name: String) -> Result<String?, Error> {
        let cloud = PHCloudIdentifier(stringValue: name)
        switch PHPhotoLibrary.shared().localIdentifierMappings(for: [cloud])[cloud] {
        case .success(let local)?: return .success(local.isEmpty ? nil : local)
        case nil: return .success(nil)
        case .failure(let error)?:
            let e = error as NSError
            guard e.domain == PHPhotosErrorDomain else { return .failure(error) }
            if e.code == PHPhotosError.identifierNotFound.rawValue { return .success(nil) }
            // The same video is in the library more than once: any of them shows the movement.
            if e.code == PHPhotosError.multipleIdentifiersFound.rawValue,
               let all = e.userInfo[PHLocalIdentifiersErrorKey] as? [String], let first = all.first { return .success(first) }
            return .failure(error)
        }
    }

    // MARK: What a video is

    struct Facts { var seconds: Double; var fps: Double; var takenAt: Date? }

    static func facts(of asset: AVAsset) async throws -> Facts {
        guard let track = try? await asset.loadTracks(withMediaType: .video).first,
              let (shortest, nominal) = try? await track.load(.minFrameDuration, .nominalFrameRate),
              let length = try? await asset.load(.duration), length.isNumeric, length.seconds > 0 else { throw Failure.notAVideo }
        var taken: Date?
        if let item = try? await asset.load(.creationDate) {
            taken = try? await item.load(.dateValue)
            if taken == nil, let text = try? await item.load(.stringValue) { taken = ISO8601DateFormatter().date(from: text) }
        }
        // A camera whose clock was never set writes a day long ago; that is no day worth keeping.
        if let t = taken, t < Date(timeIntervalSince1970: 946_684_800) || t > Date().addingTimeInterval(86_400) { taken = nil }
        return Facts(seconds: length.seconds, fps: rate(shortest: shortest, nominal: Double(nominal)), takenAt: taken)
    }

    /// Pictures a second. The shortest picture tells the truth on slow-motion files (the average can read 30);
    /// one odd picture in an ordinary file must not turn 30 into 600.
    static func rate(shortest: CMTime, nominal: Double) -> Double {
        var r = shortest.isNumeric && shortest.seconds > 0 ? 1 / shortest.seconds : nominal
        if r > 260, nominal > 0 { r = nominal }
        for usual in [24.0, 25, 30, 50, 60, 100, 120, 200, 240] where abs(r - usual) / usual < 0.07 { return usual }
        return r > 0 ? (r * 100).rounded() / 100 : 30
    }

    // MARK: Putting in

    private static let albumName = "Form Check"

    /// Copies a file into Photos and returns the new video's name on this device.
    static func add(fileAt url: URL, album: Bool) async throws -> String {
        let made = Box<String>()
        do {
            try await PHPhotoLibrary.shared().performChanges {
                let request = PHAssetCreationRequest.forAsset()
                let o = PHAssetResourceCreationOptions()
                o.originalFilename = url.lastPathComponent
                request.addResource(with: .video, fileURL: url, options: o)
                made.value = request.placeholderForCreatedAsset?.localIdentifier
            }
        } catch { throw Failure.failed(words(error)) }
        guard let id = made.value else { throw Failure.failed("Photos did not say where it put the video.") }
        if album { await putInAlbum(id) }
        return id
    }

    /// The album is only there to find the clips in Photos: when it does not work out, the video is still safe.
    static func putInAlbum(_ local: String) async {
        guard let asset = await asset(local) else { return }
        let album: PHAssetCollection? = await off {
            let o = PHFetchOptions()
            o.predicate = NSPredicate(format: "title = %@", albumName)
            return PHAssetCollection.fetchAssetCollections(with: .album, subtype: .albumRegular, options: o).firstObject
        }
        try? await PHPhotoLibrary.shared().performChanges {
            let request = album.flatMap { PHAssetCollectionChangeRequest(for: $0) }
                ?? PHAssetCollectionChangeRequest.creationRequestForAssetCollection(withTitle: albumName)
            request.addAssets([asset] as NSArray)
        }
    }

    static func delete(_ assets: [PHAsset]) async -> Bool {
        do {
            try await PHPhotoLibrary.shared().performChanges { PHAssetChangeRequest.deleteAssets(assets as NSArray) }
            return true
        } catch { return false }
    }

    // MARK: Getting out

    /// The video as it was filmed (`.original`): a slow-motion video with all its pictures, not the slowed-down copy.
    static func video(_ asset: PHAsset, progress: (@MainActor (Double) -> Void)?) async throws -> AVAsset {
        let o = PHVideoRequestOptions()
        o.version = .original
        o.deliveryMode = .highQualityFormat
        o.isNetworkAccessAllowed = true
        if let progress { o.progressHandler = { p, _, _, _ in Task { @MainActor in progress(p) } } }
        let once = Once<Result<AVAsset, Error>>()
        let result = await withTaskCancellationHandler {
            await withCheckedContinuation { (c: CheckedContinuation<Result<AVAsset, Error>, Never>) in
                once.wait(c)
                let number = PHImageManager.default().requestAVAsset(forVideo: asset, options: o) { video, _, info in
                    if let video { once.give(.success(video)) }
                    else { once.give(.failure(Failure.failed((info?[PHImageErrorKey] as? Error).map(words) ?? "Photos could not open this video."))) }
                }
                once.onCancel { PHImageManager.default().cancelImageRequest(number) }
            }
        } onCancel: { once.cancel(.failure(CancellationError())) }
        return try result.get()
    }

    /// A still picture; when iCloud cannot be reached, the small one this device holds.
    static func picture(_ asset: PHAsset, pixels: CGFloat) async -> PlatformImage? {
        if let sharp = await picture(asset, pixels, .highQualityFormat, network: true) { return sharp }
        if Task.isCancelled { return nil }
        return await picture(asset, pixels, .fastFormat, network: false)
    }
    private static func picture(_ asset: PHAsset, _ pixels: CGFloat, _ mode: PHImageRequestOptionsDeliveryMode, network: Bool) async -> PlatformImage? {
        let o = PHImageRequestOptions()
        o.deliveryMode = mode
        o.resizeMode = .fast
        o.isNetworkAccessAllowed = network
        let once = Once<PlatformImage?>()
        return await withTaskCancellationHandler {
            await withCheckedContinuation { (c: CheckedContinuation<PlatformImage?, Never>) in
                once.wait(c)
                let number = PHImageManager.default().requestImage(for: asset, targetSize: CGSize(width: pixels, height: pixels),
                                                                   contentMode: .aspectFit, options: o) { image, _ in once.give(image) }
                once.onCancel { PHImageManager.default().cancelImageRequest(number) }
            }
        } onCancel: { once.cancel(nil) }
    }

    // MARK: Words

    static func words(_ error: Error) -> String {
        if case .failed(let why)? = error as? Failure { return why }
        let e = error as NSError
        if e.domain == NSURLErrorDomain { return offline }
        if e.domain == NSCocoaErrorDomain, e.code == NSFileWriteOutOfSpaceError { return full }
        if e.domain == PHPhotosErrorDomain {
            switch PHPhotosError.Code(rawValue: e.code) {
            case .networkAccessRequired, .networkError: return offline
            case .notEnoughSpace: return full
            case .invalidResource: return "Photos cannot take this kind of video."
            case .accessUserDenied, .accessRestricted: return "Photos does not allow this. Look at Form Check's access to Photos in Settings."
            case .userCancelled: return "Cancelled."
            case .libraryVolumeOffline, .switchingSystemPhotoLibrary, .relinquishingLibraryBundleToWriter: return "Photos is busy just now. Try again in a moment."
            default: break
            }
        }
        return "Photos could not do this: \(e.localizedDescription)"
    }
    private static let offline = "This video is in iCloud and could not be fetched. Check the internet connection and try again."
    private static let full = "There is not enough free storage. Free some, then try again."
}

/// A value handed out of a closure that runs on another thread.
final class Box<T>: @unchecked Sendable { var value: T? }

/// Gives one answer exactly once, whoever comes first: Photos, or the person leaving the page.
final class Once<T>: @unchecked Sendable {
    private let lock = NSLock()
    private var waiting: CheckedContinuation<T, Never>?
    private var early: T?
    private var done = false
    private var cancelled = false
    private var stop: (() -> Void)?

    func wait(_ c: CheckedContinuation<T, Never>) {
        lock.lock()
        if let early { self.early = nil; lock.unlock(); c.resume(returning: early); return }
        waiting = c
        lock.unlock()
    }
    func give(_ value: T) {
        lock.lock()
        if done { lock.unlock(); return }
        done = true
        let c = waiting
        waiting = nil
        if c == nil { early = value }
        lock.unlock()
        c?.resume(returning: value)
    }
    func onCancel(_ work: @escaping () -> Void) {
        lock.lock()
        let now = cancelled
        if !now { stop = work }
        lock.unlock()
        if now { work() }
    }
    func cancel(_ value: T) {
        lock.lock()
        cancelled = true
        let work = stop
        stop = nil
        lock.unlock()
        work?()
        give(value)
    }
}
