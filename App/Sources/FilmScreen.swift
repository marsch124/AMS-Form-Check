import SwiftUI
import PhotosUI
import UniformTypeIdentifiers
import FormCheckCore

/// Filming a new clip: the live picture, and under it how it starts. "Countdown" counts down with beeps, films a few
/// seconds and stops by itself; "I press" starts and stops by hand. The take goes to Photos and becomes a clip.
struct FilmScreen: View {
    var movementID: String
    var personID: String
    @EnvironmentObject private var store: Store
    @EnvironmentObject private var nav: Nav
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scene
    @StateObject private var take = FilmTake()
    @StateObject private var last = LastOutline()
    @AppStorage("filmOutline") private var outline = true
    @ObservedObject private var library = Library.shared

    private var movement: Movement? { store.all.movement(movementID) }
    private var sport: Sport { movement?.knownSport ?? .other }
    private var colour: Color { Theme.sport(sport) }

    var body: some View {
        GeometryReader { geo in
            // A phone held sideways is low: the buttons then stand beside the picture, not under it.
            let low = geo.size.width > geo.size.height && geo.size.height < 520
            let layout = low ? AnyLayout(HStackLayout(spacing: 0)) : AnyLayout(VStackLayout(spacing: 0))
            layout {
                stage.frame(maxWidth: .infinity, maxHeight: .infinity)
                panel(low: low)
                    .padding(Theme.edge)
                    .frame(maxWidth: low ? 270 : .infinity, maxHeight: low ? .infinity : nil)
                    .background(Theme.page)
            }
        }
        .background(Theme.page)
        .interactiveDismissDisabled(take.busy || isUnsaved)
        #if os(iOS)
        .presentationSizing(.page)
        #endif
        .macSheet(width: 560, height: 720)
        .notSavedAlert()
        .onAppear { take.open(store: store, movementID: movementID, personID: personID) }
        .onDisappear { take.leave() }
        .task { await last.open(store.all, movement: movementID, person: personID) }
        .onChange(of: scene) { _, new in if new == .background { take.wentAway() } }
        .screenID("film-screen")
    }

    private var isUnsaved: Bool { if case .unsaved = take.phase { true } else { false } }
    /// While a take is on its way into Photos the page stays; the line below says why.
    private var isSaving: Bool { take.phase == .finishing || take.phase == .saving }
    /// Once a take is safe there is nothing left to cancel; one that is not saved is kept, not cancelled.
    private var leaveWord: String {
        switch take.phase { case .saved, .rowDone: "Done"; case .unsaved: "Close"; case .finishing, .saving: take.slow ? "Close" : "Saving …"; default: "Cancel" }
    }
    private var leaveSymbol: String { take.slow ? "xmark" : isSaving ? "hourglass" : leaveWord == "Done" ? "checkmark" : "xmark" }
    @State private var askingLeft = false

    // MARK: The picture

    private var stage: some View {
        ZStack {
            Color.black
            picture
            if outline, let drawn = last.drawn, fits(drawn), showsOutline { OutlineLayer(drawn: drawn, mirrored: take.front && !take.pretend) }
            if let big { BigWords(top: big.top, number: big.number, bottom: big.bottom, colour: Color(hex: sport.hex), held: take.way == .press) }
        }
        .clipped()
        .overlay(alignment: .bottom) { if take.phase == .idle { outlineButton } }
        .overlay(alignment: .top) {
            HStack(spacing: 8) {
                Button { dismiss() } label: { overPicture(leaveWord, leaveSymbol) }
                    .buttonStyle(.plain).disabled(isSaving && !take.slow).keyboardShortcut(.cancelAction).accessibilityIdentifier("film-cancel")
                Spacer(minLength: 0)
                if take.phase == .idle, showsCamera {
                    Button { take.switchCamera() } label: { overPicture(take.front ? "Use back" : "Use front", "arrow.triangle.2.circlepath.camera") }
                        .buttonStyle(.plain).accessibilityLabel(take.front ? "Use the back camera" : "Use the front camera").accessibilityIdentifier("film-camera")
                }
            }
            .padding(Theme.edge)
        }
    }
    private func overPicture(_ word: String, _ symbol: String) -> some View {
        HStack(spacing: 6) { Image(systemName: symbol).font(.system(size: 20, weight: .semibold)); Text(word).font(.headline) }
            .foregroundStyle(.white).padding(.horizontal, 12).frame(minHeight: 44)
            .background(.black.opacity(0.6), in: Capsule()).contentShape(Capsule())
    }
    /// While he gets ready, not while it films.
    private var showsOutline: Bool { switch take.phase { case .idle, .counting, .resting: take.pretend || take.camera == .ready; default: false } }
    private func fits(_ d: LastOutline.Drawn) -> Bool { take.pretend || d.tall == take.tall }
    @ViewBuilder private var outlineButton: some View {
        if let drawn = last.drawn, showsOutline {
            if fits(drawn) {
                Button { outline.toggle() } label: { overPicture(outline ? "Hide outline of \(drawn.day)" : "Outline of \(drawn.day)", "person.and.background.dotted") }
                    .buttonStyle(.plain).accessibilityIdentifier("film-outline").padding(Theme.edge)
            } else if outline {
                Text("Last time the iPhone \(drawn.tall ? "stood upright" : "lay on its side").").font(.subheadline.weight(.semibold)).foregroundStyle(.white)
                    .padding(.horizontal, 12).padding(.vertical, 6).background(.black.opacity(0.6), in: Capsule()).padding(Theme.edge)
            }
        }
    }
    private var showsCamera: Bool { switch take.camera { case .ready, .starting, .problem: true; default: false } }

