import SwiftUI
import FormCheckCore

/// Cancel and Save at the top of every page that changes something; on the Mac, Escape is Cancel.
struct SaveBar: ViewModifier {
    var title: String
    var canSave = true
    /// A pick list is open over the page: Escape and Enter are its.
    var waiting = false
    var save: () -> Void
    @Environment(\.dismiss) private var dismiss
    func body(content: Content) -> some View {
        NavigationStack {
            content
                .navigationTitle(title).inlineTitle()
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() }.disabled(waiting).accessibilityIdentifier("sheet-cancel") }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Save") { Keyboard.endEditing(); save() }.fontWeight(.semibold).disabled(!canSave || waiting).macProminent()
                            .accessibilityIdentifier("sheet-save")
                    }
                }
        }
        .notSavedAlert()
        .macSheet()
    }
}

/// One line of words with its name above it.
private struct Field: View {
    var title: String
    var prompt: String
    @Binding var text: String
    var id: String
    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.subheadline.weight(.semibold))
            TextField(prompt, text: $text).textFieldStyle(.roundedBorder).accessibilityIdentifier(id)
        }
    }
}

private let notRemoved = "Photos did not remove the videos. Nothing was taken off the list."

/// A clip's details: star, what he was working on, club or pace or place, a note, where it belongs.
struct ClipInfoSheet: View {
    var id: String
    @EnvironmentObject private var store: Store
    @EnvironmentObject private var nav: Nav
    @Environment(\.dismiss) private var dismiss
    @State private var draft: Clip?
    /// The clip as it was when the page opened: only what was changed here is saved.
    @State private var opened: Clip?
    @State private var asking = false
    @State private var gone = false
    @State private var busy = false
    @State private var problem = ""
    @State private var listOpen = false
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let data = store.all
        let sport = data.movement(draft?.movementID ?? "")?.knownSport ?? .other
        let colour = Theme.sport(sport)
        let shared = data.clip(id).map { !$0.cloudID.isEmpty && ClipRules.videosToRemove([$0], in: data).isEmpty } ?? false
        Page {
            if draft != nil {
                Card {
                    VStack(alignment: .leading, spacing: Theme.gap) {
                        Toggle(isOn: bind(\.star)) { Label("Star: a good one, kept for good", systemImage: "star.fill") }
                            .accessibilityIdentifier("info-star")
                        Toggle(isOn: bind(\.isModel)) { Label("Model clip: a professional or a coach", systemImage: "person.crop.rectangle.badge.plus") }
                            .accessibilityIdentifier("info-model")
                    }
                }
                .tint(colour)
                Card {
                    VStack(alignment: .leading, spacing: Theme.gap) {
                        Field(title: "Working on", prompt: "Elbow high", text: bind(\.cue), id: "info-cue")
                        Field(title: sport.detailWord, prompt: sport == .golf ? "7 iron" : "5:40 per km", text: bind(\.detail), id: "info-detail")
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Note").font(.subheadline.weight(.semibold))
                            TextEditor(text: bind(\.note)).frame(minHeight: 90).scrollContentBackground(.hidden)
                                .padding(4).background(Theme.page, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                                .accessibilityIdentifier("info-note")
                        }
                    }
                }
                Card {
                    VStack(alignment: .leading, spacing: Theme.gap) {
                        HStack {
                            Text("Movement").font(.subheadline.weight(.semibold))
                            Spacer()
                            SearchPickButton(items: data.liveMovements.map { PickItem(id: $0.id, name: "\($0.knownSport.title): \($0.title)", symbol: $0.knownSport.symbol) },
                                             chosen: [bind(\.movementID).wrappedValue], tint: Theme.ink(colour, scheme), key: "info-movement", isOpen: $listOpen) { bind(\.movementID).wrappedValue = $0 }
                        }
                        HStack {
                            Text("Person").font(.subheadline.weight(.semibold))
                            Spacer()
                            Picker("Person", selection: bind(\.personID)) {
                                ForEach(data.livePersons) { p in Text(p.name).tag(p.id) }
                            }.labelsHidden().accessibilityIdentifier("info-person")
                        }
                        DatePicker("Filmed on", selection: bind(\.takenAt), displayedComponents: .date).font(.subheadline.weight(.semibold))
                    }
                }
                Button { asking = true } label: { Label("Remove this clip", systemImage: "trash") }
                    .buttonStyle(TintButtonStyle(colour: Theme.storage)).disabled(busy).accessibilityIdentifier("info-remove")
                if !problem.isEmpty { NoticeCard(text: problem, alarm: true, id: "info-problem") }
            }
        }
        .alert("This clip was removed on another device.", isPresented: $gone) { Button("OK", role: .cancel) { dismiss() } }
        .modifier(SaveBar(title: "Clip details", waiting: listOpen) {
            save()
        })
        .onAppear { if draft == nil { draft = data.clip(id); opened = draft } }
        .confirmationDialog("Remove this clip?", isPresented: $asking, titleVisibility: .visible) {
            Button("Remove from Form Check only") { remove(fromPhotos: false) }
            if !shared { Button("Remove from Photos too", role: .destructive) { remove(fromPhotos: true) } }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(shared ? "Its lines and notes go. The video stays in Photos: another clip uses it."
                 : "Its lines and notes go. \"From Photos too\" also takes the video out of Photos; Photos asks you once more.")
        }
    }

    private func bind<T>(_ path: WritableKeyPath<Clip, T>) -> Binding<T> {
        Binding(get: { draft![keyPath: path] }, set: { draft?[keyPath: path] = $0 })
    }
    /// Only what was changed on this page: lines, cut or opinion that arrived meanwhile stay.
    private func save() {
        guard let draft, let opened else { dismiss(); return }
        guard store.all.clip(id) != nil else { gone = true; return }
        let saved = store.updateClip(id) { c in
            func put<T: Equatable>(_ path: WritableKeyPath<Clip, T>) { if draft[keyPath: path] != opened[keyPath: path] { c[keyPath: path] = draft[keyPath: path] } }
            put(\.star); put(\.isModel); put(\.cue); put(\.detail); put(\.note); put(\.movementID); put(\.personID); put(\.takenAt)
        }
        if saved { dismiss() }
    }
    private func remove(fromPhotos: Bool) {
        guard let clip = store.all.clip(id) else { gone = true; return }
        // Asked before any video goes: a list that cannot be changed now must not lose its videos.
        guard !busy, !store.refusesChanges() else { return }
        problem = ""
        busy = true
        Task {
            defer { busy = false }
            let videos = fromPhotos ? ClipRules.videosToRemove([clip], in: store.all) : []
            if !videos.isEmpty {
                guard await Library.shared.remove(videos, others: store.all.liveClips.filter { $0.id != id }) else { problem = notRemoved; return }
                if Library.shared.notFound.contains(id) {
                    problem = "Its video is not on this device, so nothing was removed. Use \"Remove from Form Check only\", or do it on the device that has the video."
                    return
                }
            }
            if store.removeClips([id]) {
                nav.path.removeAll { $0 == .clip(id) || { if case .beside(let a, let b) = $0 { return a == id || b == id }; return false }($0) }
                dismiss()
            }
        }
    }
}

