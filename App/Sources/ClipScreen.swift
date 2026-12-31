import SwiftUI
import FormCheckCore

/// One clip: the video with marks and the stick figure on top, slow and step by step.
struct ClipScreen: View {
    var id: String
    @EnvironmentObject private var store: Store
    @EnvironmentObject private var nav: Nav
    @Environment(\.scenePhase) private var phase
    @StateObject private var player = ClipPlayer()

    @State private var marks: [Mark] = []
    /// The marks on the page are not in the store yet.
    @State private var unsaved = false
    @State private var marksSave: Task<Void, Never>?
    @State private var tool: MarkKind?
    @State private var colour = 0
    @State private var selected: String?
    /// On an iPhone the drawing tools take the place of the other buttons, so the video keeps its size.
    @State private var drawing = Store.isDemo && LaunchArg.value("-show") == "lines"
    @Environment(\.horizontalSizeClass) private var width
    private var narrow: Bool { width == .compact }
    @State private var figure = Store.isDemo && LaunchArg.value("-show") == "figure"
    @State private var cutting = false
    /// The cut as it was when "Cut" was opened: Cancel puts it back.
    @State private var cutBefore: (start: Double, end: Double) = (0, 0)
    @State private var opinion = Store.isDemo && LaunchArg.value("-show") == "opinion"
    @State private var onTop = false
    @State private var attempt = 0

    private var clip: Clip? { store.all.clip(id) }

    var body: some View {
        Group {
            if let clip { page(clip) } else { gone }
        }
        .screenID("clip-screen")
    }

    private var gone: some View {
        VStack(spacing: 10) {
            Text("This clip is no longer on the list.").font(.body)
            Button { nav.back() } label: { Label("Back", systemImage: "chevron.left") }
                .buttonStyle(MainButtonStyle(colour: Theme.people)).frame(maxWidth: 220).accessibilityIdentifier("clip-gone-back")
        }
        .padding().frame(maxWidth: .infinity, maxHeight: .infinity).background(Theme.page)
    }

    private func page(_ clip: Clip) -> some View {
        let movement = store.all.movement(clip.movementID)
        let sport = movement?.knownSport ?? .other
        let main = Theme.sport(sport)
        return PlayerPage {
            video(clip, main)
        } controls: {
            if player.isReady { controls(clip, sport, main) }
        }
        .navigationTitle("\(movement?.title ?? "Clip") · \(Words.day(clip.takenAt))")
        .task(id: "\(id) \(attempt)") { await player.open(clip) }
        .onAppear {
            onTop = true
            if !unsaved { marks = clip.marks }
        }
        .onDisappear { onTop = false; player.pause(); saveMarks() }
        .onChange(of: phase) { _, new in if new == .background { player.pause(); saveMarks() } }
        .onChange(of: marks) { _, new in marksChanged(new) }
        .onChange(of: clip.marks) { _, new in if !unsaved, new != marks { marks = new } }
        .onChange(of: tool) { _, new in
            guard new != nil else { return }
            player.pause()
            if clip.marksHidden { store.updateClip(id) { $0.marksHidden = false } }
        }
        .onChange(of: selected) { _, new in if new != nil, !cutting { drawing = true } }
        .onChange(of: [clip.trimStart, clip.trimEnd, cutting ? 1 : 0]) { setRange(clip) }
        .onChange(of: player.isReady) { _, ready in if ready { setRange(clip) } }
        .sheet(isPresented: $opinion) {
            OpinionSheet(clipID: id, frames: { await player.images(8) })
                .environmentObject(store).environmentObject(nav)
                .modifier(TestLook())
        }
    }

    // MARK: The video

