import SwiftUI
import FormCheckCore

// Drawing on a clip. `MarksLayer` lies exactly over the video picture and works in parts of its own size (0…1);
// `MarkTools` is the row of tools under it; how a mark is painted is in MarksPainter.swift; the rules (degrees, what
// is under the finger, moving, thinning) are in Core: MarkRules.

/// An angle takes two strokes. Between them its first leg waits here, so that Undo in `MarkTools` can take it back.
@MainActor @Observable final class MarksDraft {
    static let shared = MarksDraft()
    private(set) var owner: UUID?
    /// The first end and the corner.
    private(set) var leg: [MarkPoint] = []
    func start(_ p: [MarkPoint], owner: UUID) { leg = p; self.owner = owner }
    func leg(of id: UUID) -> [MarkPoint]? { owner == id && leg.count == 2 ? leg : nil }
    func clear(_ id: UUID? = nil) { if id == nil || id == owner { owner = nil; leg = [] } }
}

struct MarksLayer: View {
    @Binding var marks: [Mark]
    /// The tool in the hand. Nil = nothing is drawn, but a tap on a mark still picks it; touches anywhere else pass
    /// through to what lies below. (Only looking: the parent switches hit testing off.)
    var tool: MarkKind?
    var colour: Int = 0
    /// The mark that is picked (it shows handles and can be moved or removed); shared with `MarkTools`.
    @Binding var selected: String?

    /// What this finger is doing, decided where it came down.
    private enum Act {
        case draw
        case point(Mark, Int)
        case whole(Mark)
    }
    private struct Stroke {
        let id = UUID()
        var act: Act
        /// Where the finger came down (tells a new touch from the last one).
        var start: CGPoint
        var points: [MarkPoint]
        var far = false
        var held = false
    }
    @State private var me = UUID()
    @State private var stroke: Stroke?
    /// Where the finger last came to rest, and the half second that makes a freehand stroke straight.
    @State private var restSpot = CGPoint.zero
    @State private var restTimer: Task<Void, Never>?
    @GestureState private var touching = false

    private static let slop: CGFloat = 6
    private static let shortest: CGFloat = 14
    private static let handleReach: CGFloat = 14
    private static let strokeReach: CGFloat = 16
    private static let restRoom: CGFloat = 8

    private var leg: [MarkPoint]? { tool == .angle ? MarksDraft.shared.leg(of: me) : nil }

    var body: some View {
        GeometryReader { geo in
            let size = geo.size
            Canvas { context, canvas in
                let painter = MarksPainter(size: canvas)
                for m in marks { painter.draw(m, picked: m.id == selected, in: &context) }
                if let m = unfinished(size) { painter.draw(m, picked: false, in: &context) }
                if let leg, stroke?.far != true { painter.cornerWaits(leg, colour: colour, in: &context) }
            }
            .contentShape(reach(size))
            .highPriorityGesture(drag(size))
        }
        .accessibilityElement()
        .accessibilityLabel("Marks on the video")
        .accessibilityValue(count(marks.count, "mark"))
        .accessibilityIdentifier("marks-layer")
        .accessibilityHidden(tool == nil && marks.isEmpty)
        .onChange(of: tool) { _, new in
            forget()
            if new == nil { selected = nil }
        }
        // Another clip, Undo, or a change from another device: a half-drawn angle does not belong there.
        .onChange(of: marks.map(\.id)) { MarksDraft.shared.clear(me) }
        .onChange(of: touching) { _, now in if !now { dropIfCancelled() } }
        .onDisappear { forget() }
    }

    // MARK: The finger

    /// Where touches are taken: everywhere with a tool in the hand or a mark picked (a tap beside it lets it go),
    /// otherwise only close to the marks.
    private func reach(_ size: CGSize) -> Path {
        if tool != nil || selected != nil { return Path(CGRect(origin: .zero, size: size)) }
        var lines = Path()
        for m in marks {
            let p = MarkRules.points(m).map { CGPoint(x: $0.x * size.width, y: $0.y * size.height) }
            guard let first = p.first else { continue }
            if m.knownKind == .circle {
                let r = MarkRules.radius(MarkRules.points(m), aspect: aspect(size)) * size.height
                lines.addEllipse(in: CGRect(x: first.x - r, y: first.y - r, width: 2 * r, height: 2 * r))
            } else {
                lines.addLines(p)
            }
        }
        return lines.strokedPath(StrokeStyle(lineWidth: 2 * Self.strokeReach, lineCap: .round, lineJoin: .round))
    }

