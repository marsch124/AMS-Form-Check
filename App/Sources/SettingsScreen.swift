import SwiftUI
import AVFoundation
import FormCheckCore
import UniformTypeIdentifiers

/// One row that opens a page.
struct NavRow: View {
    var symbol: String
    var colour: Color
    var title: String
    var sub: String?
    var id: String
    var action: () -> Void
    var body: some View {
        Button(action: action) {
            Card {
                HStack(spacing: 8) {
                    IconBadge(symbol: symbol, colour: colour, size: 34)
                    VStack(alignment: .leading, spacing: 0) {
                        Text(title).font(.body.weight(.semibold)).foregroundStyle(.primary)
                        if let sub { Text(sub).font(.subheadline).foregroundStyle(.secondary) }
                    }
                    Spacer(minLength: 4)
                    Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
                }
            }
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(id)
    }
}

/// What filming does on this device (kept on the device, not in iCloud).
enum FilmPrefs {
    static let countdowns = [3, 5, 10], lengths = [5, 8, 12, 20], rates = [120, 240], rests = [10, 15, 20, 30]
    static var countdown: Int { pick("filmCountdown", countdowns, 5) }
    static var seconds: Int { pick("filmSeconds", lengths, 8) }
    static var fps: Int { pick("filmFps", rates, 240) }
    /// Ten in a row: from one swing saved to the next one filmed.
    static var rest: Int { max(pick("filmRest", rests, 15), countdown) }
    /// Golf: listen for the hit and cut around it.
    static var cutsAtHit: Bool { UserDefaults.standard.object(forKey: "filmCutsAtHit") as? Bool ?? true }
    /// The outline of last time in the camera.
    static var outline: Bool { UserDefaults.standard.object(forKey: "filmOutline") as? Bool ?? true }
    private static func pick(_ key: String, _ allowed: [Int], _ fallback: Int) -> Int {
        let v = UserDefaults.standard.integer(forKey: key)
        return allowed.contains(v) ? v : fallback
    }
}

/// Settings: filming (green), people (indigo), movements, clips to look through, the opinion (plum), Photos and
/// iCloud (grey-blue), How it works, What's new, the version.
struct SettingsScreen: View {
    @EnvironmentObject private var store: Store
    @EnvironmentObject private var nav: Nav
    @ObservedObject private var library = Library.shared
    @ObservedObject private var link = TogetherLink.shared
    @AppStorage("filmCountdown") private var countdown = 5
    @AppStorage("filmSeconds") private var seconds = 8
    @AppStorage("filmFps") private var fps = 240
    @AppStorage("filmRest") private var rest = 15
    @AppStorage("filmCutsAtHit") private var cutsAtHit = true

    private var film: Color { Theme.sport(.golf) }

