import SwiftUI
import Combine
import FormCheckCore

@main
struct FormCheckApp: App {
    @StateObject private var store = Store()
    @StateObject private var nav = Nav()
    #if os(iOS)
    @UIApplicationDelegateAdaptor(LinkAppDelegate.self) private var link
    #else
    @NSApplicationDelegateAdaptor(LinkAppDelegate.self) private var link
    #endif

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(store).environmentObject(nav)
                .modifier(TestLook())
                // amsformcheck:// only brings the app to the front, on the page it is on.
                .onOpenURL { _ in }
                #if os(macOS)
                // The link comes to the window that is there; without this the Mac opens a second one.
                .handlesExternalEvents(preferring: ["*"], allowing: ["*"])
                .frame(minWidth: 480, minHeight: 640)
                #endif
        }
        #if os(macOS)
        .defaultSize(width: 1100, height: 800)
        // One window: the app keeps one place (which movement, which page with Save is open) for itself, so a
        // second window would only mirror the first — and an alert could show in the wrong one.
        .commands { CommandGroup(replacing: .newItem) { } }
        #endif
    }
}

/// `-look dark` / `-look light` force the look for pictures (simulators turn dark by themselves after sunset).
struct TestLook: ViewModifier {
    private static let forced: ColorScheme? = {
        let v = LaunchArg.value("-look")
        return v == "dark" ? .dark : v == "light" ? .light : nil
    }()
    func body(content: Content) -> some View { content.preferredColorScheme(TestLook.forced) }
}

/// "Not saved": a change that could not be kept. On the main window and on every page with Save — an alert on
/// the window behind never shows over an open sheet, so each sheet carries its own.
private struct NotSavedAlert: ViewModifier {
    let onSheet: Bool
    @EnvironmentObject private var store: Store
    func body(content: Content) -> some View {
        content.alert("Not saved", isPresented: Binding(get: { store.notSaved != nil && store.sheetsOpen == (onSheet ? 1 : 0) },
                                                         set: { if !$0 { store.notSaved = nil } })) {
            Button("OK", role: .cancel) {}
        } message: { Text(store.notSaved ?? "") }
        .onAppear { if onSheet { store.sheetsOpen += 1 } }
        .onDisappear { if onSheet { store.sheetsOpen = max(0, store.sheetsOpen - 1) } }
    }
}
extension View {
    func notSavedAlert(onSheet: Bool = true) -> some View { modifier(NotSavedAlert(onSheet: onSheet)) }
}

/// The value of a launch argument, written `-open detail` (simulators) or `-open:detail` (the Mac).
/// On the Mac a bare word after an argument is taken for a file to open, and the app then shows no window
/// at all — so Mac pictures use the joined form.
enum LaunchArg {
    static func value(_ name: String) -> String? {
        let a = ProcessInfo.processInfo.arguments
        if let joined = a.first(where: { $0.hasPrefix(name + ":") }) { return String(joined.dropFirst(name.count + 1)) }
        guard let i = a.firstIndex(of: name), i + 1 < a.count else { return nil }
        return a[i + 1]
    }
    static func has(_ name: String) -> Bool { ProcessInfo.processInfo.arguments.contains(name) }
}