    private func drag(_ size: CGSize) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .updating($touching) { _, state, _ in state = true }
            .onChanged { v in
                guard size.width > 1, size.height > 1 else { return }
                if stroke == nil || stroke?.start != v.startLocation { begin(v.startLocation, size) }
                follow(v, size)
            }
            .onEnded { v in
                guard stroke != nil, size.width > 1, size.height > 1 else { return }
                follow(v, size, lifting: true)
                finish(v, size)
            }
    }

    private func part(_ p: CGPoint, _ size: CGSize) -> MarkPoint { MarkPoint(p.x / size.width, p.y / size.height).inside }
    private func aspect(_ size: CGSize) -> Double { size.width / size.height }

    private func begin(_ at: CGPoint, _ size: CGSize) {
        let p = part(at, size)
        var act = Act.draw
        if leg == nil, let m = marks.first(where: { $0.id == selected }) {
            if let i = MarkRules.handle(of: m, at: p, aspect: aspect(size), tolerance: Self.handleReach / size.height) {
                act = .point(m, i)
            } else if !MarkRules.hits([m], at: p, aspect: aspect(size), tolerance: Self.strokeReach / size.height).isEmpty {
                act = .whole(m)
            }
        }
        stroke = Stroke(act: act, start: at, points: [p])
        restSpot = at
        restTimer?.cancel()
    }

    private func follow(_ v: DragGesture.Value, _ size: CGSize, lifting: Bool = false) {
        guard var s = stroke else { return }
        if hypot(v.translation.width, v.translation.height) > Self.slop { s.far = true }
        guard s.far else { return }
        let p = part(v.location, size)
        let dx = v.translation.width / size.width, dy = v.translation.height / size.height
        switch s.act {
        case .point(let was, let i):
            let q = MarkRules.points(was)[i]
            replace(MarkRules.movedPoint(was, i, to: MarkPoint(q.x + dx, q.y + dy)))
        case .whole(let was):
            replace(MarkRules.moved(was, dx: dx, dy: dy))
        case .draw:
            if selected != nil { selected = nil }
            // Without a tool a drag draws nothing.
            guard tool != nil else { break }
            if tool == .free {
                if MarkRules.distance(p, s.points[s.points.count - 1], aspect: aspect(size)) * size.height >= 1.5 { s.points.append(p) }
                // Lifting the finger may shift it a little: that is no new movement.
                if !lifting, hypot(v.location.x - restSpot.x, v.location.y - restSpot.y) > Self.restRoom {
                    s.held = false
                    restSpot = v.location
                    waitForRest(s.id)
                }
            } else {
                s.points = [s.points[0], p]
            }
        }
        stroke = s
    }

    /// Held still for half a second = straight. It shows at once, before the finger lifts; moving on makes it free again.
    private func waitForRest(_ id: UUID) {
        restTimer?.cancel()
        restTimer = Task { @MainActor in
            try? await Task.sleep(for: .seconds(0.5))
            if !Task.isCancelled, stroke?.id == id { stroke?.held = true }
        }
    }

    private func finish(_ v: DragGesture.Value, _ size: CGSize) {
        restTimer?.cancel()
        guard let s = stroke else { return }
        stroke = nil
        let a = aspect(size), shortest = Self.shortest / size.height
        if let leg {
            // The second leg, by a drag or a tap. Too close to the corner: the angle goes on waiting.
            if let p = MarkRules.finished(.angle, leg + [part(v.location, size)], aspect: a, shortest: shortest) {
                MarksDraft.shared.clear(me)
                add(.angle, p)
            }
            return
        }
        guard s.far else {
            if case .point = s.act { return }
            selected = MarkRules.hits(marks, at: s.points[0], aspect: a, tolerance: Self.strokeReach / size.height).first
            return
        }
        guard case .draw = s.act, let tool else { return }
        if tool == .angle {
            if let p = MarkRules.finished(.line, s.points, aspect: a, shortest: shortest) { MarksDraft.shared.start(p, owner: me) }
        } else if let p = MarkRules.finished(tool, s.points, aspect: a, held: s.held, shortest: shortest) {
            add(tool, p)
        }
    }

    private func add(_ kind: MarkKind, _ p: [MarkPoint]) { marks.append(Mark(kind: kind, points: MarkRules.flat(p), colour: colour)) }

    private func replace(_ m: Mark) {
        guard let i = marks.firstIndex(where: { $0.id == m.id }), marks[i].points != m.points else { return }
        marks[i].points = m.points
    }

    /// The system took the touch away (a call, a scroll): no end is reported, so the stroke is dropped a moment later.
    private func dropIfCancelled() {
        guard let id = stroke?.id else { return }
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(0.1))
            if stroke?.id == id, !touching { restTimer?.cancel(); stroke = nil }
        }
    }

    private func forget() {
        restTimer?.cancel()
        stroke = nil
        MarksDraft.shared.clear(me)
    }

    /// The mark being drawn right now, or the angle that waits for its second leg.
    private func unfinished(_ size: CGSize) -> Mark? {
        var kind = tool ?? .line
        var p: [MarkPoint] = []
        if let s = stroke, s.far, case .draw = s.act { p = s.points }
        if let leg {
            p = p.last.map { leg + [$0] } ?? leg
        } else if kind == .angle {
            kind = .line
        } else if kind == .free, stroke?.held == true {
            p = MarkRules.finished(.free, p, aspect: aspect(size), held: true, shortest: Self.shortest / size.height) ?? p
        }
        return p.count > 1 ? Mark(id: "unfinished", kind: kind, points: MarkRules.flat(p), colour: colour) : nil
    }
}

