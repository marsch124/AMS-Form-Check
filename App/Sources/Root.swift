import SwiftUI
import Combine
import FormCheckCore

/// Every page behind the first one.
enum Route: Hashable {
    case movement(String)
    case clip(String)
    /// A clip beside another one; nil = the app picks last time (or the model clip).
    case beside(String, String?)
    case settings, guide, whatsNew, copies, people, movements, offered, together
    /// The four stills of a swing.
    case stills(String)
}

/// Every page with Cancel and Save (or Done). One at a time, over whatever page is showing.
enum Sheet: Identifiable, Equatable {
    /// Film a new clip of this movement.
    case film(String)
    case clipInfo(String)
    case editMovement(String?)
    case editPerson(String?)
    var id: String { "\(self)" }
}

/// Where the app is: who is picked, the pages on top of the first screen, the page with Save that is open.
@MainActor
final class Nav: ObservableObject {
    @Published var path: [Route] = []
    @Published var sheet: Sheet?
    /// The movement shown beside the list (iPad and Mac).
    @Published var selected: String?
    /// The window is wide enough for the list and a movement side by side (set by the first screen).
    @Published var wide = false
    /// Whose clips are shown. Kept on this device.
    @Published var personID: String { didSet { if !Store.isDemo && !Store.isUITesting { UserDefaults.standard.set(personID, forKey: "personID") } } }

    init() {
        personID = (Store.isDemo || Store.isUITesting) ? "p_1" : (UserDefaults.standard.string(forKey: "personID") ?? "p_1")
    }
    func open(_ r: Route) { path.append(r) }
    /// Shows a movement: beside the list on a wide screen, on its own page otherwise.
    func show(movement id: String) {
        selected = id
        if wide { path = [] } else if path.last != .movement(id) { path = [.movement(id)] }
    }
    func back() { if !path.isEmpty { path.removeLast() } }
    func home() { path = [] }
    /// The picked person, or the first one when the picked one is gone.
    func person(in data: FormCheckData) -> Person? { data.person(personID) ?? data.livePersons.first }
}

struct RootView: View {
    @EnvironmentObject private var store: Store
    @EnvironmentObject private var nav: Nav
    @Environment(\.scenePhase) private var phase
    @State private var opened = false
    private let link = TogetherLink.shared

    var body: some View {
        GeometryReader { geo in
            // The whole window's height, also while a keyboard covers part of it. A large iPhone on its side is wide but low.
            let height = geo.size.height + geo.safeAreaInsets.top + geo.safeAreaInsets.bottom
            let wide = geo.size.width >= 760 && height >= 520
            HStack(spacing: 0) {
                if wide {
                    NavigationStack { HomeScreen().navigationDestination(for: Route.self) { _ in EmptyView() } }
                        .frame(width: 330)
                    Divider()
                }
                NavigationStack(path: $nav.path) {
                    Group {
                        if wide {
                            if let id = nav.selected ?? store.all.liveMovements.first?.id { MovementScreen(id: id) } else { Color.clear }
                        } else { HomeScreen() }
                    }
                    .navigationDestination(for: Route.self) { route in
                        switch route {
                        case .movement(let id): MovementScreen(id: id).inlineTitle()
                        case .clip(let id): ClipScreen(id: id).inlineTitle()
                        case .beside(let id, let partner): BesideScreen(id: id, partner: partner).inlineTitle()
                        case .settings: SettingsScreen()
                        case .guide: GuideView()
                        case .whatsNew: WhatsNewView()
                        case .copies: SafetyCopiesScreen()
                        case .people: PeopleScreen()
                        case .movements: MovementsScreen()
                        case .offered: OfferedScreen()
                        case .together: TogetherScreen()
                        case .stills(let id): StillsScreen(id: id).inlineTitle()
                        }
                    }
                }
            }
            .onAppear { nav.wide = wide }
            .onChange(of: wide) { _, new in
                nav.wide = new
                // A movement page that was pushed on a narrow window sits beside the list on a wide one.
                if new, case .movement(let id)? = nav.path.first { nav.selected = id; nav.path.removeFirst() }
            }
        }
        .tint(Theme.people)
        .notSavedAlert(onSheet: false)
        .sheet(item: $nav.sheet) { sheet in
            Group {
                switch sheet {
                case .film(let movement): FilmScreen(movementID: movement, personID: nav.person(in: store.all)?.id ?? "p_1")
                case .clipInfo(let id): ClipInfoSheet(id: id)
                case .editMovement(let id): MovementSheet(id: id)
                case .editPerson(let id): PersonSheet(id: id)
                }
            }
            .environmentObject(store).environmentObject(nav)
            .modifier(TestLook())
        }
        .onReceive(NotificationCenter.default.publisher(for: .togetherInvitation)) { _ in join() }
        .onChange(of: store.waitingToShare) { _, waits in if !waits, link.role != .none { link.sync() } }
        .onAppear { link.attach(store); link.cameToFront(); join(); store.firstScreenShown(); DispatchQueue.main.async { openForPictures() }; betterNames() }
        .onChange(of: store.hasReadSharedFile) { _, read in if read { betterNames(); link.cameToFront() } }
        .onChange(of: phase) { _, new in
            if new == .active { store.cameToFront(); betterNames(); link.cameToFront() }
            else {
                store.flush()
                if new == .background { store.wentToBack(); link.wentToBack() }
            }
        }
    }

