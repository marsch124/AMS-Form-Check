#if os(iOS)
import SwiftUI
import AVFoundation
import FormCheckCore

/// The camera itself. Everything that touches the session runs on `queue`, never on the main thread; what happened
/// comes back through `tell` on the main thread.
final class FilmCamera: NSObject, @unchecked Sendable {
    enum Event {
        /// Ready to film, with the pictures a second it will really use.
        case ready(Int)
        case problem(String)
        /// Something else (a call, another app beside this one) has the camera just now.
        case paused
        case began
        /// The picture stands upright (true) or lies on its side.
        case turned(Bool)
        /// The file is whole when `error` is nil.
        /// The number is where a hit was heard, in seconds from the start of the film.
        case ended(URL, String?, Double?)
    }
    let session = AVCaptureSession()
    /// Set and called on the main thread only.
    @MainActor var tell: ((Event) -> Void)?

    private let queue = DispatchQueue(label: "com.schabbauer.AMSFormCheck.camera", qos: .userInitiated)
    private let output = AVCaptureMovieFileOutput()
    private let ear = FilmEar()
    private var device: AVCaptureDevice?
    private var rate = 0
    private var wanted = false
    private var watching: [NSObjectProtocol] = []
    /// Says how the device is held, for the picture on the screen and for the film.
    @MainActor private var level: AVCaptureDevice.RotationCoordinator?
    @MainActor private var levelWatch: NSKeyValueObservation?
    @MainActor weak var layer: AVCaptureVideoPreviewLayer? { didSet { if layer !== oldValue { follow() } } }
    @MainActor private var levelDevice: AVCaptureDevice?

    private func say(_ e: Event) { DispatchQueue.main.async { MainActor.assumeIsolated { self.tell?(e) } } }

    // MARK: Opening and closing

