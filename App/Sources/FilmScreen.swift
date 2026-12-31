import SwiftUI
import FormCheckCore

// STUB — filming a new clip: countdown, a few seconds in slow motion, stops by itself, saved to Photos,
// a new Clip saved to the store, then the page closes and the clip opens (`nav.open(.clip(id))`).
struct FilmScreen: View {
    var movementID: String
    var personID: String
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        VStack { Text("Film"); Button("Cancel") { dismiss() } }.padding()
    }
}

/// STUB — "Bring in": a menu button with "From Photos" and "From a file". Each video that comes in becomes a
/// new Clip of this movement and person; when exactly one came in, it opens.
struct BringInButton: View {
    var movementID: String
    var personID: String
    /// A model clip (a professional or a coach) is brought in the same way but marked `isModel`.
    var asModel = false
    var body: some View { Button("Bring in") {} }
}