    var body: some View {
        let offered = Keep.offered(in: store.all)
        Page {
            #if os(iOS)
            PartHeading(text: "Filming on this \(Device.word)", colour: film).padding(.leading, 4)
            Card {
                VStack(alignment: .leading, spacing: Theme.gap) {
                    choice("Countdown before it films", FilmPrefs.countdowns, FilmPrefs.countdown, "s", "settings-countdown") { countdown = $0 }
                    choice("It films for", FilmPrefs.lengths, FilmPrefs.seconds, "s", "settings-seconds") { seconds = $0 }
                    choice("10 in a row: time between two", FilmPrefs.rests, FilmPrefs.rests.contains(rest) ? rest : 15, "s", "settings-rest") { rest = $0 }
                    choice("Pictures a second (slow motion)", FilmPrefs.rates, FilmPrefs.fps, "", "settings-fps") { fps = $0 }
                    Toggle(isOn: $cutsAtHit) {
                        VStack(alignment: .leading, spacing: 0) {
                            Text("Cut golf swings at the hit").font(.subheadline.weight(.semibold))
                            Text(AVCaptureDevice.authorizationStatus(for: .audio) == .denied ? "Off for now: iOS does not let Form Check use the microphone." : "The microphone hears the hit. No sound is kept.").font(.footnote).foregroundStyle(.secondary)
                        }
                    }
                    .tint(film).accessibilityIdentifier("settings-hit")
                }
            }
            Text("240 is the smoothest. When the camera cannot do it, Form Check takes the most it can.")
                .font(.footnote).foregroundStyle(.secondary).padding(.horizontal, 4).fixedSize(horizontal: false, vertical: true)
            #endif

            PartHeading(text: "People and movements", colour: Theme.people).padding(.top, 4).padding(.leading, 4)
            NavRow(symbol: "person.fill", colour: Theme.people, title: "People", sub: store.all.livePersons.map(\.name).joined(separator: ", "), id: "settings-people") { nav.open(.people) }
            NavRow(symbol: "list.bullet", colour: Theme.people, title: "Movements", sub: count(store.all.liveMovements.count, "movement"), id: "settings-movements") { nav.open(.movements) }

            NavRow(symbol: "person.2.fill", colour: Theme.together, title: "See each other's clips", sub: link.role == .none ? "Two people, each on their own iPhone" : "Shared with \(link.otherName)", id: "settings-together") { nav.open(.together) }

            PartHeading(text: "Clips", colour: Theme.storage).padding(.top, 4).padding(.leading, 4)
            NavRow(symbol: "clock.arrow.circlepath", colour: Theme.storage, title: "Older than 3 months (\(offered.count))",
                   sub: "Without a star; keep them or remove them", id: "settings-offered") { nav.open(.offered) }
            Card {
                HStack(spacing: 8) {
                    IconBadge(symbol: "photo.on.rectangle", colour: Theme.storage, size: 34)
                    Text(photosLine).font(.subheadline).fixedSize(horizontal: false, vertical: true).accessibilityIdentifier("settings-photos")
                }
            }

            PartHeading(text: "Opinion", colour: Theme.opinion).padding(.top, 4).padding(.leading, 4)
            OpinionSettings()

            PartHeading(text: "iCloud", colour: Theme.storage).padding(.top, 4).padding(.leading, 4)
            Card {
                VStack(alignment: .leading, spacing: Theme.gap) {
                    HStack(spacing: 8) {
                        IconBadge(symbol: "icloud.fill", colour: Theme.storage, size: 34)
                        VStack(alignment: .leading, spacing: 0) {
                            Text(store.cloudLine).font(.body.weight(.semibold)).fixedSize(horizontal: false, vertical: true)
                                .accessibilityIdentifier("settings-cloud")
                            if let last = store.lastSynced {
                                Text("Last read \(last.formatted(date: .omitted, time: .shortened))").font(.subheadline).foregroundStyle(.secondary)
                            }
                            if store.conflictsMerged > 0 {
                                Text("\(store.conflictsMerged) copies from two devices at once were merged in.").font(.subheadline).foregroundStyle(.secondary)
                            }
                        }
                    }
                    Button { store.syncNow() } label: { Label(store.syncing ? "Syncing…" : "Sync now", systemImage: "arrow.triangle.2.circlepath") }
                        .buttonStyle(TintButtonStyle(colour: Theme.storage)).accessibilityIdentifier("settings-sync")
                }
            }
            Text("iCloud holds the list, the notes and the lines. The videos stay in Photos.")
                .font(.footnote).foregroundStyle(.secondary).padding(.horizontal, 4).fixedSize(horizontal: false, vertical: true)
            NavRow(symbol: "lifepreserver.fill", colour: Theme.storage, title: "Safety copies (\(store.safetyCopies.count))",
                   sub: "One a day; put one back when something went wrong", id: "settings-copies") { nav.open(.copies) }

            PartHeading(text: "About", colour: Theme.storage).padding(.top, 4).padding(.leading, 4)
            NavRow(symbol: "book.fill", colour: Theme.storage, title: "How it works", sub: "The app in a minute, and Signs in this app", id: "settings-guide") { nav.open(.guide) }
            NavRow(symbol: "sparkles", colour: Theme.storage, title: "What's new", sub: "Every version, newest first", id: "settings-whatsnew") { nav.open(.whatsNew) }
            Text("AMS Form Check \(AppVersion.text)").font(.footnote).foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .center).padding(.top, 6)
                .accessibilityIdentifier("settings-version")
        }
        .navigationTitle("Settings")
        .inlineTitle()
        .screenID("settings-screen")
        .task { await library.askAccess() }
    }

    private var photosLine: String {
        switch library.access {
        case .allowed: "Form Check can see your videos in Photos."
        case .limited: "Photos lets Form Check see only some videos. Allow all of them in the device's Settings, or clips go missing."
        case .denied: "Photos is closed to Form Check. Allow it in the device's Settings to see your clips."
        case .unknown: "Photos has not been asked yet."
        }
    }

    private func choice(_ title: String, _ values: [Int], _ now: Int, _ unit: String, _ id: String, set: @escaping (Int) -> Void) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.subheadline.weight(.semibold))
            HStack(spacing: Theme.gap) {
                ForEach(values, id: \.self) { v in
                    ChoiceButton(title: unit.isEmpty ? "\(v)" : "\(v) \(unit)", symbol: nil, chosen: v == now, colour: film, id: "\(id)-\(v)") { set(v) }
                }
            }
        }
    }
}