    @ViewBuilder private var picture: some View {
        if take.pretend {
            DrawnPreview(name: FilmTake.sample(for: sport))
        } else {
            switch take.camera {
            case .none: words("iphone", "Film on the iPhone. The clip shows here through Photos.")
            case .refused:
                words("video.slash.fill", "Form Check may not use the camera. Open Settings, switch Camera on for Form Check, and come back here.", settings: true)
            case .problem(let why): words("video.slash.fill", why)
            default:
                #if os(iOS)
                FilmPreview(camera: take.eye).accessibilityLabel("Live picture")
                #endif
                if take.camera == .starting { words("video.fill", "The camera is starting …") }
                if take.camera == .paused { words("pause.circle.fill", "Something else is using the camera. Form Check goes on when it is free.") }
            }
        }
    }
    private func words(_ symbol: String, _ text: String, settings: Bool = false) -> some View {
        VStack(spacing: 10) {
            Image(systemName: symbol).font(.system(size: 44, weight: .semibold))
            Text(text).font(.headline).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
            if settings { SettingsButton(colour: Color(hex: sport.hex)).frame(maxWidth: 260) }
        }
        .foregroundStyle(.white).padding(24).frame(maxWidth: 420)
    }

    /// What is happening, large enough to read from where he stands.
    private var big: (top: String, number: String?, bottom: String?)? {
        switch take.phase {
        case .counting(let n): (ofTen ?? "Films in", "\(n)", nil)
        case .resting(let n): ("\(take.row) saved", "\(n)", "s to the next")
        case .rowDone(let n): ("\(n) saved", nil, nil)
        case .starting: ("Starting", nil, nil)
        case .filming(let n): take.way == .press ? ("Filming", "\(n)", "s") : ("Filming", "\(n)", "s left")
        case .finishing, .saving: ("Saving", nil, nil)
        default: nil
        }
    }

    /// "3 of 10 in", over the countdown's number.
    private var ofTen: String? { take.way == .row ? "\(take.row + 1) of \(FilmTake.rowLength) in" : nil }

    // MARK: The buttons

