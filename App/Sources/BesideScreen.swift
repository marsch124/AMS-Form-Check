import SwiftUI
import FormCheckCore

// STUB — two clips of one movement together: side by side or one on top of the other, on one shared clock.
struct BesideScreen: View {
    var id: String
    /// The clip beside it; nil = `ClipRules.partner`.
    var partner: String?
    var body: some View { Text("Beside \(id)") }
}