/// The drawing tools under the video: the five kinds, the colours, Undo, Remove, Remove all, Hide.
struct MarkTools: View {
    @Binding var marks: [Mark]
    @Binding var tool: MarkKind?
    @Binding var colour: Int
    @Binding var hidden: Bool
    @Binding var selected: String?

    @State private var asking = false
    @Environment(\.colorScheme) private var scheme
    /// The widths on a wide screen; they grow with the person's text size.
    @ScaledMetric(relativeTo: .subheadline) private var kindWidth: CGFloat = 84
    @ScaledMetric(relativeTo: .subheadline) private var actWidth: CGFloat = 112

    private var picked: Mark? { marks.first { $0.id == selected } }
    private var angleWaits: Bool { !MarksDraft.shared.leg.isEmpty }

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: Theme.gap) {
                kinds(wide: true); dots
                undo.frame(width: actWidth); remove.frame(width: actWidth); removeAll.frame(width: actWidth); hide.frame(width: actWidth)
            }
            VStack(alignment: .leading, spacing: Theme.gap) {
                HStack(spacing: Theme.gap) { kinds(wide: true); dots }
                HStack(spacing: Theme.gap) {
                    undo.frame(width: actWidth); remove.frame(width: actWidth); removeAll.frame(width: actWidth); hide.frame(width: actWidth)
                }
            }
            VStack(spacing: Theme.gap) {
                kinds(wide: false)
                HStack(spacing: Theme.gap) { dots; Spacer(minLength: 0); hide.frame(maxWidth: 112) }
                HStack(spacing: Theme.gap) { undo; remove; removeAll }
            }
            .frame(maxWidth: 480)
        }
    }

    // MARK: The five kinds

    private func kinds(wide: Bool) -> some View {
        HStack(spacing: Theme.gap) {
            ForEach(MarkKind.allCases) { k in
                kindButton(k, wide: wide).frame(width: wide ? kindWidth : nil)
            }
        }
    }

    private func kindButton(_ k: MarkKind, wide: Bool) -> some View {
        let on = tool == k
        let arrange = wide ? AnyLayout(HStackLayout(spacing: 5)) : AnyLayout(VStackLayout(spacing: 1))
        return Button {
            tool = on ? nil : k
            if !on { hidden = false }
        } label: {
            arrange {
                Image(systemName: k.symbol).font(.system(size: 20, weight: .semibold)).frame(height: 24)
                Text(k.title).font((wide ? Font.subheadline : .footnote).weight(.semibold)).lineLimit(1).minimumScaleFactor(0.8)
            }
            .foregroundStyle(on ? Color.white : Theme.ink(Theme.marks, scheme))
            .frame(maxWidth: .infinity, minHeight: wide ? 36 : 46)
            .background(on ? Theme.marks : Theme.wash(Theme.marks, scheme), in: RoundedRectangle(cornerRadius: Theme.corner, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: Theme.corner, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(k.title)
        .accessibilityAddTraits(on ? .isSelected : [])
        .accessibilityIdentifier("mark-tool-\(k.rawValue)")
    }

    // MARK: The colours

    private var dots: some View {
        // With a mark picked, the ring shows that mark's colour.
        let now = min(max(picked?.colour ?? colour, 0), MarkPaint.all.count - 1)
        return HStack(spacing: Theme.gap) {
            ForEach(MarkPaint.all.indices, id: \.self) { i in
                Button { choose(i) } label: {
                    Circle().fill(Theme.mark(i))
                        .overlay(Circle().strokeBorder(Color.primary.opacity(0.3), lineWidth: 1))
                        .padding(4)
                        .overlay(Circle().strokeBorder(Color.primary, lineWidth: i == now ? 2 : 0))
                        .frame(width: 28, height: 28)
                        .frame(height: 36)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(MarkPaint.all[i].name)
                .accessibilityAddTraits(i == now ? .isSelected : [])
                .accessibilityIdentifier("mark-colour-\(i)")
            }
        }
    }

    private func choose(_ i: Int) {
        colour = i
        if let at = marks.firstIndex(where: { $0.id == selected }), marks[at].colour != i { marks[at].colour = i }
    }

    // MARK: Undo, Remove, Remove all, Hide

    private var undo: some View {
        action("Undo", "arrow.uturn.backward", id: "mark-undo", on: !hidden && (angleWaits || !marks.isEmpty)) {
            // A half-drawn angle is the newest thing on the picture, so it goes first.
            if angleWaits { MarksDraft.shared.clear(); return }
            guard let last = marks.last else { return }
            if selected == last.id { selected = nil }
            marks.removeLast()
        }
    }

    private var remove: some View {
        action("Remove", "trash", id: "mark-remove", on: !hidden && picked != nil) {
            guard let id = selected else { return }
            selected = nil
            marks.removeAll { $0.id == id }
        }
    }

    private var removeAll: some View {
        action("Remove all", "eraser", id: "mark-remove-all", on: !hidden && !marks.isEmpty) { asking = true }
            .confirmationDialog("Remove all marks from this clip?", isPresented: $asking, titleVisibility: .visible) {
                Button("Remove all", role: .destructive) {
                    selected = nil
                    MarksDraft.shared.clear()
                    marks.removeAll()
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("They cannot be brought back.")
            }
    }

    private var hide: some View {
        action(hidden ? "Show" : "Hide", hidden ? "eye" : "eye.slash", id: "mark-hide", on: true) {
            // Nothing can be drawn on hidden marks: the tool goes down with them.
            if !hidden { tool = nil; selected = nil }
            hidden.toggle()
        }
    }

    private func action(_ title: String, _ symbol: String, id: String, on: Bool, _ act: @escaping () -> Void) -> some View {
        Button(action: act) {
            HStack(spacing: 5) {
                Image(systemName: symbol).font(.system(size: 17, weight: .semibold))
                Text(title).font(.subheadline.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.8)
            }
            .padding(.horizontal, 6)
        }
        .buttonStyle(TintButtonStyle(colour: Theme.marks, height: 36))
        .disabled(!on)
        .opacity(on ? 1 : 0.4)
        .accessibilityLabel(title)
        .accessibilityIdentifier(id)
    }
}
