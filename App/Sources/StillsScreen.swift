import SwiftUI
import AVFoundation
import FormCheckCore

/// The pictures of one clip at the four moments of a swing.
@MainActor
final class SwingStills: ObservableObject {
    /// start, top, impact, finish in seconds.
    @Published private(set) var times: [Double] = []
    @Published private(set) var pictures: [CGImage?] = [nil, nil, nil, nil]
    @Published private(set) var looking = false
    @Published private(set) var problem: String?
    private var maker: AVAssetImageGenerator?
    private var clipID: String?
    private var frame = 1.0 / 60
    private var hands: [Swing.Hands] = []
    /// What was found for a clip and its cut since the app started: opening the page again is quick.
    private static var found: [String: [Swing.Hands]] = [:]

    private func key(_ c: Clip) -> String { "\(c.id) \(c.trimStart) \(c.trimEnd) \(c.moment ?? -1)" }

    func open(_ clip: Clip?) async {
        guard let clip else { clipID = nil; times = []; pictures = [nil, nil, nil, nil]; return }
        if clipID == clip.id, maker != nil { return }
        clipID = clip.id; maker = nil; problem = nil; hands = []; pictures = [nil, nil, nil, nil]
        times = Swing.stills(of: clip)
        looking = true
        defer { if clipID == clip.id { looking = false } }
        switch await Library.shared.video(for: clip) {
        case .missing: say("This video is not on this device yet.", clip)
        case .noAccess: say(Library.accessWords(Library.shared.access), clip)
        case .failed(let why): say(why, clip)
        case .asset(let asset):
            guard clipID == clip.id, !Task.isCancelled else { if clipID == clip.id { clipID = nil }; return }
            let m = AVAssetImageGenerator(asset: asset)
            m.appliesPreferredTrackTransform = true
            m.requestedTimeToleranceBefore = .zero; m.requestedTimeToleranceAfter = .zero
            m.maximumSize = CGSize(width: 1200, height: 1200)
            maker = m
            frame = clip.fps > 0 ? 1 / clip.fps : 1.0 / 60
            // The usual places first, so there is something to see; then where the hands say.
            await draw(clip.id)
            if clip.stills.isEmpty {
                await look(asset, clip)
                guard clipID == clip.id, !Task.isCancelled else { if clipID == clip.id { clipID = nil }; return }
                place(clip)
                await draw(clip.id)
            }
            if clipID == clip.id, Task.isCancelled { clipID = nil }
        }
    }
    private func say(_ words: String, _ clip: Clip) { if clipID == clip.id { problem = words } }

    /// The clip was changed (a still or the impact was moved): only what moved is drawn again.
    func place(_ clip: Clip) {
        guard clipID == clip.id else { return }
        let new = Swing.stills(of: clip, hands: hands)
        if new != times { times = new }
    }
    /// One picture earlier or later, before it is kept.
    func shift(_ i: Int, by n: Int, within length: Double) {
        guard times.indices.contains(i) else { return }
        times[i] = min(max(times[i] + Double(n) * frame, 0), max(length - frame, 0))
    }
    func draw(_ id: String) async {
        for i in 0..<4 { await draw(i, id) }
    }
    private var drawnAt: [Double] = [-1, -1, -1, -1]
    func draw(_ i: Int, _ id: String) async {
        guard let maker, times.indices.contains(i) else { return }
        let t = times[i]
        if pictures[i] != nil, drawnAt[i] == t { return }
        let image = try? await maker.image(at: CMTime(seconds: t + frame * 0.25, preferredTimescale: 240_000)).image
        // Moved on meanwhile: the newer wish draws itself.
        guard clipID == id, times.indices.contains(i), times[i] == t, let image else { return }
        pictures[i] = image; drawnAt[i] = t
    }

