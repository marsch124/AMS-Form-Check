import SwiftUI
import AVFoundation
import FormCheckCore

/// Whole takes that are not in Photos yet. They wait in a folder of their own that nothing empties, so a take
/// outlives a refused save and even the end of the app.
enum FilmTakes {
    /// What the take is of; kept beside it as a small file.
    struct Slip: Codable, Equatable { var personID: String; var movementID: String; var filmedAt: Date
        /// Photos has the video already, under this name; only the entry in Form Check is missing.
        var inPhotos: String? = nil
        /// Where the hit was heard, in seconds of the film.
        var hit: Double? = nil }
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
    enum Way { case countdown, row, press }
    /// "10 in a row"
    static let rowLength = 10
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
        /// Between two of ten in a row: seconds until the next one is filmed.
        case resting(Int)
        /// Ten in a row has ended, with so many saved.
        case rowDone(Int)
        case saved(String)
        /// The take is still here and can be saved once more.
        case unsaved(String)
    }
    @Published private(set) var phase: Phase = .idle
    @Published private(set) var camera: Camera = .starting
    @Published var way: Way = .countdown
    @Published private(set) var front = false
    /// How many of ten in a row are saved.
    @Published private(set) var row = 0
    /// Golf: the last take was cut around its hit (true), or no hit was heard (false); nil = it was not listened for.
    @Published private(set) var cutAtHit: Bool?
    /// Of the takes of this row: cut around the hit, and whole because none was heard.
    @Published private(set) var cuts = 0
    @Published private(set) var wholes = 0
    /// Golf swings should be cut at the hit, but Form Check may not use the microphone.
    @Published private(set) var deaf = false
    /// The live picture stands upright.
    @Published private(set) var tall = true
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
    private var listening = false
    /// Stop was pressed in a row: the take in hand is kept, then the row ends.
    private var lastOfRow = false
    /// One second; in the screen tests a tenth, so ten takes do not last for minutes.
    private static let second: UInt64 = Store.isUITesting ? 100_000_000 : 1_000_000_000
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
    /// The take in hand is an old one that was offered again: no row goes on after it.
    private var leftOne = false

    var busy: Bool { switch phase { case .idle, .saved, .unsaved, .rowDone: false; default: true } }
    var canStart: Bool { phase == .idle && (camera == .ready || pretend) }

    // MARK: Opening and leaving

    func open(store: Store, movementID: String, personID: String) {
        self.store = store; self.movementID = movementID; self.personID = personID
        gone = false
        // Clips on their way to the other person wait: the camera needs the whole device.
        TogetherLink.shared.filming = true
        guard FilmTake.hasCamera else { camera = pretend ? .ready : .none; return }
        #if os(iOS)
        UIApplication.shared.isIdleTimerDisabled = true
        eye.tell = { [weak self] event in
            if let self { self.heard(event) }
            else if case .ended(let url, _, _) = event { FilmTakes.remove(url) }
        }
        FilmCamera.sweep()
        if !busy { left = FilmTakes.left().filter { $0.url != file && $0.url != FilmTake.onItsWay } }
        Task {
            let allowed = AVCaptureDevice.authorizationStatus(for: .video) == .notDetermined
                ? await AVCaptureDevice.requestAccess(for: .video) : AVCaptureDevice.authorizationStatus(for: .video) == .authorized
            guard !gone else { return }
            guard allowed else { camera = .refused; return }
            let golf = store.all.movement(movementID)?.knownSport == .golf
            if golf, FilmPrefs.cutsAtHit { listening = await AVCaptureDevice.requestAccess(for: .audio); deaf = !listening } else { listening = false; deaf = false }
            guard !gone else { return }
            sounds.open(listening: listening) { [weak self] in
                guard let self, !self.gone else { return }
                self.eye.open(front: self.front, rate: FilmPrefs.fps, listening: self.listening)
            }
            // Asked now, not after the first take: he may be standing five metres away then.
            await Library.shared.askAccess()
        }
        #endif
    }
    /// The page is closing: a take that is being filmed is thrown away. One that is being saved is still saved, and
    /// one that could not be saved waits in `FilmTakes` for the next visit.
    func leave() {
        gone = true
        TogetherLink.shared.filming = false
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
        eye.open(front: front, rate: FilmPrefs.fps, listening: listening)
        #endif
    }
    /// Another app came to the front: a countdown must not run on unseen.
    func wentAway() {
        if waits { clock?.cancel(); phase = afterRow }
        // iOS ends the film now; it still has to be handed over and saved.
        if case .filming = phase, !pretend { keepAwake() }
    }

    // MARK: A take

    func start() {
        guard canStart else { return }
        trouble = nil; leftOne = false
        stopSoon = false; lastOfRow = false; cutAtHit = nil
        row = 0; cuts = 0; wholes = 0
        if way == .press { begin(); return }
        countDown()
    }
    private func countDown() {
        let from = FilmPrefs.countdown
        phase = .counting(from)
        sounds.play(.beep)
        clock = Task {
            for left in stride(from: from - 1, through: 0, by: -1) {
                try? await Task.sleep(nanoseconds: FilmTake.second)
                if Task.isCancelled { return }
                if left > 0 { phase = .counting(left); sounds.play(.beep) }
            }
            begin()
        }
    }

    /// He stands away from the iPhone and nothing is being filmed.
    private var waits: Bool { switch phase { case .counting, .resting: true; default: false } }
    /// Where the page goes when a take or a row ends without a clip of its own to show.
    private var afterRow: Phase { way == .row && row > 0 ? .rowDone(row) : .idle }

    /// The next one of ten: a while to walk up and take a ball, then the countdown.
    private func rest() {
        let wait = FilmPrefs.rest - FilmPrefs.countdown
        guard wait > 0 else { countDown(); return }
        phase = .resting(FilmPrefs.rest)
        clock = Task {
            for i in 1...wait {
                try? await Task.sleep(nanoseconds: FilmTake.second)
                if Task.isCancelled { return }
                if i < wait { phase = .resting(FilmPrefs.rest - i) }
            }
            countDown()
        }
    }

    private func begin() {
        phase = .starting
        owed = false
        filmedAt = Date()
        if pretend { began(); return }
        #if os(iOS)
        eye.film(seconds: Double(way == .press ? FilmTake.longest : FilmPrefs.seconds))
        watch(5, "The camera did not begin to film.")
        #endif
    }

    private func began() {
        guard phase == .starting, !gone else { return }
        guardian?.cancel()
        sounds.play(.start)
        filmedAt = Date()
        if stopSoon { finish(); return }
        let whole = way == .press ? FilmTake.longest : FilmPrefs.seconds, down = way != .press
        phase = .filming(down ? whole : 0)
        clock = Task {
            for i in 1...whole {
                try? await Task.sleep(nanoseconds: FilmTake.second)
                if Task.isCancelled { return }
                if i < whole { phase = .filming(down ? whole - i : i) }
            }
            // The camera stops by itself at the set length; this is what the screen says meanwhile.
            finish()
        }
    }

    /// Stop: in the countdown back to the start, while filming the take ends here and is kept. A row ends with it.
    func stop() {
        switch phase {
        case .counting, .resting: clock?.cancel(); phase = afterRow
        case .starting: stopSoon = true; lastOfRow = true
        case .filming: lastOfRow = true; finish()
        case .finishing, .saving: lastOfRow = true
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
            phase = afterRow
            letSleep()
            trouble = words + " Try once more."
            #if os(iOS)
            camera = .starting
            eye.stop()
            eye.open(front: front, rate: FilmPrefs.fps, listening: listening)
            #endif
        }
    }

    #if os(iOS)
    private func heard(_ e: FilmCamera.Event) {
        switch e {
        case .ready(let r): rate = r; camera = .ready
        case .paused:
            camera = .paused
            if waits { clock?.cancel(); phase = afterRow }
        case .turned(let upright): tall = upright
        case .problem(let words):
            camera = .problem(words)
            guardian?.cancel(); clock?.cancel()
            if busy, phase != .saving { phase = afterRow; letSleep() }
        case .began: began()
        case .ended(let url, let error, let hit):
            guardian?.cancel(); clock?.cancel()
            let wanted = owed
            owed = false
            if gone { eye.tell = nil }
            // Closed in the middle: not a take to keep.
            let expected: Bool = switch phase { case .starting, .filming, .finishing: true; default: false }
            guard wanted || (!gone && expected) else { FilmTakes.remove(url); letSleep(); return }
            if let error {
                FilmTakes.remove(url)
                if expected { phase = afterRow; trouble = error }
                letSleep()
                return
            }
            let new = FilmTakes.Slip(personID: personID, movementID: movementID, filmedAt: filmedAt, hit: hit)
            cutAtHit = listening ? hit != nil : nil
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
                    var clip = Clip(personID: of.personID, movementID: of.movementID, cloudID: s.cloudID, takenAt: of.filmedAt, seconds: s.seconds, fps: s.fps)
                    if let hit = of.hit { cutAtHit = Swing.cut(&clip, at: hit) }
                    entry = clip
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
        // In a row the next one follows by itself, as long as he has not stopped it and the page is open.
        guard way == .row, !leftOne else { phase = .saved(clip.id); return }
        row += 1
        if cutAtHit == true { cuts += 1 } else if cutAtHit == false { wholes += 1 }
        if gone || lastOfRow || row >= FilmTake.rowLength || !(camera == .ready || pretend) { phase = .rowDone(row) } else { rest() }
    }
    private func savePretend() {
        phase = .saving
        let sport = store?.all.movement(movementID)?.knownSport ?? .other
        entry = Clip(personID: personID, movementID: movementID, sample: FilmTake.sample(for: sport), takenAt: filmedAt, seconds: SampleVideo.length, fps: Double(SampleVideo.rate))
        if sport == .golf, FilmPrefs.cutsAtHit { entry?.moment = 1.8; cutAtHit = true }
        keepEntry()
    }
    private func dropFile() {
        if let file { FilmTakes.remove(file) }
        file = nil; slip = nil
    }
    func another() {
        entry = nil; trouble = nil; row = 0; leftOne = false; phase = .idle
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
        file = first.url; slip = s; leftOne = true; cutAtHit = nil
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