    /// `listening`: the microphone is used to hear the hit. No sound is ever put into the film.
    func open(front: Bool, rate target: Int, listening: Bool) {
        queue.async { [self] in
            wanted = true
            watch()
            guard let found = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: front ? .front : .back) else {
                say(.problem(front ? "This device has no front camera." : "This device has no camera on the back.")); return
            }
            do {
                try setUp(found, target, listening)
            } catch {
                say(.problem("The camera could not be opened: \(error.localizedDescription)")); return
            }
            if !session.isRunning { session.startRunning() }
            DispatchQueue.main.async { MainActor.assumeIsolated { self.levelDevice = found; self.follow() } }
            if session.isInterrupted { say(.paused) } else if session.isRunning { say(.ready(rate)) }
            else { say(.problem("The camera did not start. Close this page and open it again.")) }
        }
    }

    private func setUp(_ found: AVCaptureDevice, _ target: Int, _ listening: Bool) throws {
        let input = try AVCaptureDeviceInput(device: found)
        session.beginConfiguration()
        defer { session.commitConfiguration() }
        // The sound settings are made in FilmSounds, for the tones and the microphone together.
        session.automaticallyConfiguresApplicationAudioSession = false
        for old in session.inputs { session.removeInput(old) }
        guard session.canAddInput(input) else { throw NSError(domain: "FormCheck", code: 1, userInfo: [NSLocalizedDescriptionKey: "it is in use"]) }
        session.addInput(input)
        if session.outputs.isEmpty {
            guard session.canAddOutput(output) else { throw NSError(domain: "FormCheck", code: 2, userInfo: [NSLocalizedDescriptionKey: "it cannot film"]) }
            session.addOutput(output)
            output.movieFragmentInterval = .invalid
        }
        // iOS 26 may start an output late to show the picture sooner; the first take would then wait for it.
        if output.isDeferredStartSupported, output.isDeferredStartEnabled { output.isDeferredStartEnabled = false }
        // Without the microphone the film is made all the same, only the hit is not found.
        if listening, let mic = AVCaptureDevice.default(for: .audio), let sound = try? AVCaptureDeviceInput(device: mic), session.canAddInput(sound) {
            session.addInput(sound)
            if !session.outputs.contains(ear.output), session.canAddOutput(ear.output) { session.addOutput(ear.output) }
        }
        output.connection(with: .audio)?.isEnabled = false
        // The chosen format decides, not a preset.
        if session.canSetSessionPreset(.inputPriority) { session.sessionPreset = .inputPriority }
        try found.lockForConfiguration()
        defer { found.unlockForConfiguration() }
        if let best = Self.best(of: found, target) {
            found.activeFormat = best.format
            // At the format's own limit its own exact duration is used: a rounded one could be refused.
            let length = Double(target) >= best.range.maxFrameRate ? best.range.minFrameDuration : CMTime(value: 1, timescale: CMTimeScale(target))
            found.activeVideoMinFrameDuration = length
            found.activeVideoMaxFrameDuration = length
            rate = Int((1 / length.seconds).rounded())
        }
        if found.isFocusModeSupported(.continuousAutoFocus) { found.focusMode = .continuousAutoFocus }
        if found.isExposureModeSupported(.continuousAutoExposure) { found.exposureMode = .continuousAutoExposure }
        device = found
        if let wire = output.connection(with: .video) {
            if wire.isVideoStabilizationSupported { wire.preferredVideoStabilizationMode = .off }
            if output.availableVideoCodecTypes.contains(.hevc) { output.setOutputSettings([AVVideoCodecKey: AVVideoCodecType.hevc], for: wire) }
        }
    }

    /// The 1920 × 1080 format that reaches the wanted pictures a second, else the fastest one it has.
    private static func best(of device: AVCaptureDevice, _ target: Int) -> (format: AVCaptureDevice.Format, range: AVFrameRateRange)? {
        var all: [(format: AVCaptureDevice.Format, range: AVFrameRateRange)] = []
        for f in device.formats {
            let d = CMVideoFormatDescriptionGetDimensions(f.formatDescription)
            guard d.width == 1920, d.height == 1080 else { continue }
            for r in f.videoSupportedFrameRateRanges { all.append((f, r)) }
        }
        func score(_ x: (format: AVCaptureDevice.Format, range: AVFrameRateRange)) -> Double {
            let reaches = x.range.minFrameRate <= Double(target) && x.range.maxFrameRate >= Double(target)
            var s = reaches ? 10_000 : min(x.range.maxFrameRate, Double(target)) * 10
            // Plain 8-bit colour plays everywhere and is quickest to step through; full sharpness before joined pixels.
            if CMFormatDescriptionGetMediaSubType(x.format.formatDescription) == kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange { s += 4 }
            if !x.format.isVideoBinned { s += 2 }
            return s
        }
        return all.max { score($0) < score($1) }
    }

    func close() {
        queue.async { [self] in
            wanted = false
            if output.isRecording { output.stopRecording() }
            if session.isRunning { session.stopRunning() }
            watching.forEach { NotificationCenter.default.removeObserver($0) }
            watching = []
        }
        DispatchQueue.main.async { MainActor.assumeIsolated { self.levelWatch = nil; self.level = nil } }
    }

    private func watch() {
        guard watching.isEmpty else { return }
        let c = NotificationCenter.default
        watching = [
            c.addObserver(forName: AVCaptureSession.wasInterruptedNotification, object: session, queue: nil) { [weak self] _ in self?.say(.paused) },
            c.addObserver(forName: AVCaptureSession.interruptionEndedNotification, object: session, queue: nil) { [weak self] _ in self?.again() },
            c.addObserver(forName: AVCaptureSession.runtimeErrorNotification, object: session, queue: nil) { [weak self] _ in self?.again() },
        ]
    }
    /// After a call, or when the camera system stopped by itself: start once more.
    private func again() {
        queue.async { [self] in
            guard wanted else { return }
            if !session.isRunning { session.startRunning() }
            say(session.isRunning && !session.isInterrupted ? .ready(rate) : .paused)
        }
    }

    // MARK: How the device is held

    @MainActor private func follow() {
        guard let layer, let levelDevice else { return }
        let c = AVCaptureDevice.RotationCoordinator(device: levelDevice, previewLayer: layer)
        level = c
        turn(layer, c.videoRotationAngleForHorizonLevelPreview)
        levelWatch = c.observe(\.videoRotationAngleForHorizonLevelPreview, options: [.new]) { [weak self] c, _ in
            let angle = c.videoRotationAngleForHorizonLevelPreview
            DispatchQueue.main.async { MainActor.assumeIsolated { if let self, let layer = self.layer { self.turn(layer, angle) } } }
        }
    }
    @MainActor private func turn(_ layer: AVCaptureVideoPreviewLayer, _ angle: CGFloat) {
        tell?(.turned(Int(angle.rounded()) % 180 == 90))
        if let wire = layer.connection, wire.isVideoRotationAngleSupported(angle) { wire.videoRotationAngle = angle }
    }

    // MARK: Filming

    /// Films into a new file and stops by itself after `seconds`.
    @MainActor func film(seconds: Double) {
        let angle = level?.videoRotationAngleForHorizonLevelCapture
        queue.async { [self] in
            guard session.isRunning, !session.isInterrupted, !output.isRecording, let wire = output.connection(with: .video), wire.isActive else {
                say(.problem("The camera is not ready. Close this page and open it again.")); return
            }
            if let angle, wire.isVideoRotationAngleSupported(angle) { wire.videoRotationAngle = angle }
            ear.begin()
            output.maxRecordedDuration = CMTime(seconds: seconds, preferredTimescale: 600)
            let url = FileManager.default.temporaryDirectory.appendingPathComponent("Form Check \(UUID().uuidString.prefix(8)).mov")
            output.startRecording(to: url, recordingDelegate: self)
        }
    }
    /// Films broken off when the app was closed in the middle: they cannot be played. (A whole take leaves this
    /// folder at once, see `FilmTakes`.)
    static func sweep() {
        DispatchQueue.global(qos: .utility).async {
            let fm = FileManager.default
            let files = (try? fm.contentsOfDirectory(at: fm.temporaryDirectory, includingPropertiesForKeys: [.creationDateKey])) ?? []
            for f in files where f.lastPathComponent.hasPrefix("Form Check ") && f.pathExtension == "mov" {
                if let made = try? f.resourceValues(forKeys: [.creationDateKey]).creationDate, made < Date().addingTimeInterval(-86_400) { try? fm.removeItem(at: f) }
            }
        }
    }
    func stop() { queue.async { [self] in if output.isRecording { output.stopRecording() } } }
}

