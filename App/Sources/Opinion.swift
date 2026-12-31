import SwiftUI
import FormCheckCore

// "Opinion": Claude looks at a few still pictures of the clip and says what it sees, in plain words.
// Only when he presses the button; with his own key (Settings); with a monthly limit.

/// The key, the limit and the month's spending, as the screens see them. The limit and the spending belong to this
/// device; the key travels. 🚨 In a demo or a screen test nothing here touches the Keychain, the internet or real figures.
@MainActor
final class OpinionBook: ObservableObject {
    static let shared = OpinionBook()
    nonisolated static var pretend: Bool { Store.isDemo || Store.isUITesting }

    enum KeyState { case none, set, unreadable }
    @Published private(set) var key: KeyState = .none
    @Published private(set) var spent = 0.0
    /// The part of `spent` that no answer confirmed: questions that went out and ended without one.
    @Published private(set) var guessed = 0.0
    @Published var limit = OpinionRules.usualLimit {
        didSet { if !Self.pretend { UserDefaults.standard.set(limit, forKey: "opinionLimit") } }
    }

    private init() {
        if Self.pretend {
            key = Store.isDemo ? .set : .none
            spent = Store.isDemo ? 0.37 : 0
        } else {
            let kept = UserDefaults.standard.integer(forKey: "opinionLimit")
            if OpinionRules.limits.contains(kept) { limit = kept }
            refresh()
        }
    }

    private static var monthName: String { "opinionSpent-" + OpinionRules.monthKey(Date()) }
    private static var guessedName: String { "opinionGuessed-" + OpinionRules.monthKey(Date()) }

    /// Looks again: a key may have come from another device, or a new month begun.
    func refresh() {
        guard !Self.pretend else { return }
        do { key = try OpinionKey.read() == nil ? .none : .set } catch { key = .unreadable }
        spent = UserDefaults.standard.double(forKey: Self.monthName)
        guessed = UserDefaults.standard.double(forKey: Self.guessedName)
    }
    /// A question went out and no answer says what it cost: it counts as the most one can cost.
    func addMost() {
        guard !Self.pretend else { return }
        add(OpinionRules.mostForOne)
        guessed = UserDefaults.standard.double(forKey: Self.guessedName) + OpinionRules.mostForOne
        UserDefaults.standard.set(guessed, forKey: Self.guessedName)
    }
    func add(_ dollars: Double) {
        guard !Self.pretend else { return }
        spent = UserDefaults.standard.double(forKey: Self.monthName) + dollars
        UserDefaults.standard.set(spent, forKey: Self.monthName)
    }
    func save(_ new: String) -> Bool {
        if Self.pretend { key = .set; return true }
        let ok = (try? OpinionKey.save(new)) != nil
        refresh()
        return ok
    }
    func remove() -> Bool {
        if Self.pretend { key = .none; return true }
        let ok = (try? OpinionKey.remove()) != nil
        refresh()
        return ok
    }
}

/// The page that asks for and shows an opinion on one clip. `frames` hands over about eight still pictures
/// spread over the played part of the clip (each at most ~768 points on its longer side).
struct OpinionSheet: View {
    var clipID: String
    var frames: () async -> [CGImage]
    @EnvironmentObject private var store: Store
    @ObservedObject private var book = OpinionBook.shared
    @Environment(\.dismiss) private var dismiss
    @State private var work: Task<Void, Never>?
    @State private var waiting = false
    @State private var problem = ""
    /// An answer that could not be kept with the clip is still shown: it was paid for.
    @State private var unsaved = ""
    /// The last question went out and ended without an answer.
    @State private var counted = false

