import SwiftUI
import AVFoundation
import FormCheckCore

/// Whole takes that are not in Photos yet. They wait in a folder of their own that nothing empties, so a take
/// outlives a refused save and even the end of the app.
enum FilmTakes {
    /// What the take is of; kept beside it as a small file.
    struct Slip: Codable, Equatable { var personID: String; var movementID: String; var filmedAt: Date
        /// Photos has the video already, under this name; only the entry in Form Check is missing.
        var inPhotos: String? = nil }
    struct Left: Equatable { var url: URL; var slip: Slip? }

    private static var folder: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Takes")
    }
    private static func slipFile(_ take: URL) -> URL { take.deletingPathExtension().appendingPathExtension("json") }

    /// Moves a finished film here; where it could not be moved, it is used from where it lies.
    static func keep(_ url: URL) -> URL {
        let to = folder.appendingPathComponent(url.lastPathComponent)
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try FileManager.default.moveItem(at: url, to: to)
            return to
        } catch { return url }
    }
    static func write(_ slip: Slip, for take: URL) {
        if let data = try? JSONEncoder().encode(slip) { try? data.write(to: slipFile(take), options: .atomic) }
    }
    static func remove(_ take: URL) {
        try? FileManager.default.removeItem(at: take)
        try? FileManager.default.removeItem(at: slipFile(take))
    }
    /// The takes that are still waiting, oldest first.
    static func left() -> [Left] {
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.creationDateKey])) ?? []
        func made(_ url: URL) -> Date { (try? url.resourceValues(forKeys: [.creationDateKey]).creationDate) ?? .distantPast }
        return files.filter { $0.pathExtension == "mov" }.sorted { made($0) < made($1) }.map { url in
            Left(url: url, slip: (try? Data(contentsOf: slipFile(url))).flatMap { try? JSONDecoder().decode(Slip.self, from: $0) })
        }
    }
}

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
    /// Photos has not answered for a while: the page may be closed, saving goes on.
    @Published private(set) var slow = false
    /// One line about the last thing that went wrong, until the next Start.
    @Published private(set) var trouble: String?
    /// Takes from before that never reached Photos.
    @Published private(set) var left: [FilmTakes.Left] = []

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
    /// Whose clip of what the take in hand is; an old take may be of something else than this page.
    private var slip: FilmTakes.Slip?
    /// Filming has ended as he wanted, but the camera has not handed over the film yet: it must not be thrown away.
    private var owed = false
    /// Time to finish saving when the app leaves the screen.
    private var hold: BackgroundHold?
    /// The take that is going into Photos right now, so a new page does not offer it once more.
    private static var onItsWay: URL?
    private func keepAwake() { if hold == nil { hold = BackgroundHold("Save a take") } }
    private func letSleep() { hold?.end(); hold = nil }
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
            else if case .ended(let url, _) = event { FilmTakes.remove(url) }
        }
        FilmCamera.sweep()
        if !busy { left = FilmTakes.left().filter { $0.url != file && $0.url != FilmTake.onItsWay } }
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
    /// The page is closing: a take that is being filmed is thrown away. One that is being saved is still saved, and
    /// one that could not be saved waits in `FilmTakes` for the next visit.
    func leave() {
        gone = true
        clock?.cancel(); guardian?.cancel()
        #if os(iOS)
        if FilmTake.hasCamera {
            UIApplication.shared.isIdleTimerDisabled = false
            // The film is still to come: this object stays until it is there and saved.
            if owed { eye.tell = { self.heard($0) } }
            eye.close()
            sounds.close()
        }
        #endif
        if phase != .finishing, phase != .saving { letSleep() }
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
        // iOS ends the film now; it still has to be handed over and saved.
        if case .filming = phase, !pretend { keepAwake() }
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
        owed = false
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
        owed = true
        keepAwake()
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
            letSleep()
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
            if busy, phase != .saving { phase = .idle; letSleep() }
        case .began: began()
        case .ended(let url, let error):
            guardian?.cancel(); clock?.cancel()
            let wanted = owed
            owed = false
            if gone { eye.tell = nil }
            // Closed in the middle: not a take to keep.
            let expected: Bool = switch phase { case .starting, .filming, .finishing: true; default: false }
            guard wanted || (!gone && expected) else { FilmTakes.remove(url); letSleep(); return }
            if let error {
                FilmTakes.remove(url)
                if expected { phase = .idle; trouble = error }
                letSleep()
                return
            }
            let new = FilmTakes.Slip(personID: personID, movementID: movementID, filmedAt: filmedAt)
            FilmTakes.write(new, for: url)
            // Handed over after the page had given up on it: it is offered, not lost.
            guard expected else { left = FilmTakes.left(); letSleep(); return }
            if !gone { sounds.play(.end) }
            file = url; slip = new
            save()
        }
    }
    #endif

    // MARK: Saving

    /// Into Photos, then into Form Check. Until Photos has it the file stays, so nothing filmed is lost on the way.
    func save() {
        guard phase != .saving else { return }
        phase = .saving
        keepAwake()
        let patience = Task { try? await Task.sleep(nanoseconds: 20_000_000_000); if !Task.isCancelled { slow = true } }
        Task {
            defer { patience.cancel(); slow = false; letSleep() }
            if entry == nil {
                guard let file else { phase = .idle; return }
                let of = slip ?? FilmTakes.Slip(personID: personID, movementID: movementID, filmedAt: filmedAt)
                FilmTake.onItsWay = file
                defer { FilmTake.onItsWay = nil }
                do {
                    let s: Library.Saved
                    if let there = of.inPhotos, let found = try? await Library.shared.adopt(localIdentifier: there) { s = found }
                    else {
                        s = try await Library.shared.add(fileAt: file) { name in
                            var noted = of; noted.inPhotos = name
                            slip = noted
                            FilmTakes.write(noted, for: file)
                        }
                    }
                    entry = Clip(personID: of.personID, movementID: of.movementID, cloudID: s.cloudID, takenAt: of.filmedAt, seconds: s.seconds, fps: s.fps)
                    dropFile()
                } catch {
                    phase = .unsaved("This take is not saved yet. \(Library.shared.words(for: error)) It is kept: if you close this page, Film offers it again next time.")
                    return
                }
            }
            keepEntry()
        }
    }
    private func keepEntry() {
        guard let clip = entry else { return }
        guard let store, store.saveClip(clip) else {
            phase = .unsaved("The video is in Photos, but Form Check could not put it on its list. If you close this page, get it with \"Bring in\", From Photos.")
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
        if let file { FilmTakes.remove(file) }
        file = nil; slip = nil
    }
    func another() {
        entry = nil; trouble = nil; phase = .idle
    }

    // MARK: A take from before

    /// "Driver, 31 Dec 14:32" for the oldest one, which is the one the buttons are about.
    var leftWords: String {
        guard let first = left.first else { return "" }
        let count = left.count == 1 ? "1 take was not saved last time" : "\(left.count) takes were not saved last time. The oldest"
        guard let s = first.slip else { return left.count == 1 ? count + "." : "\(left.count) takes were not saved last time. The oldest comes first." }
        let title = store?.all.movement(s.movementID)?.title ?? "Movement"
        return "\(count): \(title), \(Words.day(s.filmedAt)) \(s.filmedAt.formatted(date: .omitted, time: .shortened))."
    }
    func saveLeft() {
        guard phase == .idle, !left.isEmpty else { return }
        let first = left.removeFirst()
        let made = (try? first.url.resourceValues(forKeys: [.creationDateKey]).creationDate) ?? Date()
        var s = first.slip ?? FilmTakes.Slip(personID: personID, movementID: movementID, filmedAt: made)
        // Its movement or person was removed meanwhile: it goes where he is now.
        if let data = store?.all {
            if data.movement(s.movementID) == nil { s.movementID = movementID }
            if data.person(s.personID) == nil { s.personID = personID }
        }
        trouble = nil
        file = first.url; slip = s
        save()
    }
    func removeLeft() {
        guard phase == .idle, !left.isEmpty else { return }
        FilmTakes.remove(left.removeFirst().url)
    }

    static func sample(for sport: Sport) -> String {
        switch sport { case .golf: "golf-a"; case .swim: "swim-a"; case .run, .other: "run-a" }
    }
}
