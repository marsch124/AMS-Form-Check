import SwiftUI
import FormCheckCore

/// Two clips of one movement together: side by side or one on top of the other, on one shared clock.
struct BesideScreen: View {
    var id: String
    /// The clip beside it; nil = `ClipRules.partner`.
    var partner: String?
    @EnvironmentObject private var store: Store
    @EnvironmentObject private var nav: Nav
    @Environment(\.scenePhase) private var phase
    @Environment(\.colorScheme) private var scheme
    @StateObject private var pair = PlayerPair()

    @State private var over: Bool
    /// How see-through the second clip is, 0.2 … 0.8.
    @State private var through = 0.5
    @State private var figure = false
    @State private var picked: String?
    @State private var momentSave: Task<Void, Never>?
    @State private var onTop = false
    @State private var attempt = 0

    init(id: String, partner: String?) {
        self.id = id
        self.partner = partner
        _picked = State(initialValue: partner)
        _over = State(initialValue: LaunchArg.value("-open") == "ontop")
    }

    private var clip: Clip? { store.all.clip(id) }
    private func other(of clip: Clip) -> Clip? {
        let data = store.all
        if let picked, picked != clip.id, let c = data.clip(picked) { return c }
        return ClipRules.partner(for: clip, in: data)
    }

    var body: some View {
        Group {
            if let clip { page(clip, other(of: clip)) } else {
                VStack(spacing: 10) {
                    Text("This clip is no longer on the list.").font(.body)
                    Button { nav.back() } label: { Label("Back", systemImage: "chevron.left") }
                        .buttonStyle(MainButtonStyle(colour: Theme.people)).frame(maxWidth: 220).accessibilityIdentifier("beside-gone-back")
                }
                .padding().frame(maxWidth: .infinity, maxHeight: .infinity).background(Theme.page)
            }
        }
        .screenID("beside-screen")
    }

    private struct Both: Equatable { var a: Clip?; var b: Clip?; var ready: [Bool] }

    private func page(_ clip: Clip, _ other: Clip?) -> some View {
        let movement = store.all.movement(clip.movementID)
        let sport = movement?.knownSport ?? .other
        let main = Theme.sport(sport)
        return PlayerPage {
            videos(clip, other, main)
        } controls: {
            controls(clip, other, sport, main)
        }
        .navigationTitle("\(movement?.title ?? "Clip") · Beside")
        .task(id: "\(clip.id) \(attempt)") { await pair.a.open(clip) }
        .task(id: "\(other?.id ?? "") \(attempt)") { if let other { await pair.b.open(other) } }
        .onChange(of: Both(a: clip, b: other, ready: [pair.a.isReady, pair.b.isReady]), initial: true) { old, new in
            // Another clip beside it: a running pair stops, so the new one starts from the same picture.
            if old.b?.id != new.b?.id { pair.pause() }
            pair.update(a: new.a, b: new.b)
        }
        .onAppear { onTop = true }
        .onDisappear { onTop = false; pair.pause(); saveMoment() }
        .onChange(of: phase) { _, new in if new == .background { pair.pause(); saveMoment() } }
    }

    // MARK: The videos

    private func videos(_ clip: Clip, _ other: Clip?, _ main: Color) -> some View {
        GeometryReader { geo in
            if let other {
                let sameDay = Words.day(clip.takenAt) == Words.day(other.takenAt)
                if over {
                    VStack(spacing: 2) {
                        ZStack {
                            picture(clip, pair.a, main)
                            picture(other, pair.b, main).opacity(pair.b.isReady && pair.a.isReady ? 1 - through : 1)
                        }
                        HStack(spacing: 8) {
                            caption(clip, sameDay, "Below")
                            caption(other, sameDay, "On top")
                        }
                    }
                } else {
                    // Two wide videos on a tall page are larger one above the other.
                    let wide = pair.a.size.width > pair.a.size.height && pair.b.size.width > pair.b.size.height && geo.size.height > geo.size.width * 0.9
                    let layout = wide ? AnyLayout(VStackLayout(spacing: 2)) : AnyLayout(HStackLayout(spacing: 2))
                    layout {
                        VStack(spacing: 2) { picture(clip, pair.a, main); caption(clip, sameDay, nil) }
                        VStack(spacing: 2) { picture(other, pair.b, main); caption(other, sameDay, nil) }
                    }
                }
            } else {
                VStack(spacing: 2) {
                    picture(clip, pair.a, main)
                    caption(clip, false, nil)
                }
            }
        }
        .padding(.bottom, 4)
    }