    @ViewBuilder private func panel(low: Bool) -> some View {
        VStack(alignment: .leading, spacing: Theme.gap) {
            if low { Spacer(minLength: 0) }
            HStack(spacing: 6) {
                Image(systemName: sport.symbol).font(.system(size: 20, weight: .bold))
                Text("\(movement?.title ?? "Movement") · \(store.all.person(personID)?.name ?? "")").font(.headline).lineLimit(1)
            }
            .foregroundStyle(colour)
            switch take.phase {
            case .idle:
                if !take.left.isEmpty { leftOver }
                idle
            case .counting, .resting, .starting, .filming:
                Button { take.stop() } label: { Label("Stop", systemImage: "stop.fill").imageScale(.large) }
                    .buttonStyle(MainButtonStyle(colour: colour)).accessibilityIdentifier("film-stop")
                line(stopLine)
            case .finishing, .saving:
                HStack(spacing: 8) { ProgressView(); Text(take.slow ? "Photos is slow to answer. You can close this page; saving goes on." : "Saving into Photos … You can leave this page when it is done.").font(.subheadline).fixedSize(horizontal: false, vertical: true) }
                    .frame(minHeight: 50).accessibilityElement(children: .combine).accessibilityIdentifier("film-saving")
            case .rowDone(let n):
                if let t = take.trouble { trouble(t) }
                HStack(spacing: 6) {
                    Image(systemName: "checkmark.circle.fill").font(.system(size: 20, weight: .bold)).foregroundStyle(colour)
                    Text("\(Words.clips(n)) saved").font(.headline)
                }
                .accessibilityElement(children: .combine).accessibilityIdentifier("film-row-done")
                if let rowHits { line(rowHits) }
                HStack(spacing: Theme.gap) {
                    Button { take.another() } label: { Label("Film more", systemImage: "video.fill") }
                        .buttonStyle(MainButtonStyle(colour: colour)).accessibilityIdentifier("film-row-more")
                    Button { dismiss(); DispatchQueue.main.async { nav.show(movement: movementID) } } label: { Label("Look at them", systemImage: "play.fill") }
                        .buttonStyle(MainButtonStyle(colour: colour)).accessibilityIdentifier("film-row-look")
                }
            case .saved(let id):
                HStack(spacing: 6) {
                    Image(systemName: "checkmark.circle.fill").font(.system(size: 20, weight: .bold)).foregroundStyle(colour)
                    Text(savedWords).font(.headline)
                }
                .accessibilityElement(children: .combine).accessibilityIdentifier("film-saved")
                HStack(spacing: Theme.gap) {
                    Button { take.another() } label: { Label("Film another", systemImage: "video.fill") }
                        .buttonStyle(MainButtonStyle(colour: colour)).accessibilityIdentifier("film-another")
                    Button { look(id) } label: { Label("Look at it", systemImage: "play.fill") }
                        .buttonStyle(MainButtonStyle(colour: colour)).accessibilityIdentifier("film-look")
                }
            case .unsaved(let why):
                trouble(why)
                HStack(spacing: Theme.gap) {
                    if library.access == .denied { SettingsButton(colour: colour) }
                    Button { take.save() } label: { Label("Save again", systemImage: "arrow.clockwise") }
                        .buttonStyle(MainButtonStyle(colour: colour)).accessibilityIdentifier("film-save-again")
                }
            }
            if low { Spacer(minLength: 0) }
        }
    }
    /// A take that never reached Photos, from an earlier visit.
    private var leftOver: some View {
        VStack(alignment: .leading, spacing: Theme.gap) {
            Text(take.leftWords).font(.subheadline.weight(.semibold)).fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("film-left")
            HStack(spacing: Theme.gap) {
                Button { take.saveLeft() } label: { Label("Save it", systemImage: "square.and.arrow.down") }
                    .buttonStyle(MainButtonStyle(colour: colour)).accessibilityIdentifier("film-left-save")
                Button { askingLeft = true } label: { Label("Remove it", systemImage: "trash") }
                    .buttonStyle(TintButtonStyle(colour: colour, height: 50)).accessibilityIdentifier("film-left-remove")
                    .confirmationDialog("Remove this take?", isPresented: $askingLeft, titleVisibility: .visible) {
                        Button("Remove it", role: .destructive) { take.removeLeft() }
                        Button("Cancel", role: .cancel) {}
                    } message: {
                        Text(take.left.first?.slip?.inPhotos == nil ? "It is not in Photos, so it cannot be brought back." : "Its video is in Photos and stays there.")
                    }
            }
        }
    }
    @ViewBuilder private var idle: some View {
        if take.camera != .none, take.camera != .refused {
            if let t = take.trouble { trouble(t) }
            if library.access == .denied { trouble("A take could not be saved. " + Library.accessWords(.denied)); SettingsButton(colour: colour) }
            HStack(spacing: Theme.gap) {
                PlayerTile(title: "Countdown", symbol: "timer", colour: colour, on: take.way == .countdown, id: "film-mode-countdown") { take.way = .countdown }
                PlayerTile(title: "\(FilmTake.rowLength) in a row", symbol: "repeat", colour: colour, on: take.way == .row, id: "film-mode-row") { take.way = .row }
                PlayerTile(title: "I press", symbol: "hand.tap.fill", colour: colour, on: take.way == .press, id: "film-mode-press") { take.way = .press }
            }
            Button { take.start() } label: { Label("Start", systemImage: "video.fill").imageScale(.large) }
                .buttonStyle(MainButtonStyle(colour: colour)).accessibilityIdentifier("film-start")
            line(startLine)
        }
    }
    private var startLine: String {
        let how = switch take.way {
        case .countdown: "Counts \(FilmPrefs.countdown) s with beeps, films \(FilmPrefs.seconds) s, stops by itself."
        case .row: "Films \(FilmTake.rowLength) times by itself, \(FilmPrefs.seconds) s each, \(FilmPrefs.rest) s in between."
        case .press: "Films until you press Stop, \(FilmTake.longest) s at most."
        }
        return how + (take.rate > 0 ? " \(take.rate) pictures a second." : "")
    }
    private var stopLine: String {
        if take.way == .row {
            switch take.phase {
            case .counting, .resting: return take.row == 0 ? "Stop goes back to the start." : "Stop ends the row. The \(Words.clips(take.row)) stay saved."
            default: return "Stop ends this film and the row, and keeps it."
            }
        }
        if case .counting = take.phase { return "Stop goes back to the start." }
        return "Stop ends the film here and keeps it."
    }
    private var savedWords: String {
        switch take.cutAtHit { case true?: "Saved, cut around the hit"; case false?: "Saved whole: no hit was heard"; case nil: take.deaf ? "Saved whole: the microphone is off" : "Saved" }
    }
    private var rowHits: String? {
        if take.deaf { return "All whole: Form Check may not use the microphone, so it cannot hear the hit." }
        guard take.cuts + take.wholes > 0 else { return nil }
        return "\(take.cuts) cut around the hit" + (take.wholes > 0 ? ", \(take.wholes) whole because no hit was heard." : ".")
    }
    private func line(_ text: String) -> some View {
        Text(text).font(.footnote).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
    }
    private func trouble(_ text: String) -> some View {
        HStack(alignment: .top, spacing: 6) {
            Image(systemName: "exclamationmark.triangle.fill").font(.system(size: 20, weight: .semibold)).foregroundStyle(Theme.warn)
            Text(text).font(.subheadline).fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine).accessibilityIdentifier("film-trouble")
    }