    /// An invitation was opened: take it, show what came of it, and show the clips of whoever uses this device
    /// (the one who is invited is the second name on the list, unless they already picked somebody).
    private func join() {
        guard let invitation = Invitations.take() else { return }
        nav.sheet = nil
        nav.path = [.settings, .together]
        Task {
            await link.accept(invitation)
            if link.role == .member, UserDefaults.standard.string(forKey: "personID") == nil, let second = store.all.livePersons.dropFirst().first { nav.personID = second.id }
        }
    }

    /// A clip filmed before Photos had given its video an iCloud name holds a name only this device knows.
    /// Each time the app comes to the front, such clips are asked again; with the iCloud name the other devices
    /// can play them too. Only once the shared file has been read: before that this device may hold an old list.
    private func betterNames() {
        guard !store.isTestRun, store.hasReadSharedFile else { return }
        let waiting = store.data.liveClips.filter { $0.cloudID.hasPrefix("local:") }
        guard !waiting.isEmpty else { return }
        Task {
            for clip in waiting {
                if let name = await Library.shared.betterID(for: clip), name != clip.cloudID {
                    store.setCloudName(clip.id, name)
                }
            }
        }
    }

    /// `-open movement|clip|beside|ontop|settings|guide|whatsnew|copies|people|movements|offered` opens on that page and
    /// `-sheet info|movement|person|film` opens that page with Save (pictures and screen tests).
    private func openForPictures() {
        guard !opened else { return }
        opened = true
        guard store.isTestRun else { return }
        if let who = LaunchArg.value("-person") { nav.personID = who }
        let first = "mv_driver", clip = "c_d1"
        switch LaunchArg.value("-open") {
        case "movement": nav.show(movement: first)
        case "clip": nav.selected = first; nav.path = (nav.wide ? [] : [.movement(first)]) + [.clip(clip)]
        case "beside", "ontop": nav.selected = first; nav.path = (nav.wide ? [] : [.movement(first)]) + [.clip(clip), .beside(clip, nil)]
        case "settings": nav.path = [.settings]
        case "guide": nav.path = [.settings, .guide]
        case "whatsnew": nav.path = [.settings, .whatsNew]
        case "copies": nav.path = [.settings, .copies]
        case "people": nav.path = [.settings, .people]
        case "movements": nav.path = [.settings, .movements]
        case "offered": nav.path = [.offered]
        case "together", "togetheron": nav.path = [.settings, .together]
        case "stills": nav.selected = first; nav.path = (nav.wide ? [] : [.movement(first)]) + [.clip(clip), .stills(clip)]
        case "guest": nav.personID = "p_2"; nav.selected = first; nav.path = (nav.wide ? [] : [.movement(first)]) + [.clip("c_g1")]
        default: break
        }
        switch LaunchArg.value("-sheet") {
        case "info": nav.sheet = .clipInfo(clip)
        case "movement": nav.sheet = .editMovement(first)
        case "person": nav.sheet = .editPerson("p_1")
        case "film": nav.sheet = .film(first)
        default: break
        }
    }
}