    /// Where the hands are, about thirteen times a second around the impact.
    private func look(_ asset: AVAsset, _ clip: Clip) async {
        if let known = Self.found[key(clip)] { hands = known; return }
        let r = Trim.range(of: clip), impact = Beside.moment(of: clip)
        let times = Array(stride(from: max(r.start, impact - 2.2), through: min(r.end, impact + 1.7), by: 0.075))
        var out: [Swing.Hands] = []
        func add(_ pose: Pose?, _ t: Double, _ shape: Double) {
            guard let j = pose?.joints else { return }
            let wrists = [j["leftWrist"], j["rightWrist"]].compactMap { $0 }
            guard !wrists.isEmpty else { return }
            out.append(Swing.Hands(time: t, x: wrists.map(\.x).reduce(0, +) / Double(wrists.count) * shape, y: wrists.map(\.y).reduce(0, +) / Double(wrists.count)))
        }
        if clip.sample.isEmpty {
            let small = AVAssetImageGenerator(asset: asset)
            small.appliesPreferredTrackTransform = true
            small.maximumSize = CGSize(width: 640, height: 640)
            // A picture near by is as good and much quicker to get; its own time is used.
            small.requestedTimeToleranceBefore = CMTime(value: 2, timescale: 100); small.requestedTimeToleranceAfter = CMTime(value: 2, timescale: 100)
            for await shot in small.images(for: times.map { CMTime(seconds: $0, preferredTimescale: 600) }) {
                if Task.isCancelled || clipID != clip.id { return }
                guard case .success(_, let image, let at) = shot else { continue }
                add(await PoseFinder.find(in: image), at.seconds, Double(image.width) / Double(max(image.height, 1)))
            }
        } else {
            for t in times { add(SampleVideo.pose(clip.sample, at: t), t, 0.75) }
        }
        guard clipID == clip.id, !Task.isCancelled else { return }
        hands = out
        Self.found[key(clip)] = out
    }
}

/// Four still pictures of a golf swing (start, top, impact, finish), each beside the same moment of last time.
struct StillsScreen: View {
    var id: String
    @EnvironmentObject private var store: Store
    @EnvironmentObject private var nav: Nav
    @Environment(\.colorScheme) private var scheme
    @Environment(\.scenePhase) private var phase
    @StateObject private var mine = SwingStills()
    @StateObject private var theirs = SwingStills()
    private struct Spot: Equatable { var first: Bool; var still: Swing.Still }
    @State private var spot = Spot(first: true, still: .top)
    /// Moved but not in the store yet: which clip, and which of its four.
    @State private var moved: Spot?
    @State private var saving: Task<Void, Never>?

    private var clip: Clip? { store.all.clip(id) }

    var body: some View {
        Group {
            if let clip { page(clip, ClipRules.partner(for: clip, in: store.all)) } else {
                Page { Card { Text("This clip is no longer on the list.").foregroundStyle(.secondary) } }
            }
        }
        .navigationTitle("Four stills")
        .screenID("stills-screen")
    }

    private func page(_ clip: Clip, _ other: Clip?) -> some View {
        let main = Theme.sport(.golf)
        return GeometryReader { geo in
            let wide = geo.size.width > 700
            VStack(spacing: 0) {
                ScrollView {
                    VStack(alignment: .leading, spacing: Theme.gap) {
                        if clip.moment == nil || other.map({ $0.moment == nil }) == true {
                            Text("No impact is set in \(clip.moment == nil ? "this clip" : "the other clip"), so the pictures are a guess. Set it on the clip's page.")
                                .font(.subheadline).fixedSize(horizontal: false, vertical: true).accessibilityIdentifier("stills-guess")
                        }
                        if let why = mine.problem ?? theirs.problem { NoticeCard(text: why, alarm: true, id: "stills-problem") }
                        if wide {
                            HStack(alignment: .top, spacing: Theme.gap) {
                                ForEach(Swing.Still.allCases) { s in
                                    VStack(spacing: Theme.gap) { heading(s, main); picture(clip, mine, true, s, main); if let other { picture(other, theirs, false, s, main) } }
                                }
                            }
                        } else {
                            ForEach(Swing.Still.allCases) { s in
                                heading(s, main)
                                HStack(alignment: .top, spacing: Theme.gap) { picture(clip, mine, true, s, main); if let other { picture(other, theirs, false, s, main) } }
                            }
                        }
                        if other == nil {
                            Text("There is no other clip of this movement yet to put beside it.").font(.subheadline).foregroundStyle(.secondary)
                        }
                    }
                    .padding(Theme.edge)
                }
                mover(clip, other, main)
            }
        }
        .background(Theme.page)
        .task(id: clip.id) { await mine.open(clip) }
        .task(id: other?.id) { await theirs.open(other) }
        .onDisappear { save() }
        .onChange(of: phase) { _, new in if new == .background { save() } }
        .onChange(of: clip) { _, new in if moved?.first != true { mine.place(new); Task { await mine.draw(new.id) } } }
        .onChange(of: other) { _, new in if let new, moved?.first != false { theirs.place(new); Task { await theirs.draw(new.id) } } }
    }

