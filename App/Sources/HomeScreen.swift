import SwiftUI
import FormCheckCore

/// The first screen: who is picked, then every movement under its sport's own colour.
struct HomeScreen: View {
    @EnvironmentObject private var store: Store
    @EnvironmentObject private var nav: Nav
    @Environment(\.colorScheme) private var scheme
    @State private var filming = false

    var body: some View {
        let data = store.all
        let person = nav.person(in: data)
        let offered = Keep.offered(in: data)
        Page {
            if let notice = store.storageNotice { NoticeCard(text: notice, alarm: store.storageAlarm, id: "home-notice") }
            PersonSwitch()
            ForEach(Sport.allCases) { sport in
                let moves = data.liveMovements.filter { $0.knownSport == sport }
                if !moves.isEmpty {
                    SportBar(sport: sport).padding(.top, 4)
                    ForEach(moves) { m in
                        let sum = ClipRules.summary(in: data, person: person?.id ?? "", movement: m.id)
                        Button { nav.show(movement: m.id) } label: {
                            Card(wash: nav.wide && nav.selected == m.id ? Theme.sport(sport) : nil) {
                                HStack(spacing: 8) {
                                    Text(m.title).font(.body.weight(.semibold)).foregroundStyle(.primary)
                                    Spacer(minLength: 4)
                                    Text(sum.count == 0 ? "No clips yet" : Words.clips(sum.count) + (sum.newest.map { " · " + Words.day($0) } ?? ""))
                                        .font(.subheadline).foregroundStyle(.secondary)
                                    Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
                                }
                            }
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("home-movement-\(m.id)")
                    }
                }
            }
            if !offered.isEmpty {
                NavRow(symbol: "clock.arrow.circlepath", colour: Theme.storage, title: "\(Words.clips(offered.count)) older than 3 months",
                       sub: "Without a star. Keep them or remove them.", id: "home-offered") { nav.open(.offered) }
                    .padding(.top, 4)
            }
            HStack(spacing: Theme.gap) {
                #if os(iOS)      // the Mac does not film
                Button { filming = true } label: { Label("Film", systemImage: "video.fill").frame(maxWidth: .infinity, minHeight: 50) }
                    .buttonStyle(MainButtonStyle(colour: Theme.sport(.golf))).accessibilityIdentifier("home-film")
                    .searchPick(isPresented: $filming, items: data.liveMovements.map { PickItem(id: $0.id, name: "\($0.knownSport.title): \($0.title)", symbol: $0.knownSport.symbol) },
                                tint: Theme.ink(Theme.sport(.golf), scheme), key: "home-film", afterClose: true) { id in
                        nav.selected = id
                        nav.sheet = .film(id)
                    }
                #endif
                Button { nav.sheet = .editMovement(nil) } label: { Label("Add a movement", systemImage: "plus").lineLimit(1).minimumScaleFactor(0.75).padding(.horizontal, 6) }
                    .buttonStyle(MainButtonStyle(colour: Theme.people)).accessibilityIdentifier("home-add-movement")
            }
            .padding(.top, 6)
        }
        .navigationTitle("Form Check")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button { nav.open(.settings) } label: { Image(systemName: "gearshape.fill") }
                    .accessibilityLabel("Settings").accessibilityIdentifier("home-settings")
            }
        }
        .screenID("home-screen")
    }
}

/// Who is filmed: one full-colour button per person, side by side.
struct PersonSwitch: View {
    @EnvironmentObject private var store: Store
    @EnvironmentObject private var nav: Nav
    var body: some View {
        let people = store.all.livePersons
        let picked = nav.person(in: store.all)?.id
        if people.count > 1 {
            HStack(spacing: Theme.gap) {
                ForEach(people) { p in
                    ChoiceButton(title: p.name, symbol: "person.fill", chosen: p.id == picked, colour: Theme.people, id: "person-\(p.id)") { nav.personID = p.id }
                }
            }
        }
    }
}

/// A sport's heading: a full-colour bar with its symbol and name.
struct SportBar: View {
    var sport: Sport
    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: sport.symbol).font(.system(size: 20, weight: .bold))
            Text(sport.title).font(.headline)
            Spacer(minLength: 0)
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 10).padding(.vertical, 5)
        .background(Theme.sport(sport), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
        .accessibilityElement(children: .combine).accessibilityAddTraits(.isHeader)
    }
}

/// A clip's still picture, loaded from Photos; a grey card with the sport's symbol until it is there.
struct ClipThumb: View {
    var clip: Clip
    var sport: Sport
    @State private var image: PlatformImage?
    var body: some View {
        ZStack {
            Color(hex: "2A2D33")
            if let image {
                #if canImport(UIKit)
                Image(uiImage: image).resizable().scaledToFill()
                #else
                Image(nsImage: image).resizable().scaledToFill()
                #endif
            } else {
                Image(systemName: sport.symbol).font(.system(size: 34, weight: .semibold)).foregroundStyle(.white.opacity(0.55))
            }
        }
        .task(id: clip.id + clip.cloudID) { image = await Library.shared.thumbnail(for: clip, side: 320) }
        .accessibilityHidden(true)
    }
}

