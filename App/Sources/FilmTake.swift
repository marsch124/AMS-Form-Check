import SwiftUI
import AVFoundation
import FormCheckCore

/// One visit to the Film page: the camera, the countdown, the take, and saving it.
@MainActor
final class FilmTake: ObservableObject {
    enum Way { case countdown, press }
    enum Camera: Equatable {
        case starting, ready, paused, refused, problem(String)
        /// A Mac, the simulator, or a test: no camera is touched.
        case none
    }
    enum Phase: Equatable {
        case idle
        /// "Films in 3"
        case counting(Int)
        /// Start was given, the camera has not begun yet.
        case starting
        /// Seconds left (countdown) or seconds so far (I press).
        case filming(Int)
        case finishing, saving
        case saved(String)
        /// The take is still here and can be saved once more.
        case unsaved(String)
    }
    @Published private(set) var phase: Phase = .idle
    @Published private(set) var camera: Camera = .starting
    @Published var way: Way = .countdown
    @Published private(set) var front = false
    /// The pictures a second the camera really films with.
    @Published private(set) var rate = 0
    /// One line about the last thing that went wrong, until the next Start.
    @Published private(set) var trouble: String?

    /// The demo shows a drawn picture instead of the camera and "films" a drawn sample.
    let pretend = Store.isDemo
    static var hasCamera: Bool {
        #if os(iOS) && !targetEnvironment(simulator)
        return !Store.isDemo && !Store.isUITesting
        #else
        return false
        #endif
    }
    /// Filming by hand stops here by itself.
    static let longest = 60

    #if os(iOS)
    let eye = FilmCamera()
    #endif
    private let sounds = FilmSounds(on: FilmTake.hasCamera)
    private weak var store: Store?
    private var movementID = "", personID = ""
    private var clock: Task<Void, Never>?
    private var guardian: Task<Void, Never>?
    private var gone = false
    /// Stop was pressed before the camera had begun.
    private var stopSoon = false
    private var file: URL?
    private var filmedAt = Date()
    /// The video is in Photos already, only Form Check's own entry is missing.
    private var entry: Clip?

    var busy: Bool { switch phase { case .idle, .saved, .unsaved: false; default: true } }
    var canStart: Bool { phase == .idle && (camera == .ready || pretend) }

    // MARK: Opening and leaving

    func open(store: Store, movementID: String, personID: String) {
        self.store = store; self.movementID = movementID; self.personID = personID
        gone = false
        guard FilmTake.hasCamera else { camera = pretend ? .ready : .none; return }
        #if os(iOS)
        UIApplication.shared.isIdleTimerDisabled = true
        eye.tell = { [weak self] event in
            if let self { self.heard(event) }
            else if case .ended(let url, _) = event { try? FileManager.default.removeItem(at: url) }
        }
        FilmCamera.sweep()
        Task {
            let allowed = AVCaptureDevice.authorizationStatus(for: .video) == .notDetermined
                ? await AVCaptureDevice.requestAccess(for: .video) : AVCaptureDevice.authorizationStatus(for: .video) == .authorized
            guard !gone else { return }
            guard allowed else { camera = .refused; return }
            sounds.open()
            eye.open(front: front, rate: FilmPrefs.fps)
            // Asked now, not after the first take: he may be standing five metres away then.
            await Library.shared.askAccess()
        }
        #endif
    }
    /// The page is closing: a take that is being filmed is thrown away, one that is being saved is still saved.
    func leave() {
        gone = true
        clock?.cancel(); guardian?.cancel()
        #if os(iOS)
        if FilmTake.hasCamera {
            UIApplication.shared.isIdleTimerDisabled = false
            eye.close()
            sounds.close()
        }
        #endif
        if case .unsaved = phase { dropFile() }
    }
    func switchCamera() {
        guard phase == .idle, FilmTake.hasCamera else { front.toggle(); return }
        front.toggle()
        camera = .starting
        trouble = nil
        #if os(iOS)
        eye.open(front: front, rate: FilmPrefs.fps)
        #endif
    }
    /// Another app came to the front: a countdown must not run on unseen.
    func wentAway() {
        if case .counting = phase { clock?.cancel(); phase = .idle }
    }

    // MARK: A take

    func start() {
        guard canStart else { return }
        trouble = nil
        stopSoon = false
        if way == .press { begin(); return }
        let from = FilmPrefs.countdown
        phase = .counting(from)
        sounds.play(.beep)
        clock = Task {
            for left in stride(from: from - 1, through: 0, by: -1) {
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                if Task.isCancelled { return }
                if left > 0 { phase = .counting(left); sounds.play(.beep) }
            }
            begin()
        }
    }