    private func heading(_ s: Swing.Still, _ main: Color) -> some View {
        Text(s.title).font(.headline).foregroundStyle(.white).frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 10).padding(.vertical, 4)
            .background(main, in: RoundedRectangle(cornerRadius: 9, style: .continuous)).accessibilityAddTraits(.isHeader)
    }

    private func picture(_ clip: Clip, _ stills: SwingStills, _ first: Bool, _ s: Swing.Still, _ main: Color) -> some View {
        let chosen = spot == Spot(first: first, still: s)
        let image = stills.pictures[s.rawValue]
        return Button { save(); spot = Spot(first: first, still: s) } label: {
            VStack(spacing: 2) {
                ZStack {
                    Color(hex: "101114")
                    if let image { Image(decorative: image, scale: 1).resizable().scaledToFit() }
                    else if stills.looking { ProgressView().tint(.white) }
                }
                .aspectRatio(image.map { CGFloat($0.width) / CGFloat($0.height) } ?? 0.75, contentMode: .fit)
                .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                .overlay { if chosen { RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(Theme.people, lineWidth: 4) } }
                Text(who(clip)).font(.footnote.weight(.semibold)).foregroundStyle(chosen ? Theme.ink(Theme.people, scheme) : .secondary).lineLimit(1).minimumScaleFactor(0.9)
            }
            .frame(maxWidth: .infinity).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(s.title), \(who(clip))").accessibilityAddTraits(chosen ? .isSelected : [])
        .accessibilityIdentifier("still-\(first ? "a" : "b")-\(s.title.lowercased())")
    }
    private func who(_ c: Clip) -> String { Words.day(c.takenAt) + (c.isModel ? " · Model" : c.isGuest ? " · Shared" : "") }

    /// The picture with the frame is moved here, one picture of the video at a time.
    private func mover(_ clip: Clip, _ other: Clip?, _ main: Color) -> some View {
        let on = spot.first ? clip : other
        return HStack(spacing: Theme.gap) {
            Group {
                if mine.looking || theirs.looking { Label("Looking for the four moments …", systemImage: "hourglass") }
                else if on?.isGuest == true { Text("Shared clips stay as they are.") }
                else { Text("Move \(spot.still.title), \(on.map(who) ?? "")") }
            }
            .font(.subheadline.weight(.semibold)).fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading).accessibilityIdentifier("stills-line")
            if let on, !on.isGuest {
                PlayerTile(title: "Earlier", symbol: "chevron.left", colour: Theme.people, id: "stills-earlier") { move(-1, on) }
                    .buttonRepeatBehavior(.enabled).frame(width: 74)
                PlayerTile(title: "Later", symbol: "chevron.right", colour: Theme.people, id: "stills-later") { move(1, on) }
                    .buttonRepeatBehavior(.enabled).frame(width: 74)
            }
        }
        .padding(Theme.edge).frame(minHeight: 60).background(Theme.cardBack)
    }

    private func move(_ n: Int, _ clip: Clip) {
        let stills = spot.first ? mine : theirs
        guard !stills.looking, stills.times.count == 4 else { return }
        stills.shift(spot.still.rawValue, by: n, within: clip.seconds)
        moved = spot
        Task { await stills.draw(spot.still.rawValue, clip.id) }
        saving?.cancel()
        saving = Task {
            try? await Task.sleep(for: .milliseconds(500))
            if !Task.isCancelled { save() }
        }
    }
    private func save() {
        saving?.cancel()
        guard let m = moved else { return }
        let t = (m.first ? mine : theirs).times
        let target = m.first ? clip : clip.flatMap { ClipRules.partner(for: $0, in: store.all) }
        guard t.count == 4, let target else { moved = nil; return }
        // Moving the impact moves the clip's own flag, which also lines two clips up.
        if store.updateClip(target.id, { if m.still == .impact { $0.moment = t[2] }; $0.stills = [t[0], t[1], t[3]] }) { moved = nil }
    }
}
