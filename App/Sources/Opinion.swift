import SwiftUI
import FormCheckCore

// STUB — "Opinion": Claude looks at a few still pictures of the clip and says what it sees, in plain words.
// Only when he presses the button; with his own key (Settings); with a monthly limit.

/// The page that asks for and shows an opinion on one clip. `frames` hands over about eight still pictures
/// spread over the played part of the clip (each at most ~768 points on its longer side).
struct OpinionSheet: View {
    var clipID: String
    var frames: () async -> [CGImage]
    @Environment(\.dismiss) private var dismiss
    var body: some View { VStack { Text("Opinion"); Button("Done") { dismiss() } }.padding() }
}

/// The part of Settings for the opinion: the key, the monthly limit, and what was spent this month.
struct OpinionSettings: View {
    var body: some View { EmptyView() }
}