/// The safety copies: make one now, or put everything back as it was in one (after keeping a copy of now).
struct SafetyCopiesScreen: View {
    @EnvironmentObject private var store: Store
    @Environment(\.colorScheme) private var scheme
    @State private var restoreURL: URL?
    @State private var note = ""
    /// What each copy holds, read in the background (a copy may still have to come from iCloud). Missing = not read yet.
    @State private var holds: [URL: CopyInfo] = [:]
    enum CopyInfo { case holds(String), inCloud, unreadable }
    /// Raised to read the rows again (a copy asked of iCloud may have arrived).
    @State private var again = 0

    var body: some View {
        Page {
            Button { note = store.writeCopy(named: "Copy") ? "A copy was made and checked." : "The copy could not be made." } label: {
                Label("Make a copy now", systemImage: "plus")
            }
            .buttonStyle(MainButtonStyle(colour: Theme.storage)).accessibilityIdentifier("copies-make")
            if !note.isEmpty { Text(note).font(.subheadline).foregroundStyle(.secondary).padding(.leading, 4).accessibilityIdentifier("copies-note") }
            PartHeading(text: "Put back", colour: Theme.storage).padding(.top, 4).padding(.leading, 4)
            Text("Tap a copy to put everything back as it was then. A copy of how it is now is kept first.")
                .font(.footnote).foregroundStyle(.secondary).padding(.leading, 4).fixedSize(horizontal: false, vertical: true)
            ForEach(store.safetyCopies, id: \.self) { url in
                Button { restoreURL = url } label: {
                    Card {
                        HStack(spacing: 8) {
                            IconBadge(symbol: "lifepreserver.fill", colour: Theme.storage, size: 30)
                            VStack(alignment: .leading, spacing: 0) {
                                Text(url.deletingPathExtension().lastPathComponent).font(.body.weight(.semibold)).foregroundStyle(.primary)
                                switch holds[url] {
                                case .some(.holds(let line)): Text(line).font(.footnote).foregroundStyle(.secondary)
                                case .some(.inCloud): Text("Still coming from iCloud").font(.footnote).foregroundStyle(.secondary)
                                case .some(.unreadable): Text("Cannot be read").font(.footnote).foregroundStyle(Theme.warn)
                                case .none: Text("Reading …").font(.footnote).foregroundStyle(.secondary)
                                }
                            }
                            Spacer(minLength: 0)
                        }
                    }
                }
                .buttonStyle(.plain)
            }
            if store.safetyCopies.isEmpty {
                Card { Text("None yet — the first is made with your first save of the day.").font(.subheadline).foregroundStyle(.secondary) }
            }
        }
        .navigationTitle("Safety copies")
        .inlineTitle()
        .tint(Theme.storage)
        .screenID("copies-screen")
        .onAppear { store.refreshCopies() }
        .task(id: "\(store.safetyCopies.count) \(store.safetyCopies.first?.lastPathComponent ?? "") \(again)") {
            // One copy after the other, each shown as soon as it is read; one still in iCloud is asked for, not waited for.
            for u in store.safetyCopies {
                let info = await Task.detached(priority: .userInitiated) { () -> CopyInfo in
                    guard Copies.isOnDevice(u) else { try? FileManager.default.startDownloadingUbiquitousItem(at: u); return .inCloud }
                    guard let raw = try? Data(contentsOf: u), let d = try? JSONDecoder.app.decode(FormCheckData.self, from: raw) else { return .unreadable }
                    return .holds(count(d.liveClips.count, "clip"))
                }.value
                if Task.isCancelled { return }
                holds[u] = info
            }
        }
        .confirmationDialog("Put everything back as it was in this copy?", isPresented: Binding(get: { restoreURL != nil }, set: { if !$0 { restoreURL = nil } }), titleVisibility: .visible) {
            Button("Put back") {
                guard let u = restoreURL else { return }
                if !Copies.isOnDevice(u) {
                    // Asked of iCloud again, and the rows are read again in a moment.
                    try? FileManager.default.startDownloadingUbiquitousItem(at: u)
                    holds[u] = .inCloud; note = "This copy is still coming from iCloud. Try again in a moment."
                    Task { try? await Task.sleep(nanoseconds: 3_000_000_000); again += 1 }
                    return
                }
                note = store.restore(from: u) ? "Put back. A copy of before was kept." : "It could not be put back."
            }
            Button("Cancel", role: .cancel) {}
        } message: { Text("A copy of how it is now is kept first, so this can be undone.") }
    }
}