    private func look(_ id: String) {
        dismiss()
        // The page underneath changes once this one is on its way out.
        DispatchQueue.main.async { nav.open(.clip(id)) }
    }
}

/// "Films in 3", "Filming · 5 s left": as large as the picture allows.
private struct BigWords: View {
    var top: String
    var number: String?
    var bottom: String?
    var colour: Color
    /// Someone holds the phone and must see the picture: the words then stand in one line at its lower edge.
    var held: Bool
    var body: some View {
        Group {
            if held {
                Text([top, number.map { "· " + $0 }, bottom].compactMap { $0 }.joined(separator: " "))
                    .font(.largeTitle.weight(.bold)).monospacedDigit().foregroundStyle(.white)
                    .padding(.horizontal, 16).padding(.vertical, 6)
                    .background(colour.opacity(0.82), in: Capsule())
                    .padding(Theme.edge).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
            } else { large }
        }
        .allowsHitTesting(false)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel([top, number, bottom].compactMap { $0 }.joined(separator: " "))
        .accessibilityIdentifier("film-status")
    }
    private var large: some View {
        GeometryReader { geo in
            let side = min(geo.size.width, geo.size.height)
            VStack(spacing: 0) {
                Text(top).font(.system(size: max(34, side * 0.13), weight: .bold))
                if let number {
                    Text(number).font(.system(size: side * 0.46, weight: .heavy)).monospacedDigit()
                        .frame(height: side * 0.46)
                }
                if let bottom { Text(bottom).font(.system(size: max(30, side * 0.11), weight: .bold)) }
            }
            .lineLimit(1).minimumScaleFactor(0.5)
            .foregroundStyle(.white)
            .padding(.horizontal, 24).padding(.vertical, 12)
            .background(colour.opacity(0.82), in: RoundedRectangle(cornerRadius: 24, style: .continuous))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

/// The drawn picture that stands in for the camera in the demo.
private struct DrawnPreview: View {
    var name: String
    @State private var image: PlatformImage?
    var body: some View {
        ZStack {
            if let image {
                #if canImport(UIKit)
                Image(uiImage: image).resizable().scaledToFit()
                #else
                Image(nsImage: image).resizable().scaledToFit()
                #endif
            }
        }
        .task { image = await SampleVideo.still(name) }
        .accessibilityHidden(true)
    }
}

/// Opens the device's Settings at the place where the camera and Photos are allowed.
private struct SettingsButton: View {
    var colour: Color
    @Environment(\.openURL) private var openURL
    var body: some View {
        Button {
            #if os(iOS)
            if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
            #else
            if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Photos") { openURL(url) }
            #endif
        } label: { Label("Open Settings", systemImage: "gearshape.fill") }
            .buttonStyle(MainButtonStyle(colour: colour)).accessibilityIdentifier("film-open-settings")
    }
}

/// "Bring in": a menu button with "From Photos" and "From a file". Each video that comes in becomes a
/// new Clip of this movement and person; when exactly one came in, it opens.
struct BringInButton: View {
    var movementID: String
    var personID: String
    /// A model clip (a professional or a coach) is brought in the same way but marked `isModel`.
    var asModel = false
    @EnvironmentObject private var store: Store
    @EnvironmentObject private var nav: Nav
    @StateObject private var work = FilmBringIn()
    @State private var picking = false
    @State private var choosing = false
    @State private var picked: [PhotosPickerItem] = []
    @State private var visible = false

    var body: some View {
        let colour = Theme.sport(store.all.movement(movementID)?.knownSport ?? .other)
        VStack(alignment: .leading, spacing: 4) {
            Menu {
                Button { fromPhotos() } label: { Label("From Photos", systemImage: "photo.on.rectangle") }.accessibilityIdentifier("bringin-photos")
                Button { work.note = nil; choosing = true } label: { Label("From a file", systemImage: "folder") }.accessibilityIdentifier("bringin-file")
            } label: {
                Label { Text(asModel ? "Bring in a model clip" : "Bring in") } icon: { Image(systemName: "square.and.arrow.down").font(.system(size: 20, weight: .semibold)) }
                    .frame(maxWidth: .infinity, minHeight: 50)
            }
            .menuStyle(.button).buttonStyle(TintButtonStyle(colour: colour, height: 50)).menuIndicator(.hidden)
            .disabled(work.working)
            .accessibilityIdentifier(asModel ? "bringin-menu-model" : "bringin-menu")
            if let p = work.progress {
                HStack(spacing: 6) { ProgressView().controlSize(.small); Text(p).font(.footnote).monospacedDigit().foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true) }
                    .padding(.leading, 4).accessibilityElement(children: .combine).accessibilityIdentifier("bringin-progress")
            }
            if let n = work.note {
                Text(n).font(.footnote).fixedSize(horizontal: false, vertical: true).padding(.leading, 4).accessibilityIdentifier("bringin-note")
            }
        }
        // The line under the button must not push the Film button beside it out of line.
        .alignmentGuide(VerticalAlignment.center) { _ in 25 }
        .accessibilityElement(children: .contain)
        .photosPicker(isPresented: $picking, selection: $picked, maxSelectionCount: 10, selectionBehavior: .ordered, matching: .videos, photoLibrary: .shared())
        .onChange(of: picked) { _, items in
            guard !items.isEmpty else { return }
            picked = []
            bring(items.map { $0.itemIdentifier.map { .photos($0) } ?? .unknown })
        }
        .fileImporter(isPresented: $choosing, allowedContentTypes: [.movie], allowsMultipleSelection: true) { result in
            switch result {
            case .success(let urls): bring(urls.map { .file($0) })
            case .failure(let error): work.note = "The file could not be opened: \(error.localizedDescription)"
            }
        }
        .onAppear { visible = true }
        .onDisappear { visible = false }
    }

    private func fromPhotos() {
        work.note = nil
        guard !Library.offLimits else { work.note = "Photos is not used in the demo."; return }
        Task {
            // The clip only points to the video, so Form Check itself must be able to see it.
            let access = await Library.shared.askAccess()
            if access == .allowed { picking = true } else { work.note = Library.accessWords(access) }
        }
    }
    private func bring(_ sources: [FilmBringIn.Source]) {
        let movement = movementID, person = personID, model = asModel
        Task {
            let ids = await work.bring(sources, movementID: movement, personID: person, asModel: model, store: store)
            // Only when he is still on this page, with nothing else open over it.
            if sources.count == 1, let id = ids.first, visible, nav.sheet == nil, movement == movementID { nav.open(.clip(id)) }
        }
    }
}
