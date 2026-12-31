import SwiftUI
import AVFoundation
import Combine
import FormCheckCore

/// Two clips on one shared clock (Core `Beside`): 0 = the moment both are lined up at.
@MainActor
final class PlayerPair: ObservableObject {
    let a = ClipPlayer(driven: true)
    let b = ClipPlayer(driven: true)
    let clock = PlayerClock()
    @Published private(set) var playing = false
    @Published var rate: Double = 0.25 { didSet { if playing { start(at: clock.time) } } }
    @Published private(set) var clipA: Clip?
    @Published private(set) var clipB: Clip?
    /// The second clip's moment was moved and is not in the store yet.
    private(set) var unsavedMoment: (id: String, moment: Double)?

    private var turn = 0
    private var runner: Task<Void, Never>?
    private var alignedAt: [ObjectIdentifier: Double] = [:]
    private var bag: Set<AnyCancellable> = []

    init() {
        a.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() }.store(in: &bag)
        b.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() }.store(in: &bag)
    }

    var isReady: Bool { a.isReady || b.isReady }
    private func long(_ p: ClipPlayer) -> Double? { p.isReady ? p.length : nil }

    var span: (from: Double, to: Double) {
        guard let clipA else { return (0, 0) }
        return Beside.span(clipA, clipB ?? clipA, lengthA: long(a), lengthB: clipB == nil ? long(a) : long(b))
    }

    /// The clips as the store has them now; the videos follow when nothing is playing.
    func update(a newA: Clip?, b newB: Clip?) {
        var newB = newB
        if let u = unsavedMoment, u.id == newB?.id { newB?.moment = u.moment }
        clipA = newA; clipB = newB
        if !playing { show(clock.time) }
    }

    private func place(_ clip: Clip, _ p: ClipPlayer, _ t: Double) -> Double { Beside.time(in: clip, at: t, length: long(p)) }

    /// Both videos stand at a time of the shared clock.
    private func show(_ t: Double) {
        let s = span
        let t = min(max(t, s.from), s.to)
        clock.time = t
        if let clipA, a.isReady { a.hold(place(clipA, a, t)) }
        if let clipB, b.isReady { b.hold(place(clipB, b, t)) }
    }

    func seek(to t: Double) { stop(); show(t) }
    func toggle() { if playing { pause() } else { play() } }
    func pause() { guard playing else { return }; stop(); show(clock.time) }
    private func stop() { turn += 1; runner?.cancel(); runner = nil; if playing { playing = false } }

    func play() {
        guard isReady, !playing else { return }
        start(at: clock.time >= span.to - 0.01 ? span.from : clock.time)
    }

    /// One picture on or back: of the clip with more pictures a second, so that none is skipped.
    func step(_ n: Int) {
        guard isReady else { return }
        stop()
        let first = !b.isReady || (a.isReady && a.frame <= b.frame)
        let p = first ? a : b
        guard let clip = first ? clipA : clipB else { return }
        let r = Trim.range(of: clip, length: p.length)
        let moment = Beside.moment(of: clip, length: p.length)
        let at = moment + clock.time
        var next = clock.time + Double(n) * p.frame
        if at >= r.start, at <= r.end {
            let to = p.time(of: p.picture(at: at) + n) - moment
            // At the clip's own end the other one may still go on.
            if (to - clock.time) * Double(n) > 0.0001 { next = to }
        }
        show(next)
    }

    /// Moves the second clip's moment by one picture against the first clip.
    func lineUp(_ n: Int) {
        guard b.isReady, var clip = clipB else { return }
        stop()
        let r = Trim.range(of: clip, length: b.length)
        let i = b.picture(at: Beside.moment(of: clip, length: b.length)) + n
        clip.moment = min(max(b.time(of: i), r.start), r.end)
        unsavedMoment = (clip.id, clip.moment ?? 0)
        clipB = clip
        show(clock.time)
    }
    func momentSaved() { unsavedMoment = nil }

    // MARK: Running together

    private static var now: CMTime { CMClockGetTime(CMClockGetHostTimeClock()) }
    private static func host(_ s: Double) -> CMTime { CMTime(seconds: s, preferredTimescale: 1_000_000_000) }

    private func start(at from: Double) {
        turn += 1
        let mine = turn
        runner?.cancel()
        playing = true
        let s = span
        let from = min(max(from, s.from), s.to)
        show(from)
        runner = Task { [weak self] in
            guard let self else { return }
            if let c = self.clipA, self.a.isReady { await self.a.place(self.place(c, self.a, from)) }
            if let c = self.clipB, self.b.isReady { await self.b.place(self.place(c, self.b, from)) }
            guard self.turn == mine, !Task.isCancelled else { return }
            // Both get the same start on the device's own clock, a tenth of a second from now.
            let zero = PlayerPair.now.seconds + 0.1
            self.lead(self.a, self.clipA, shared: from, zero: zero, from: from)
            self.lead(self.b, self.clipB, shared: from, zero: zero, from: from)
            while self.turn == mine, !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(16))
                guard self.turn == mine, !Task.isCancelled else { return }
                let t = from + max(0, PlayerPair.now.seconds - zero) * self.rate
                let end = self.span
                if t >= end.to { self.start(at: end.from); return }
                self.clock.time = t
                self.lead(self.a, self.clipA, shared: t, zero: zero, from: from)
                self.lead(self.b, self.clipB, shared: t, zero: zero, from: from)
            }
        }
    }

    /// Starts one video when its part begins, stands it still when its part is over, and puts it right when it
    /// has drifted by more than a picture.
    private func lead(_ p: ClipPlayer, _ clip: Clip?, shared t: Double, zero: Double, from: Double) {
        guard let clip, p.isReady else { return }
        let r = Trim.range(of: clip, length: p.length)
        let moment = Beside.moment(of: clip, length: p.length)
        let at = moment + t
        if at < r.start - 0.0001 { if p.playing { p.hold(r.start) }; return }
        if at > r.end - p.frame / 2 { if p.playing { p.hold(r.end) }; return }
        let now = PlayerPair.now.seconds
        let key = ObjectIdentifier(p)
        func run() {
            let start = max(zero, now + 0.05)
            p.run(rate: rate, time: moment + from + (start - zero) * rate, host: PlayerPair.host(start))
            alignedAt[key] = start
        }
        if !p.playing { run(); return }
        if now - (alignedAt[key] ?? 0) > 0.5, abs(p.runningTime - at) > max(p.frame, 0.006) { run() }
    }
}