/// A movement: its sport and its name.
struct MovementSheet: View {
    var id: String?
    @EnvironmentObject private var store: Store
    @Environment(\.dismiss) private var dismiss
    @State private var sport = Sport.golf
    @State private var name = ""
    @State private var loaded = false
    @State private var asking = false

    var body: some View {
        let holds = id.map { i in store.all.liveClips.contains { $0.movementID == i } } ?? false
        Page {
            Card {
                VStack(alignment: .leading, spacing: Theme.gap) {
                    Text("Sport").font(.subheadline.weight(.semibold))
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: Theme.gap), GridItem(.flexible(), spacing: Theme.gap)], spacing: Theme.gap) {
                        ForEach(Sport.allCases) { s in
                            ChoiceButton(title: s.title, symbol: s.symbol, chosen: s == sport, colour: Theme.sport(s), id: "movement-sport-\(s.rawValue)") { sport = s }
                        }
                    }
                    Field(title: "Name", prompt: "Bunker shot", text: $name, id: "movement-name")
                }
            }
            if id != nil {
                Button { asking = true } label: { Label("Remove this movement", systemImage: "trash") }
                    .buttonStyle(TintButtonStyle(colour: Theme.storage)).disabled(holds).accessibilityIdentifier("movement-remove")
                if holds {
                    Text("It still holds clips. Move or remove them first.").font(.footnote).foregroundStyle(.secondary).padding(.leading, 4)
                }
            }
        }
        .modifier(SaveBar(title: id == nil ? "New movement" : "Movement", canSave: !name.trimmingCharacters(in: .whitespaces).isEmpty) {
            var m = id.flatMap { store.all.movement($0) } ?? Movement(sport: sport, name: "")
            m.sport = sport.rawValue; m.name = name.trimmingCharacters(in: .whitespaces)
            if store.saveMovement(m) { dismiss() }
        })
        .onAppear {
            guard !loaded else { return }
            loaded = true
            if let id, let m = store.all.movement(id) { sport = m.knownSport; name = m.name }
        }
        .confirmationDialog("Remove this movement?", isPresented: $asking, titleVisibility: .visible) {
            Button("Remove", role: .destructive) { if let id, store.removeMovement(id) { dismiss() } }
            Button("Cancel", role: .cancel) {}
        }
    }
}

