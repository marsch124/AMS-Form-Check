import SwiftUI
import AVFoundation
import FormCheckCore

// The player: one video, muted, slow, step by step, only the cut part, round and round.
// 🚨 Never SwiftUI's `VideoPlayer`: it ends the app on the Mac. The picture is shown by `PlayerSurface`.

/// The time a video (or a pair of videos) stands at, on its own: it changes many times a second, and only the
/// small views that show it are drawn again.
@MainActor
final class PlayerClock: ObservableObject {
    @Published var time: Double = 0
}

@MainActor
final class ClipPlayer: ObservableObject {
    enum State: Equatable {
        /// 0…1 while the video is fetched from iCloud; nil = nothing to show yet.
        case loading(Double?)
        case ready, missing, noAccess, failed(String)
    }

    let player = AVPlayer()
    let clock = PlayerClock()
    /// Another object leads this player (two clips together): it neither loops nor starts by itself.
    let driven: Bool

    @Published private(set) var state: State = .loading(nil)
    @Published private(set) var playing = false
    /// The picture's size as it is seen (turned the right way up).
    @Published private(set) var size = CGSize(width: 9, height: 16)
    @Published private(set) var length: Double = 0
    @Published private(set) var range: (start: Double, end: Double) = (0, 0)
    @Published var rate: Double = 0.25 {
        didSet { if playing, !driven, !turningBack { player.rate = Float(rate) } }
    }
    /// How long one picture is shown, in seconds.
    private(set) var frame: Double = 1.0 / 60

    var isReady: Bool { state == .ready }

    /// When each picture of the video begins, as written in the file (a phone's pictures are not evenly spaced).
    /// Empty until it is read, and for very long videos: then `frame` counts.
    private var begins: [Double] = []
    private var openID: String?
    private var turn = 0
    private var generator: AVAssetImageGenerator?
    private var seeking = false
    private var wanted: Double?
    private var turningBack = false
    private var ticker: Any?
    private var notes: [NSObjectProtocol] = []

    init(driven: Bool = false) {
        self.driven = driven
        player.isMuted = true
        player.automaticallyWaitsToMinimizeStalling = false
        player.preventsDisplaySleepDuringVideoPlayback = true
        ticker = player.addPeriodicTimeObserver(forInterval: CMTime(value: 1, timescale: 30), queue: .main) { [weak self] t in
            MainActor.assumeIsolated { self?.tick(t.seconds) }
        }
        let center = NotificationCenter.default
        notes.append(center.addObserver(forName: AVPlayerItem.didPlayToEndTimeNotification, object: nil, queue: .main) { [weak self] n in
            let item = n.object as? AVPlayerItem
            MainActor.assumeIsolated {
                guard let self, let item, item === self.player.currentItem else { return }
                self.reachedEnd()
            }
        })
        // A phone call or another app stopped the video: the button must say so.
        notes.append(center.addObserver(forName: AVPlayer.rateDidChangeNotification, object: player, queue: .main) { [weak self] n in
            let why = n.userInfo?[AVPlayer.rateDidChangeReasonKey] as? AVPlayer.RateDidChangeReason
            MainActor.assumeIsolated {
                guard let self, self.playing, why == .audioSessionInterrupted || why == .appBackgrounded else { return }
                self.pause()
            }
        })
    }

    deinit {
        if let ticker { player.removeTimeObserver(ticker) }
        notes.forEach { NotificationCenter.default.removeObserver($0) }
    }

    // MARK: Opening

    /// Fetches the clip's video and makes it ready. Asked again for the same clip, it does nothing.
    func open(_ clip: Clip, again: Bool = false) async {
        if !again, openID == clip.id, state == .ready { return }
        turn += 1
        let mine = turn
        halt()
        player.replaceCurrentItem(with: nil)
        generator = nil; begins = []; wanted = nil; length = 0; range = (0, 0); clock.time = 0
        openID = clip.id
        state = .loading(nil)
        let found = await Library.shared.video(for: clip) { [weak self] p in
            guard let self, self.turn == mine, case .loading = self.state else { return }
            self.state = .loading(p)
        }
        guard turn == mine else { return }
        if Task.isCancelled { openID = nil; return }
        switch found {
        case .missing: state = .missing
        case .noAccess: state = .noAccess
        case .failed(let text): state = .failed(text)
        case .asset(let asset):
            do { try await take(asset, clip: clip, mine: mine) } catch {
                guard turn == mine else { return }
                if Task.isCancelled { openID = nil } else { state = .failed("This video could not be opened.") }
            }
        }
    }

    private struct Unplayable: Error {}