/// One movement: its clips for the picked person, newest first, then the model clips.
struct MovementScreen: View {
    var id: String
    @EnvironmentObject private var store: Store
    @EnvironmentObject private var nav: Nav
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let data = store.all
        let person = nav.person(in: data)
        if let m = data.movement(id) {
            let sport = m.knownSport
            let colour = Theme.sport(sport)
            let own = ClipRules.clips(in: data, person: person?.id ?? "", movement: id).filter { !$0.isModel }
            let models = ClipRules.models(in: data, movement: id)
            Page(maxWidth: 900) {
                // On a wide window the first screen stands beside this page and says it already.
                if !nav.wide, let notice = store.storageNotice { NoticeCard(text: notice, alarm: store.storageAlarm, id: "movement-notice") }
                if nav.wide { PersonSwitchSmall() }
                HStack(spacing: Theme.gap) {
                    #if os(iOS)
                    Button { nav.sheet = .film(id) } label: { Label("Film", systemImage: "video.fill") }
                        .buttonStyle(MainButtonStyle(colour: colour)).accessibilityIdentifier("movement-film")
                    #endif
                    BringInButton(movementID: id, personID: person?.id ?? "p_1")
                }
                if own.isEmpty {
                    Card { Text("No clips of \(m.title) for \(person?.name ?? "you") yet. \(Device.films ? "Film one, or bring" : "Bring") one in from Photos or a file.")
                        .font(.subheadline).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true) }
                } else {
                    grid(own, sport)
                }
                PartHeading(text: "Model clips", colour: colour).padding(.top, 6).padding(.leading, 4)
                Text("A professional's or a coach's clip of \(m.title), to put beside your own.")
                    .font(.footnote).foregroundStyle(.secondary).padding(.leading, 4).fixedSize(horizontal: false, vertical: true)
                if !models.isEmpty { grid(models, sport) }
                BringInButton(movementID: id, personID: person?.id ?? "p_1", asModel: true)
            }
            .navigationTitle("\(sport.title) · \(m.title)")
            .tint(colour)
            .screenID("movement-screen")
        } else {
            Page { Card { Text("This movement is gone.").foregroundStyle(.secondary) } }
        }
    }

    private func grid(_ clips: [Clip], _ sport: Sport) -> some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: Theme.gap, alignment: .top)], spacing: Theme.gap) {
            ForEach(clips) { c in ClipCard(clip: c, sport: sport) }
        }
    }
}

/// On a wide window the person switch sits on the movement page too (the list on the left has it as well).
private struct PersonSwitchSmall: View {
    var body: some View { EmptyView() }
}

/// One clip in a movement's grid: its picture, its day, its star, what he was working on.
struct ClipCard: View {
    var clip: Clip
    var sport: Sport
    @EnvironmentObject private var store: Store
    @EnvironmentObject private var nav: Nav
    var body: some View {
        Button { nav.open(.clip(clip.id)) } label: {
            VStack(alignment: .leading, spacing: 4) {
                ClipThumb(clip: clip, sport: sport)
                    .frame(maxWidth: .infinity).aspectRatio(3.0 / 4.0, contentMode: .fit)
                    .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                    .overlay(alignment: .topTrailing) {
                        if clip.star {
                            Image(systemName: "star.fill").font(.system(size: 20, weight: .bold)).foregroundStyle(Color(hex: "F2C230"))
                                .padding(6).accessibilityLabel("Starred")
                        }
                    }
                HStack(spacing: 4) {
                    Text(Words.day(clip.takenAt)).font(.subheadline.weight(.semibold)).foregroundStyle(.primary)
                    if clip.isModel { Text("Model").font(.caption.weight(.bold)).foregroundStyle(.white).padding(.horizontal, 6).padding(.vertical, 1)
                        .background(Theme.sport(sport), in: Capsule()) }
                    if clip.isGuest { Label("Shared", systemImage: "person.2.fill").font(.caption.weight(.bold)).foregroundStyle(.white).padding(.horizontal, 6).padding(.vertical, 1)
                        .background(Color(hex: Guide.Hex.together), in: Capsule()) }
                    Spacer(minLength: 0)
                }
                let line = [clip.cue, clip.detail].filter { !$0.isEmpty }.joined(separator: " · ")
                if !line.isEmpty { Text(line).font(.footnote).foregroundStyle(.secondary).lineLimit(1) }
            }
            .padding(6)
            .background(Theme.cardBack, in: RoundedRectangle(cornerRadius: Theme.corner, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("clip-card-\(clip.id)")
        .contextMenu {
            if !clip.isGuest {
            Button { store.updateClip(clip.id) { $0.star.toggle() } } label: { Label(clip.star ? "Take the star off" : "Star", systemImage: clip.star ? "star.slash" : "star") }
            Button { nav.sheet = .clipInfo(clip.id) } label: { Label("Details", systemImage: "square.and.pencil") }
            }
        }
    }
}