/// A person: the name.
struct PersonSheet: View {
    var id: String?
    @EnvironmentObject private var store: Store
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var loaded = false
    @State private var asking = false

    var body: some View {
        let holds = id.map { i in store.all.liveClips.contains { $0.personID == i } } ?? false
        let last = store.all.livePersons.count <= 1
        Page {
            Card { Field(title: "Name", prompt: "Name", text: $name, id: "person-name") }
            if id != nil {
                Button { asking = true } label: { Label("Remove this person", systemImage: "trash") }
                    .buttonStyle(TintButtonStyle(colour: Theme.storage)).disabled(holds || last).accessibilityIdentifier("person-remove")
                if holds { Text("This person still has clips. Move or remove them first.").font(.footnote).foregroundStyle(.secondary).padding(.leading, 4) }
                else if last { Text("The last person stays.").font(.footnote).foregroundStyle(.secondary).padding(.leading, 4) }
            }
        }
        .modifier(SaveBar(title: id == nil ? "New person" : "Person", canSave: !name.trimmingCharacters(in: .whitespaces).isEmpty) {
            var p = id.flatMap { store.all.person($0) } ?? Person(name: "")
            p.name = name.trimmingCharacters(in: .whitespaces)
            if store.savePerson(p) { dismiss() }
        })
        .onAppear {
            guard !loaded else { return }
            loaded = true
            if let id, let p = store.all.person(id) { name = p.name }
        }
        .confirmationDialog("Remove this person?", isPresented: $asking, titleVisibility: .visible) {
            Button("Remove", role: .destructive) { if let id, store.removePerson(id) { dismiss() } }
            Button("Cancel", role: .cancel) {}
        }
    }
}

/// Settings › People.
struct PeopleScreen: View {
    @EnvironmentObject private var store: Store
    @EnvironmentObject private var nav: Nav
    var body: some View {
        Page {
            ForEach(store.all.livePersons) { p in
                let n = store.all.liveClips.filter { $0.personID == p.id && !$0.isModel }.count
                NavRow(symbol: "person.fill", colour: Theme.people, title: p.name, sub: Words.clips(n), id: "people-\(p.id)") { nav.sheet = .editPerson(p.id) }
            }
            Button { nav.sheet = .editPerson(nil) } label: { Label("Add a person", systemImage: "plus") }
                .buttonStyle(MainButtonStyle(colour: Theme.people)).accessibilityIdentifier("people-add")
        }
        .navigationTitle("People").inlineTitle().screenID("people-screen")
    }
}

/// Settings › Movements.
struct MovementsScreen: View {
    @EnvironmentObject private var store: Store
    @EnvironmentObject private var nav: Nav
    var body: some View {
        let data = store.all
        Page {
            ForEach(Sport.allCases) { sport in
                let moves = data.liveMovements.filter { $0.knownSport == sport }
                if !moves.isEmpty {
                    SportBar(sport: sport).padding(.top, 4)
                    ForEach(moves) { m in
                        let n = data.liveClips.filter { $0.movementID == m.id }.count
                        NavRow(symbol: sport.symbol, colour: Theme.sport(sport), title: m.title, sub: Words.clips(n), id: "movements-\(m.id)") { nav.sheet = .editMovement(m.id) }
                    }
                }
            }
            Button { nav.sheet = .editMovement(nil) } label: { Label("Add a movement", systemImage: "plus") }
                .buttonStyle(MainButtonStyle(colour: Theme.people)).accessibilityIdentifier("movements-add")
        }
        .navigationTitle("Movements").inlineTitle().screenID("movements-screen")
    }
}