    private func video(_ clip: Clip, _ main: Color) -> some View {
        GeometryReader { geo in
            let s = PlayerFit.size(player.size, in: geo.size)
            Group {
                if player.isReady {
                    ZStack {
                        PlayerSurface(player: player.player).allowsHitTesting(false)
                        if figure { PlayerFigure(clip: clip, player: player) }
                        if !clip.marksHidden {
                            MarksLayer(marks: $marks, tool: cutting ? nil : tool, colour: colour, selected: $selected).id(clip.id)
                                .allowsHitTesting(!cutting && !clip.isGuest)
                        }
                    }
                    .frame(width: s.width, height: s.height)
                } else {
                    PlayerStateView(state: player.state, colour: main) { attempt += 1 } remove: {
                        if store.removeClips([id]) { nav.back() }
                    }
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
        .screenID("clip-video")
    }

    // MARK: The controls

    @ViewBuilder private func controls(_ clip: Clip, _ sport: Sport, _ main: Color) -> some View {
        let part = Trim.range(of: clip, length: player.length)
        PlayerBar(clock: player.clock, from: player.range.start, to: player.range.end, moment: clip.moment, cut: cutting ? part : nil,
                  colour: main, id: "clip-scrub", words: { Words.seconds($0 - (cutting ? 0 : part.start)) }) { t in
            player.pause(); player.seek(to: t)
        }
        PlayerTransport(playing: player.playing, colour: main, name: "clip", keys: onTop && !opinion && nav.sheet == nil,
                        step: { player.step($0) }, toggle: { player.toggle() })
        PlayerSpeeds(rate: $player.rate, colour: main, name: "clip")
        if cutting { cutCard(part, main) } else { if clip.isGuest { guestTools(clip, sport, main) } else { tools(clip, sport, main) } }
    }

    /// The other person's clip: to look at, not to change.
    @ViewBuilder private func guestTools(_ clip: Clip, _ sport: Sport, _ main: Color) -> some View {
        HStack(spacing: Theme.gap) {
            PlayerTile(title: "Figure", symbol: "figure.stand", colour: Theme.figure, on: figure, id: "clip-figure") { figure.toggle() }
            if sport == .golf { stillsTile(main) }
            besideTile(main)
        }
        Label { Text(["Shared with you: look, not change.", clip.cue, clip.note].filter { !$0.isEmpty }.joined(separator: " · ")).font(.footnote).fixedSize(horizontal: false, vertical: true) } icon: {
            Image(systemName: "person.2.fill").font(.system(size: 17, weight: .semibold)).foregroundStyle(Theme.together)
        }
        .frame(maxWidth: .infinity, alignment: .leading).accessibilityIdentifier("clip-guest")
    }
    private func stillsTile(_ main: Color) -> some View {
        PlayerTile(title: "4 stills", symbol: "square.grid.2x2", colour: main, id: "clip-stills") { player.pause(); saveMarks(); nav.open(.stills(id)) }
    }
    private func besideTile(_ main: Color) -> some View {
        PlayerTile(title: "Beside", symbol: "rectangle.split.2x1", colour: main, id: "clip-beside") { player.pause(); saveMarks(); nav.open(.beside(id, nil)) }
    }

    @ViewBuilder private func tools(_ clip: Clip, _ sport: Sport, _ main: Color) -> some View {
        if !narrow || drawing {
            MarkTools(marks: $marks, tool: $tool, colour: $colour, hidden: Binding(get: { clip.marksHidden }, set: { new in
                if new { tool = nil; selected = nil }
                store.updateClip(id) { $0.marksHidden = new }
            }), selected: $selected)
        }
        if narrow && drawing {
            Button { tool = nil; selected = nil; drawing = false; saveMarks() } label: { Label("Done", systemImage: "checkmark") }
                .buttonStyle(MainButtonStyle(colour: Theme.marks)).accessibilityIdentifier("clip-lines-done")
        } else {
            otherTools(clip, sport, main)
        }
    }

    @ViewBuilder private func otherTools(_ clip: Clip, _ sport: Sport, _ main: Color) -> some View {
        HStack(spacing: Theme.gap) {
            if narrow {
                PlayerTile(title: "Lines", symbol: "pencil.tip", colour: Theme.marks, id: "clip-lines") { player.pause(); drawing = true }
            }
            PlayerTile(title: "Figure", symbol: "figure.stand", colour: Theme.figure, on: figure, id: "clip-figure") { figure.toggle() }
            PlayerTile(title: "Star", symbol: clip.star ? "star.fill" : "star", colour: Theme.storage,
                       symbolColour: clip.star ? Color(hex: "F2C230") : nil, id: "clip-star") { store.updateClip(id) { $0.star.toggle() } }
                .accessibilityValue(clip.star ? "On" : "Off")
            PlayerTile(title: "Cut", symbol: "scissors", colour: main, id: "clip-cut") {
                player.pause(); tool = nil; selected = nil
                cutBefore = (clip.trimStart, clip.trimEnd)
                cutting = true
            }
            PlayerTile(title: "Details", symbol: "square.and.pencil", colour: Theme.storage, id: "clip-details") {
                player.pause(); saveMarks(); nav.sheet = .clipInfo(id)
            }
        }
        HStack(spacing: Theme.gap) {
            PlayerTile(title: "Set \(sport.momentWord.lowercased())", symbol: clip.moment == nil ? "flag" : "flag.fill", colour: main, id: "clip-moment") {
                player.pause()
                let t = player.clock.time
                store.updateClip(id) { Swing.setMoment(&$0, to: t) }
            }
            if sport == .golf { stillsTile(main) }
            besideTile(main)
            PlayerTile(title: "Opinion", symbol: "text.bubble", colour: Theme.opinion, id: "clip-opinion") {
                player.pause(); saveMarks(); opinion = true
            }
        }
    }

    /// Which part is played. Every press counts at once; Cancel puts the old cut back.
    private func cutCard(_ part: (start: Double, end: Double), _ main: Color) -> some View {
        Card {
            VStack(alignment: .leading, spacing: Theme.gap) {
                Text("Plays \(Words.seconds(part.start)) to \(Words.seconds(part.end)). The video in Photos stays whole.")
                    .font(.subheadline).fixedSize(horizontal: false, vertical: true).accessibilityIdentifier("clip-cut-words")
                HStack(spacing: Theme.gap) {
                    PlayerTile(title: "Start here", symbol: "arrow.right.to.line", colour: main, id: "clip-cut-start") { startHere(part) }
                    PlayerTile(title: "End here", symbol: "arrow.left.to.line", colour: main, id: "clip-cut-end") { endHere(part) }
                    PlayerTile(title: "Whole clip", symbol: "arrow.left.and.right", colour: main, id: "clip-cut-whole") {
                        player.pause()
                        store.updateClip(id) { $0.trimStart = 0; $0.trimEnd = 0 }
                    }
                }
                HStack(spacing: Theme.gap) {
                    Button {
                        let old = cutBefore
                        if store.updateClip(id, { $0.trimStart = old.start; $0.trimEnd = old.end }) { cutting = false }
                    } label: { Label("Cancel", systemImage: "xmark") }
                        .buttonStyle(TintButtonStyle(colour: main, height: 40)).accessibilityIdentifier("clip-cut-cancel")
                        .keyboardShortcut(onTop ? KeyboardShortcut(.escape, modifiers: []) : nil)
                    Button { player.pause(); cutting = false } label: {
                        Label("Done", systemImage: "checkmark").font(.subheadline.weight(.semibold)).foregroundStyle(.white)
                            .frame(maxWidth: .infinity, minHeight: 40)
                            .background(main, in: RoundedRectangle(cornerRadius: Theme.corner, style: .continuous))
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).accessibilityIdentifier("clip-cut-done")
                }
            }
        }
    }

    private func startHere(_ part: (start: Double, end: Double)) {
        player.pause()
        let t = player.clock.time
        store.updateClip(id) {
            $0.trimStart = t
            // A start behind the old end: the end goes back to the end of the video.
            if t > part.end - 0.2 { $0.trimEnd = 0 }
        }
    }
    private func endHere(_ part: (start: Double, end: Double)) {
        player.pause()
        let t = player.clock.time
        guard t > 0.01 else { return }
        store.updateClip(id) {
            $0.trimEnd = t
            if t < part.start + 0.2 { $0.trimStart = 0 }
        }
    }

    /// While the cut is being set the whole video can be reached; otherwise only the cut part.
    private func setRange(_ clip: Clip) {
        guard player.isReady else { return }
        player.setRange(cutting ? (0, player.length) : Trim.range(of: clip, length: player.length))
    }

    // MARK: Keeping the marks

    private func marksChanged(_ new: [Mark]) {
        guard new != store.all.clip(id)?.marks else { unsaved = false; marksSave?.cancel(); return }
        unsaved = true
        marksSave?.cancel()
        marksSave = Task {
            try? await Task.sleep(for: .milliseconds(400))
            if !Task.isCancelled { saveMarks() }
        }
    }
    private func saveMarks() {
        marksSave?.cancel()
        guard unsaved else { return }
        let new = marks
        if store.updateClip(id, { $0.marks = new }) { unsaved = false }
    }
}