    private func picture(_ clip: Clip, _ player: ClipPlayer, _ main: Color) -> some View {
        GeometryReader { geo in
            let s = PlayerFit.size(player.size, in: geo.size)
            Group {
                if player.isReady {
                    ZStack {
                        PlayerSurface(player: player.player).allowsHitTesting(false)
                        if figure { PlayerFigure(clip: clip, player: player) }
                        if !clip.marksHidden {
                            MarksLayer(marks: .constant(clip.marks), tool: nil, selected: .constant(nil)).id(clip.id).allowsHitTesting(false)
                        }
                    }
                    .frame(width: s.width, height: s.height)
                } else {
                    PlayerStateView(state: player.state, colour: main) { attempt += 1 } remove: {
                        let first = clip.id == id
                        if store.removeClips([clip.id]) { if first { nav.back() } else { picked = nil } }
                    }
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
    }

    /// The day under a video; with the time when both are from one day.
    private func caption(_ clip: Clip, _ time: Bool, _ place: String?) -> some View {
        var words = Words.day(clip.takenAt)
        if time { words += ", " + clip.takenAt.formatted(date: .omitted, time: .shortened) }
        if clip.isModel { words += " · Model" }
        if let place { words = place + ": " + words }
        return Text(words).font(.footnote.weight(.semibold)).foregroundStyle(.white).lineLimit(1).minimumScaleFactor(0.9)
            .frame(maxWidth: .infinity).padding(.horizontal, 4)
            .accessibilityIdentifier(clip.id == id ? "beside-day-first" : "beside-day-second")
    }

    // MARK: The controls

    @ViewBuilder private func controls(_ clip: Clip, _ other: Clip?, _ sport: Sport, _ main: Color) -> some View {
        if let other {
            let span = pair.span
            PlayerBar(clock: pair.clock, from: span.from, to: span.to, moment: 0, cut: nil, colour: main, id: "beside-scrub",
                      words: { Words.around($0) }) { pair.seek(to: $0) }
            PlayerTransport(playing: pair.playing, colour: main, name: "beside", keys: onTop && nav.sheet == nil,
                            step: { pair.step($0) }, toggle: { pair.toggle() })
            PlayerSpeeds(rate: $pair.rate, colour: main, name: "beside")
            HStack(spacing: Theme.gap) {
                ChoiceButton(title: "Side by side", symbol: nil, chosen: !over, colour: main, id: "beside-side") { over = false }
                ChoiceButton(title: "On top", symbol: "square.stack", chosen: over, colour: main, id: "beside-ontop") { over = true }
                ChoiceButton(title: "Figure", symbol: "figure.stand", chosen: figure, colour: Theme.figure, id: "beside-figure") { figure.toggle() }
            }
            if over {
                HStack(spacing: 8) {
                    Text("See-through").font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink(main, scheme)).fixedSize()
                    Slider(value: $through, in: 0.2...0.8).tint(main).accessibilityLabel("See-through").accessibilityIdentifier("beside-through")
                    Text("\(Int((through * 100).rounded())) %").font(.subheadline.monospacedDigit()).frame(minWidth: 40, alignment: .trailing)
                }
            }
            lineUp(clip, other, sport, main)
        } else if !ClipRules.clips(in: store.all, person: clip.personID, movement: clip.movementID).contains(where: { $0.id != clip.id && !$0.isModel }) {
            Text("There is no other clip of this movement yet. \(Device.films ? "Film" : "Bring in") one more, or mark a clip as a model clip in its Details.")
                .font(.subheadline).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityIdentifier("beside-none")
        }
        picker(clip, other, main)
    }

    private func lineUp(_ clip: Clip, _ other: Clip, _ sport: Sport, _ main: Color) -> some View {
        let word = sport.momentWord.lowercased()
        let secondSet = other.moment != nil || pair.unsavedMoment?.id == other.id
        let which = over ? "top" : "second"
        let words = clip.moment != nil && secondSet
            ? "Lined up at \(word). Move the \(which) clip:"
            : "No \(word) set in \(clip.moment != nil ? "the \(which) clip" : secondSet ? "the first clip" : "either clip"). Move the \(which) clip:"
        return HStack(spacing: Theme.gap) {
            Label { Text(words).font(.footnote).fixedSize(horizontal: false, vertical: true) } icon: {
                Image(systemName: "flag.fill").font(.system(size: 15, weight: .bold)).foregroundStyle(Theme.ink(main, scheme))
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityIdentifier("beside-lineup-words")
            PlayerTile(title: "Earlier", symbol: "chevron.left", colour: main, id: "beside-earlier") { move(-1) }
                .buttonRepeatBehavior(.enabled).frame(width: 74)
            PlayerTile(title: "Later", symbol: "chevron.right", colour: main, id: "beside-later") { move(1) }
                .buttonRepeatBehavior(.enabled).frame(width: 74)
        }
    }

    private func move(_ n: Int) {
        pair.lineUp(n)
        momentSave?.cancel()
        momentSave = Task {
            try? await Task.sleep(for: .milliseconds(400))
            if !Task.isCancelled { saveMoment() }
        }
    }
    private func saveMoment() {
        momentSave?.cancel()
        // The other person's clip is only shifted here on this page, never changed.
        guard let new = pair.unsavedMoment, store.all.clip(new.id)?.isGuest != true else { return }
        if store.updateClip(new.id, { Swing.setMoment(&$0, to: new.moment) }) { pair.momentSaved() }
    }

    // MARK: Which clip beside it

    private func picker(_ clip: Clip, _ other: Clip?, _ main: Color) -> some View {
        let data = store.all
        let last = ClipRules.lastTime(before: clip, in: data)
        let own = ClipRules.clips(in: data, person: clip.personID, movement: clip.movementID).filter { $0.id != clip.id && !$0.isModel }
        let models = ClipRules.models(in: data, movement: clip.movementID).filter { $0.id != clip.id }
        let model = models.first
        // The same movement by the other people on the list.
        let others = data.liveClips.filter { $0.movementID == clip.movementID && $0.personID != clip.personID && !$0.isModel }.sorted { $0.takenAt > $1.takenAt }
        let isLast = other != nil && other?.id == last?.id
        let isModel = other != nil && !isLast && other?.id == model?.id
        return HStack(spacing: Theme.gap) {
            if !own.isEmpty || !models.isEmpty || !others.isEmpty {
                Text("Beside:").font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink(main, scheme)).fixedSize()
                if let last {
                    PlayerTile(title: "Last time", symbol: "clock.arrow.circlepath", colour: main, on: isLast, id: "beside-last") { pick(last.id) }
                }
                if let model {
                    PlayerTile(title: "Model clip", symbol: "person.fill.checkmark", colour: main, on: isModel, id: "beside-model") { pick(model.id) }
                }
                Menu {
                    if !own.isEmpty { Section("Clips") { ForEach(own) { row($0, other) } } }
                    ForEach(data.livePersons.filter { p in others.contains { $0.personID == p.id } }) { p in
                        Section(p.name) { ForEach(others.filter { $0.personID == p.id }) { row($0, other) } }
                    }
                    if !models.isEmpty { Section("Model clips") { ForEach(models) { row($0, other) } } }
                } label: {
                    PlayerTileFace(title: "Pick", symbol: "list.bullet", colour: main, on: other != nil && !isLast && !isModel)
                }
                .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden)
                .accessibilityLabel("Pick another clip").accessibilityIdentifier("beside-pick")
            }
        }
    }

    private func row(_ c: Clip, _ other: Clip?) -> some View {
        var words = Words.day(c.takenAt) + ", " + c.takenAt.formatted(date: .omitted, time: .shortened)
        if !c.detail.isEmpty { words += " · " + c.detail }
        return Button { pick(c.id) } label: {
            if c.id == other?.id { Label(words, systemImage: "checkmark") } else if c.star { Label(words, systemImage: "star.fill") } else { Text(words) }
        }
    }

    private func pick(_ new: String) {
        saveMoment()
        picked = new
    }
}
