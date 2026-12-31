import SwiftUI
import FormCheckCore

// STUB — the marks drawn on a clip. The layer is laid exactly over the video picture by its parent, so it
// works in parts of its own size: a mark's x and y run from 0 to 1.
struct MarksLayer: View {
    @Binding var marks: [Mark]
    /// The tool in the hand; nil = only looking (touches pass through to what lies below).
    var tool: MarkKind?
    var colour: Int = 0
    /// The mark that is picked (it shows handles and can be moved or removed); shared with `MarkTools`.
    @Binding var selected: String?
    var body: some View { Color.clear }
}

/// STUB — the row of drawing tools under the video: the five kinds, the colour, Undo, Remove all, Hide.
struct MarkTools: View {
    @Binding var marks: [Mark]
    @Binding var tool: MarkKind?
    @Binding var colour: Int
    @Binding var hidden: Bool
    @Binding var selected: String?
    var body: some View { EmptyView() }
}