    private func begin() {
        phase = .starting
        filmedAt = Date()
        if pretend { began(); return }
        #if os(iOS)
        eye.film(seconds: Double(way == .countdown ? FilmPrefs.seconds : FilmTake.longest))
        watch(5, "The camera did not begin to film.")
        #endif
    }

    private func began() {
        guard phase == .starting, !gone else { return }
        guardian?.cancel()
        sounds.play(.start)
        filmedAt = Date()
        if stopSoon { finish(); return }
        let whole = way == .countdown ? FilmPrefs.seconds : FilmTake.longest, down = way == .countdown
        phase = .filming(down ? whole : 0)
        clock = Task {
            for i in 1...whole {
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                if Task.isCancelled { return }
                if i < whole { phase = .filming(down ? whole - i : i) }
            }
            // The camera stops by itself at the set length; this is what the screen says meanwhile.
            finish()
        }
    }

    /// Stop: in the countdown back to the start, while filming the take ends here and is kept.
    func stop() {
        switch phase {
        case .counting: clock?.cancel(); phase = .idle
        case .starting: stopSoon = true
        case .filming: finish()
        default: break
        }
    }
    private func finish() {
        clock?.cancel()
        phase = .finishing
        if pretend { sounds.play(.end); savePretend(); return }
        #if os(iOS)
        // At the set length the camera ends by itself; a moment later it is told to, in case it did not.
        eye.stop()
        watch(10, "The camera did not hand over the film.")
        #endif
    }

    /// When the camera does not answer, the page says so instead of waiting for ever; the camera is opened afresh.
    private func watch(_ seconds: Double, _ words: String) {
        guardian?.cancel()
        guardian = Task {
            try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
            if Task.isCancelled || gone { return }
            clock?.cancel()
            phase = .idle
            trouble = words + " Try once more."
            #if os(iOS)
            camera = .starting
            eye.stop()
            eye.open(front: front, rate: FilmPrefs.fps)
            #endif
        }
    }

    #if os(iOS)
    private func heard(_ e: FilmCamera.Event) {
        switch e {
        case .ready(let r): rate = r; camera = .ready
        case .paused:
            camera = .paused
            if case .counting = phase { clock?.cancel(); phase = .idle }
        case .problem(let words):
            camera = .problem(words)
            guardian?.cancel(); clock?.cancel()
            if busy, phase != .saving { phase = .idle }
        case .began: began()
        case .ended(let url, let error):
            guardian?.cancel(); clock?.cancel()
            // Closed in the middle, or handed over after the page had given up on it: not a take to keep.
            let expected: Bool = switch phase { case .starting, .filming, .finishing: true; default: false }
            guard !gone, expected else { try? FileManager.default.removeItem(at: url); return }
            sounds.play(.end)
            if let error {
                try? FileManager.default.removeItem(at: url)
                phase = .idle; trouble = error
                return
            }
            file = url
            save()
        }
    }
    #endif

    // MARK: Saving

    /// Into Photos, then into Form Check. Until both are done the file stays, so nothing filmed is lost on the way.
    func save() {
        phase = .saving
        Task {
            if entry == nil {
                guard let file else { phase = .idle; return }
                do {
                    let s = try await Library.shared.add(fileAt: file)
                    entry = Clip(personID: personID, movementID: movementID, cloudID: s.cloudID, takenAt: filmedAt, seconds: s.seconds, fps: s.fps)
                    dropFile()
                } catch {
                    phase = .unsaved(Library.shared.words(for: error))
                    if gone { dropFile() }
                    return
                }
            }
            keepEntry()
        }
    }
    private func keepEntry() {
        guard let clip = entry else { return }
        guard let store, store.saveClip(clip) else {
            phase = .unsaved("The video is in Photos, but Form Check could not put it on its list.")
            return
        }
        entry = nil
        phase = .saved(clip.id)
    }
    private func savePretend() {
        phase = .saving
        let sport = store?.all.movement(movementID)?.knownSport ?? .other
        entry = Clip(personID: personID, movementID: movementID, sample: FilmTake.sample(for: sport), takenAt: filmedAt, seconds: SampleVideo.length, fps: Double(SampleVideo.rate))
        keepEntry()
    }
    private func dropFile() {
        if let file { try? FileManager.default.removeItem(at: file) }
        file = nil
    }
    func another() {
        dropFile(); entry = nil; trouble = nil; phase = .idle
    }

    static func sample(for sport: Sport) -> String {
        switch sport { case .golf: "golf-a"; case .swim: "swim-a"; case .run, .other: "run-a" }
    }
}