extension FilmCamera: AVCaptureFileOutputRecordingDelegate {
    func fileOutput(_ output: AVCaptureFileOutput, didStartRecordingTo fileURL: URL, startPTS: CMTime, from connections: [AVCaptureConnection]) {
        ear.filmBegan(at: startPTS.seconds)
        say(.began)
    }
    func fileOutput(_ output: AVCaptureFileOutput, didFinishRecordingTo url: URL, from connections: [AVCaptureConnection], error: Error?) {
        let hit = ear.end(length: output.recordedDuration.seconds)
        guard let error else { say(.ended(FilmTakes.keep(url), nil, hit)); return }
        let e = error as NSError
        // Stopping at the set length, or by a call, comes as an "error" although the file is whole.
        if e.userInfo[AVErrorRecordingSuccessfullyFinishedKey] as? Bool == true { say(.ended(FilmTakes.keep(url), nil, hit)); return }
        say(.ended(url, e.domain == AVFoundationErrorDomain && e.code == AVError.diskFull.rawValue
                   ? "The storage is full. Free some, then film again." : "The film was broken off: \(e.localizedDescription)", nil))
    }
}

/// Hears the hit while filming. Only how loud it was is noted, 200 times a second, and forgotten with the next take;
/// no sound is kept anywhere.
private final class FilmEar: NSObject, AVCaptureAudioDataOutputSampleBufferDelegate, @unchecked Sendable {
    let output = AVCaptureAudioDataOutput()
    private let queue = DispatchQueue(label: "com.schabbauer.AMSFormCheck.ear", qos: .userInitiated)
    private var finder: HitFinder?
    private var start: Double?
    override init() { super.init(); output.setSampleBufferDelegate(self, queue: queue) }

    func begin() { queue.sync { finder = HitFinder(); start = nil } }
    func filmBegan(at time: Double) { queue.sync { start = time.isFinite ? time : nil } }
    /// Where the hit was, in seconds of the film; nil when none was heard.
    func end(length: Double) -> Double? {
        queue.sync {
            defer { finder = nil; start = nil }
            guard let start else { return nil }
            return finder?.hit(from: start, length: length)
        }
    }

    func captureOutput(_ output: AVCaptureOutput, didOutput b: CMSampleBuffer, from connection: AVCaptureConnection) {
        guard finder != nil, let format = CMSampleBufferGetFormatDescription(b), let about = CMAudioFormatDescriptionGetStreamBasicDescription(format)?.pointee else { return }
        let time = CMSampleBufferGetPresentationTimeStamp(b).seconds
        let count = CMSampleBufferGetNumSamples(b)
        guard count > 0, let block = CMSampleBufferGetDataBuffer(b) else { return }
        var length = 0, raw: UnsafeMutablePointer<CChar>?
        guard CMBlockBufferGetDataPointer(block, atOffset: 0, lengthAtOffsetOut: &length, totalLengthOut: nil, dataPointerOut: &raw) == noErr, let raw else { return }
        // The first channel is enough. Channels lie one after the other, or by turns.
        let apart = about.mFormatFlags & kAudioFormatFlagIsNonInterleaved != 0 ? 1 : max(1, Int(about.mChannelsPerFrame))
        var samples = [Float](repeating: 0, count: count)
        let isFloat = about.mFormatFlags & kAudioFormatFlagIsFloat != 0
        guard about.mBitsPerChannel == (isFloat ? 32 : 16) else { return }
        let width = isFloat ? 4 : 2
        for i in 0..<count where (i * apart + 1) * width <= length {
            let at = UnsafeRawPointer(raw) + i * apart * width
            samples[i] = isFloat ? at.loadUnaligned(as: Float.self) : Float(at.loadUnaligned(as: Int16.self)) / 32_768
        }
        samples.withUnsafeBufferPointer { finder?.add($0, rate: about.mSampleRate, at: time) }
    }
}

/// The live picture. It shows all that is filmed, nothing cut off at the edges.
struct FilmPreview: UIViewRepresentable {
    var camera: FilmCamera
    final class LayerView: UIView {
        override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
        var preview: AVCaptureVideoPreviewLayer { layer as! AVCaptureVideoPreviewLayer }
    }
    func makeUIView(context: Context) -> LayerView {
        let v = LayerView()
        v.backgroundColor = .black
        v.preview.videoGravity = .resizeAspect
        v.preview.session = camera.session
        camera.layer = v.preview
        return v
    }
    func updateUIView(_ v: LayerView, context: Context) {}
}
#endif