/// Clips without a star that are older than three months: keep them, or remove them (from Photos too).
struct OfferedScreen: View {
    @EnvironmentObject private var store: Store
    @EnvironmentObject private var nav: Nav
    @State private var asking = false
    @State private var note = ""
    @State private var failed = false
    @State private var busy = false

    var body: some View {
        let data = store.all
        let offered = Keep.offered(in: data)
        Page(maxWidth: 900) {
            Text("These clips have no star and are older than 3 months. Nothing goes unless you press Remove.")
                .font(.subheadline).foregroundStyle(.secondary).padding(.leading, 4).fixedSize(horizontal: false, vertical: true)
            if offered.isEmpty {
                Card { Text("Nothing to look through.").font(.subheadline).foregroundStyle(.secondary) }
            } else {
                HStack(spacing: Theme.gap) {
                    Button { keep(offered) } label: { Label(offered.count == 1 ? "Keep it" : "Keep all \(offered.count)", systemImage: "checkmark") }
                        .buttonStyle(MainButtonStyle(colour: Theme.storage)).accessibilityIdentifier("offered-keep")
                    Button { asking = true } label: { Label(offered.count == 1 ? "Remove it" : "Remove all \(offered.count)", systemImage: "trash") }
                        .buttonStyle(TintButtonStyle(colour: Theme.storage, height: 50)).disabled(busy).accessibilityIdentifier("offered-remove")
                }
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: Theme.gap, alignment: .top)], spacing: Theme.gap) {
                    ForEach(offered) { c in
                        VStack(spacing: 4) {
                            ClipCard(clip: c, sport: data.movement(c.movementID)?.knownSport ?? .other)
                            Text([data.person(c.personID)?.name, data.movement(c.movementID)?.title].compactMap { $0 }.joined(separator: " · "))
                                .font(.footnote).foregroundStyle(.secondary).lineLimit(1)
                            Button { store.updateClip(c.id) { $0.star = true } } label: { Label("Star it", systemImage: "star") }
                                .buttonStyle(TintButtonStyle(colour: Theme.storage, height: 36)).accessibilityIdentifier("offered-star-\(c.id)")
                        }
                    }
                }
            }
            if failed, !note.isEmpty { NoticeCard(text: note, alarm: true, id: "offered-note") }
            else if !note.isEmpty { Text(note).font(.subheadline).foregroundStyle(.secondary).padding(.leading, 4).accessibilityIdentifier("offered-note") }
        }
        .navigationTitle("Older than 3 months").inlineTitle().screenID("offered-screen")
        .confirmationDialog("Remove these \(offered.count) clips?", isPresented: $asking, titleVisibility: .visible) {
            Button("Remove from Form Check and Photos", role: .destructive) { remove(offered) }
            Button("Cancel", role: .cancel) {}
        } message: { Text("Their videos go to Photos' Recently Deleted, where they stay 30 days. Photos asks you once more.") }
    }

    private func keep(_ clips: [Clip]) {
        let until = Keep.askAgain()
        if store.updateClips(clips.map(\.id), { $0.keepUntil = until }) { note = "Kept. They are offered again in 3 months."; failed = false }
    }
    private func remove(_ clips: [Clip]) {
        // Asked before any video goes: a list that cannot be changed now must not lose its videos.
        guard !busy, !store.refusesChanges() else { return }
        note = ""
        busy = true
        Task {
            defer { busy = false }
            let videos = ClipRules.videosToRemove(clips, in: store.all)
            let going = Set(clips.map(\.id))
            if !videos.isEmpty, !(await Library.shared.remove(videos, others: store.all.liveClips.filter { !going.contains($0.id) })) { note = notRemoved; failed = true; return }
            let stay = videos.isEmpty ? [] : Library.shared.notFound
            let gone = clips.filter { !stay.contains($0.id) }
            guard gone.isEmpty || store.removeClips(gone.map(\.id)) else { return }
            failed = false
            note = gone.isEmpty ? "Nothing was removed." : "\(Words.clips(gone.count)) removed."
            if !stay.isEmpty { note += " \(Words.clips(stay.count)) stayed: the video is not on this device." }
            if gone.contains(where: { c in !c.cloudID.isEmpty && !videos.contains { $0.id == c.id } }) { note += " Videos that another clip uses stay in Photos." }
        }
    }
}