    var body: some View {
        let clip = store.all.clip(clipID)
        let shown = unsaved.isEmpty ? (clip?.opinion ?? "") : unsaved
        NavigationStack {
            Page {
                Card(wash: Theme.opinion) {
                    HStack(alignment: .top, spacing: 8) {
                        IconBadge(symbol: "text.bubble.fill", colour: Theme.opinion)
                        Text("Up to \(OpinionRules.maxPictures) still pictures of this clip go to Anthropic, with its details and note. Claude answers in a few lines. It is an opinion, not a coach.")
                            .font(.subheadline).fixedSize(horizontal: false, vertical: true)
                    }
                }
                if waiting {
                    Card {
                        HStack(spacing: 8) {
                            ProgressView().controlSize(.small)
                            Text("Claude is looking …").font(.body.weight(.semibold))
                        }
                        .frame(maxWidth: .infinity, minHeight: 34)
                    }
                    Button { stop() } label: { Label("Cancel", systemImage: "xmark") }
                        .buttonStyle(TintButtonStyle(colour: Theme.opinion)).accessibilityIdentifier("opinion-cancel")
                } else {
                    Button { start() } label: { Label("Ask for an opinion", systemImage: "text.bubble.fill") }
                        .buttonStyle(MainButtonStyle(colour: Theme.opinion)).accessibilityIdentifier("opinion-ask")
                }
                if !problem.isEmpty { NoticeCard(text: problem, alarm: true, id: "opinion-problem") }
                if counted {
                    Text(OpinionRules.guessedWords(OpinionRules.mostForOne)).font(.footnote).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true).padding(.leading, 4).accessibilityIdentifier("opinion-counted")
                }
                if !shown.isEmpty {
                    PartHeading(text: heading(clip), colour: Theme.opinion).padding(.top, 4).padding(.leading, 4)
                    Card {
                        Text(shown).font(.body).lineSpacing(3).textSelection(.enabled)
                            .fixedSize(horizontal: false, vertical: true)
                            .accessibilityIdentifier("opinion-text")
                    }
                }
            }
            .navigationTitle("Opinion").inlineTitle()
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { stop(); dismiss() }.fontWeight(.semibold).keyboardShortcut(.cancelAction).macProminent()
                        .accessibilityIdentifier("opinion-done")
                }
            }
        }
        .tint(Theme.opinion)
        .screenID("opinion-screen")
        .notSavedAlert()
        .macSheet()
        // A swipe by accident would throw away an answer that is already being paid for.
        .interactiveDismissDisabled(waiting)
        .onAppear { book.refresh() }
        .onDisappear { stop() }
    }

    private func heading(_ clip: Clip?) -> String {
        guard unsaved.isEmpty, let day = clip?.opinionAt else { return "Opinion" }
        return "Opinion of \(day.formatted(.dateTime.day().month(.abbreviated).year()))"
    }

    private func start() {
        guard !waiting else { return }
        problem = ""; counted = false; waiting = true
        work = Task {
            do { try await ask() } catch let p as OpinionProblem {
                if !Task.isCancelled { problem = p.words }
            } catch {
                if !Task.isCancelled { problem = "Something went wrong on this \(Device.word). Try again." }
            }
            // After a Cancel the page already belongs to the next question.
            if !Task.isCancelled { waiting = false }
        }
    }
    private func stop() { work?.cancel(); work = nil; waiting = false }

    private func ask() async throws {
        if OpinionBook.pretend {
            try await Task.sleep(nanoseconds: 1_200_000_000)
            return keep(Self.sample)
        }
        guard let clip = store.all.clip(clipID) else { throw OpinionProblem(words: "This clip is not in Form Check any more.") }
        book.refresh()
        let key: String
        do {
            guard let k = try OpinionKey.read() else { throw OpinionProblem(words: "There is no key yet. Paste yours in Settings › Opinion.") }
            key = k
        } catch is OpinionKey.Trouble {
            throw OpinionProblem(words: "The key could not be read on this \(Device.word). Unlock it and try again, or paste the key again in Settings › Opinion.")
        }
        guard OpinionRules.fits(spent: book.spent, limit: book.limit) else {
            throw OpinionProblem(words: OpinionRules.limitWords(spent: book.spent, limit: book.limit))
        }
        guard await OpinionClient.hasInternet() else { throw OpinionProblem(words: "There is no internet. Try again when you are online.") }

        let pictures = await OpinionClient.prepare(OpinionClient.spread(await frames()))
        try Task.checkCancellation()
        guard let shape = pictures.first?.aspect else {
            throw OpinionProblem(words: "No pictures could be taken from this clip. Its video may still be coming from iCloud. Play it once, then try again.")
        }
        let movement = store.all.movement(clip.movementID)
        let points = pictures.map { $0.pose?.points ?? [:] }
        let facts = OpinionFacts(sport: movement?.knownSport ?? .other, movement: movement?.title ?? "Movement",
                                 cue: clip.cue, detail: clip.detail, note: clip.note, isModel: clip.isModel,
                                 measures: zip(points, pictures).map { PoseRules.words(PoseRules.measures($0, aspect: $1.aspect)) },
                                 headLine: PoseRules.headMove(points, aspect: shape).map { PoseRules.words($0) } ?? "")
        let sent = OpinionSent()
        let a: OpinionClient.Answer
        do {
            a = try await OpinionClient.ask(key: key, pictures: pictures, question: OpinionRules.question(facts, pictures: pictures.count), sent: sent)
        } catch {
            // Also after Cancel: Anthropic may have worked on it and charge for it.
            if sent.mayCost { book.addMost(); counted = true }
            throw error
        }
        // Counted first: it is paid for, whatever the answer holds.
        book.add(OpinionRules.cost(input: a.input, output: a.output))
        try Task.checkCancellation()
        if a.stop == "refusal" { throw OpinionProblem(words: "Claude did not want to answer about these pictures. Try another clip.") }
        guard !a.text.isEmpty else { throw OpinionProblem(words: "Claude sent an empty answer. Try again.") }
        keep(a.stop == "max_tokens" ? a.text + " … (cut off)" : a.text)
    }

    private func keep(_ text: String) {
        unsaved = ""
        let saved = store.updateClip(clipID) { $0.opinion = text; $0.opinionAt = .stamp }
        if !saved || store.all.clip(clipID)?.opinion != text {
            unsaved = text
            problem = "The opinion could not be saved with the clip. It is only shown here."
        }
    }

    /// Invented, for the pictures and the tests.
    private static let sample = """
    Your balance looks good: you finish on your front foot and stay there.
    Your head stays almost still until you hit the ball.
    What stands out: your front arm bends early on the way up, so the swing gets shorter.
    Try next time: keep the front arm long until your hands reach your shoulder.
    From these pictures I cannot tell where the club face points when it meets the ball.
    """
}