    private func take(_ asset: AVAsset, clip: Clip, mine: Int) async throws {
        let long = try await asset.load(.duration).seconds
        guard let track = try await asset.loadTracks(withMediaType: .video).first, long.isFinite, long > 0 else { throw Unplayable() }
        let (natural, turned, least, nominal) = try await track.load(.naturalSize, .preferredTransform, .minFrameDuration, .nominalFrameRate)
        guard turn == mine else { return }

        let box = CGRect(origin: .zero, size: natural).applying(turned)
        if abs(box.width) > 1, abs(box.height) > 1 { size = CGSize(width: abs(box.width), height: abs(box.height)) }
        // The shortest picture says more than the average: a slow-motion file can give a wrong average.
        if least.isNumeric, least.seconds > 0 { frame = least.seconds } else if nominal > 0 { frame = 1 / Double(nominal) } else { frame = 1.0 / 30 }
        frame = min(max(frame, 0.001), 0.2)

        let maker = AVAssetImageGenerator(asset: asset)
        maker.appliesPreferredTrackTransform = true
        maker.requestedTimeToleranceBefore = .zero
        maker.requestedTimeToleranceAfter = .zero
        maker.maximumSize = CGSize(width: 768, height: 768)
        generator = maker

        #if os(iOS)
        // Muted, and his own music goes on.
        try? AVAudioSession.sharedInstance().setCategory(.ambient, options: .mixWithOthers)
        #endif
        let item = AVPlayerItem(asset: asset)
        item.audioTimePitchAlgorithm = .varispeed
        player.replaceCurrentItem(with: item)
        var waited = 0
        while item.status == .unknown, waited < 600 {
            try await Task.sleep(for: .milliseconds(25))
            guard turn == mine else { return }
            waited += 1
        }
        guard item.status == .readyToPlay else { throw item.error ?? Unplayable() }

        length = long
        setRange(Trim.range(of: clip, length: long))
        if !driven { seek(to: range.start) }
        state = .ready

        // Up to two minutes: the exact moment of every picture, read beside the main work.
        guard long <= 120 else { return }
        Task { [weak self] in
            let list = await ClipPlayer.pictureTimes(asset: asset, track: track, length: long)
            guard let self, self.turn == mine, list.count > 1 else { return }
            self.begins = list
            let gaps = zip(list.dropFirst(), list).map { $0 - $1 }.sorted()
            self.frame = min(max(gaps[gaps.count / 2], 0.001), 0.2)
        }
    }

    /// When each picture begins. Nothing is decoded: only the times are read.
    nonisolated static func pictureTimes(asset: AVAsset, track: AVAssetTrack, length: Double) async -> [Double] {
        await Task.detached(priority: .userInitiated) {
            guard let reader = try? AVAssetReader(asset: asset) else { return [] }
            let out = AVAssetReaderTrackOutput(track: track, outputSettings: nil)
            out.alwaysCopiesSampleData = false
            guard reader.canAdd(out) else { return [] }
            reader.add(out)
            guard reader.startReading() else { return [] }
            var list: [Double] = []
            while let b = out.copyNextSampleBuffer() {
                guard CMSampleBufferGetNumSamples(b) > 0 else { continue }
                let t = CMSampleBufferGetOutputPresentationTimeStamp(b).seconds
                if t.isFinite, t > -0.0005, t < length { list.append(max(0, t)) }
            }
            guard reader.status == .completed else { return [] }
            list.sort()
            var clean: [Double] = []
            for t in list where clean.last.map({ t - $0 > 0.0005 }) ?? true { clean.append(t) }
            return clean
        }.value
    }

    // MARK: Pictures and their times

    private var lastPicture: Int { begins.isEmpty ? max(0, Int((length / frame - 0.01).rounded(.up)) - 1) : begins.count - 1 }

    /// Which picture is on show at a time.
    func picture(at t: Double) -> Int {
        let t = t + 0.00001
        guard !begins.isEmpty else { return min(max(Int(t / frame), 0), lastPicture) }
        var low = 0, high = begins.count
        while low < high { let mid = (low + high) / 2; if begins[mid] <= t { low = mid + 1 } else { high = mid } }
        return max(0, low - 1)
    }
    private func begin(of i: Int) -> Double {
        if begins.isEmpty { return Double(i) * frame }
        return i < begins.count ? begins[max(i, 0)] : length
    }
    /// A time safely inside a picture, so that rounding never shows its neighbour.
    func time(of i: Int) -> Double {
        let i = min(max(i, 0), lastPicture)
        let start = begin(of: i)
        return start + min(max(begin(of: i + 1) - start, 0.0005), frame) * 0.25
    }
    private static func stamp(_ t: Double) -> CMTime { CMTime(value: CMTimeValue((max(0, t) * 240_000).rounded(.up)), timescale: 240_000) }
    private func inVideo(_ t: Double) -> Double { min(max(t, 0), time(of: lastPicture)) }
    private var endPicture: Int { picture(at: range.end) }