/// The part of Settings for the opinion: the key, the monthly limit, and what was spent this month.
struct OpinionSettings: View {
    @ObservedObject private var book = OpinionBook.shared
    @State private var pasted = ""
    @State private var problem = ""
    @State private var asking = false

    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: Theme.gap) {
                HStack(spacing: 8) {
                    IconBadge(symbol: "key.fill", colour: Theme.opinion)
                    VStack(alignment: .leading, spacing: 0) {
                        Text(keyLine).font(.body.weight(.semibold)).accessibilityIdentifier("opinion-key-line")
                        Text("It is made at console.anthropic.com. Your account there pays a few cents for each opinion.")
                            .font(.subheadline).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                }
                SecureField(book.key == .set ? "Paste a new key" : "Paste your key", text: $pasted)
                    .textFieldStyle(.roundedBorder).autocorrectionDisabled().privacySensitive()
                    .onSubmit { save() }
                    .accessibilityIdentifier("opinion-key-field")
                HStack(spacing: Theme.gap) {
                    Button { save() } label: { Label("Save", systemImage: "checkmark") }
                        .buttonStyle(MainButtonStyle(colour: Theme.opinion)).accessibilityIdentifier("opinion-key-save")
                    if book.key != .none {
                        Button { asking = true } label: { Label("Remove", systemImage: "trash") }
                            .buttonStyle(TintButtonStyle(colour: Theme.opinion, height: 50)).accessibilityIdentifier("opinion-key-remove")
                    }
                }
                if !problem.isEmpty {
                    Label(problem, systemImage: "exclamationmark.triangle.fill").font(.subheadline).foregroundStyle(Theme.warn)
                        .fixedSize(horizontal: false, vertical: true).accessibilityIdentifier("opinion-key-problem")
                }
                Text("Limit for a month").font(.subheadline.weight(.semibold)).padding(.top, 4)
                HStack(spacing: Theme.gap) {
                    ForEach(OpinionRules.limits, id: \.self) { d in
                        ChoiceButton(title: "$\(d)", symbol: nil, chosen: d == book.limit, colour: Theme.opinion, id: "opinion-limit-\(d)") { book.limit = d }
                    }
                }
                Text(OpinionRules.spentLine(spent: book.spent, limit: book.limit)).font(.subheadline.weight(.semibold))
                    .accessibilityIdentifier("opinion-spent")
                if book.guessed > 0 {
                    Text(OpinionRules.guessedWords(book.guessed)).font(.footnote).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true).accessibilityIdentifier("opinion-guessed")
                }
                Text("The key works on all your devices. Each device has its own limit and counts its own opinions.")
                    .font(.footnote).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
        .onAppear { book.refresh() }
        .confirmationDialog("Remove the key from all your devices?", isPresented: $asking, titleVisibility: .visible) {
            Button("Remove", role: .destructive) { problem = book.remove() ? "" : "The key could not be removed. Try again." }
            Button("Cancel", role: .cancel) {}
        } message: { Text("The opinions you already have stay with their clips.") }
    }

    private var keyLine: String {
        switch book.key {
        case .set: "Your key is set"
        case .none: "No key yet"
        case .unreadable: "The key cannot be read right now"
        }
    }

    private func save() {
        guard !pasted.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { problem = "Paste your key first."; return }
        guard let key = OpinionRules.cleanKey(pasted) else { problem = "This is not a key for asking Claude. It begins with sk-ant-."; return }
        guard book.save(key) else { problem = "The key could not be saved on this \(Device.word). Try again."; return }
        pasted = ""; problem = ""
        Keyboard.endEditing()
    }
}