    // MARK: Moving

    /// The part that is played.
    func setRange(_ new: (start: Double, end: Double)) {
        guard new.start != range.start || new.end != range.end || player.currentItem?.forwardPlaybackEndTime.isValid != true else { return }
        range = new
        guard !driven, let item = player.currentItem else { return }
        // To the end of the last picture of the part, not to its first instant.
        let end = min(length, begin(of: endPicture + 1))
        item.forwardPlaybackEndTime = end >= length - 0.001 ? .invalid : ClipPlayer.stamp(end)
        if clock.time < new.start - 0.0005 || clock.time > new.end + frame { seek(to: new.start) }
    }

    /// Goes to a time exactly. One search at a time; while it runs, only the newest wish is kept.
    func seek(to t: Double) {
        guard player.currentItem != nil else { return }
        let t = inVideo(t)
        wanted = t
        clock.time = t
        chase()
    }
    private func chase() {
        guard !seeking, let t = wanted else { return }
        wanted = nil
        seeking = true
        player.seek(to: ClipPlayer.stamp(t), toleranceBefore: .zero, toleranceAfter: .zero) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                self.seeking = false
                // Also after another clip was opened: a wish that is waiting now is always the new clip's.
                self.chase()
            }
        }
    }
    /// Goes to a time exactly and comes back when the picture is there.
    func place(_ t: Double) async {
        guard player.currentItem != nil else { return }
        let t = inVideo(t)
        wanted = nil
        clock.time = t
        _ = await player.seek(to: ClipPlayer.stamp(t), toleranceBefore: .zero, toleranceAfter: .zero)
    }

    /// One picture on (1) or back (-1).
    func step(_ n: Int) {
        guard isReady else { return }
        if playing { pause() }
        let i = min(max(picture(at: clock.time) + n, picture(at: range.start)), endPicture)
        seek(to: time(of: i))
    }

    func toggle() { if playing { pause() } else { play() } }

    func play() {
        guard isReady, !playing else { return }
        playing = true
        if picture(at: clock.time) >= endPicture || clock.time < range.start - frame { turnBack() } else { player.playImmediately(atRate: Float(rate)) }
    }
    func pause() {
        guard playing else { return }
        halt()
        guard isReady else { return }
        let now = min(max(player.currentTime().seconds, range.start), range.end)
        seek(to: time(of: picture(at: now.isFinite ? now : range.start)))
    }
    private func halt() { player.pause(); playing = false; turningBack = false }

    private func reachedEnd() { if playing, !driven { turnBack() } }
    /// Back to the start of the part, and on.
    private func turnBack() {
        guard !turningBack else { return }
        turningBack = true
        let mine = turn
        Task {
            await place(range.start)
            guard turn == mine, turningBack else { return }
            turningBack = false
            if playing { player.playImmediately(atRate: Float(rate)) }
        }
    }
    private func tick(_ t: Double) {
        guard playing, !seeking, !turningBack, t.isFinite else { return }
        clock.time = t
        if !driven, t > range.end + 2 * frame { turnBack() }
    }

    // MARK: Led by another object

    /// Runs so that the video shows `time` when the Mac's or phone's own clock shows `host`.
    func run(rate: Double, time: Double, host: CMTime) {
        guard isReady else { return }
        playing = true
        player.setRate(Float(rate), time: ClipPlayer.stamp(inVideo(time)), atHostTime: host)
    }
    /// Stands still on the picture at a time.
    func hold(_ t: Double) { halt(); seek(to: t) }
    /// Where the running video really is.
    var runningTime: Double { player.currentTime().seconds }

    // MARK: Pictures handed out

    /// The picture at a time, at most 768 points on its longer side.
    func image(at t: Double) async -> CGImage? {
        guard let generator else { return nil }
        return try? await generator.image(at: ClipPlayer.stamp(inVideo(t))).image
    }
    /// The picture on show.
    func currentImage() async -> CGImage? { await image(at: clock.time) }
    /// `count` pictures spread evenly over the part that is played.
    func images(_ count: Int) async -> [CGImage] {
        var out: [CGImage] = []
        let r = range
        for i in 0..<max(count, 0) {
            if let p = await image(at: r.start + (r.end - r.start) * (Double(i) + 0.5) / Double(count)) { out.append(p) }
        }
        return out
    }
}
