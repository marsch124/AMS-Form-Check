import SwiftUI
import FormCheckCore

/// Paints marks into a Canvas that lies exactly over the picture. Each stroke has a thin dark edge under it, so it reads
/// on bright and on dark video; a picked mark has a white edge and round handles.
struct MarksPainter {
    let size: CGSize
    /// 1 on an iPhone; grows gently on a large picture, shrinks a little on a small one.
    private var scale: CGFloat { min(max((min(size.width, size.height) / 390).squareRoot(), 0.7), 1.6) }
    private var width: CGFloat { 3 * scale }
    private var aspect: Double { size.height > 0 ? size.width / size.height : 1 }

    private func at(_ p: MarkPoint) -> CGPoint { CGPoint(x: p.x * size.width, y: p.y * size.height) }

    func draw(_ m: Mark, picked: Bool, in context: inout GraphicsContext) {
        let parts = MarkRules.points(m)
        let p = parts.map(at)
        guard p.count > 1, size.width > 1, size.height > 1 else { return }
        let paint = Theme.mark(m.colour)
        var path = Path()
        switch m.knownKind {
        case .line:
            path.move(to: p[0]); path.addLine(to: p[1])
        case .arrow:
            path.move(to: p[0]); path.addLine(to: p[1])
            addHead(&path, from: p[0], to: p[1])
        case .circle:
            let r = MarkRules.radius(parts, aspect: aspect) * size.height
            path.addEllipse(in: CGRect(x: p[0].x - r, y: p[0].y - r, width: 2 * r, height: 2 * r))
        case .free:
            addSmooth(&path, p)
        case .angle:
            path.move(to: p[0]); path.addLine(to: p[1])
            if p.count > 2 { path.addLine(to: p[2]); addArc(&path, p) }
        }
        stroke(path, paint, picked: picked, in: &context)
        if m.knownKind == .angle, p.count > 2, let d = MarkRules.degrees(parts, aspect: aspect) {
            label(MarkRules.degreesText(d), near: p, paint, in: &context)
        }
        if picked { for h in MarkRules.handles(m) { handle(at(h), paint, in: &context) } }
    }

    /// The first leg of an angle that waits for its second: an open ring at the corner and what to do next.
    func cornerWaits(_ leg: [MarkPoint], colour: Int, in context: inout GraphicsContext) {
        guard leg.count == 2 else { return }
        let c = at(leg[1]), r = 9 * scale
        let ring = Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r))
        stroke(ring, Theme.mark(colour), picked: false, in: &context)
        let words = context.resolve(Text("Now tap the other end").font(font).foregroundStyle(.black))
        let box = words.measure(in: size)
        let below = c.y + r + box.height + 14 < size.height
        tag(words, box, at: CGPoint(x: c.x, y: below ? c.y + r + 8 + box.height / 2 : c.y - r - 8 - box.height / 2), Theme.mark(colour), in: &context)
    }

    // MARK: Pieces

    private func stroke(_ path: Path, _ paint: Color, picked: Bool, in context: inout GraphicsContext) {
        func style(_ w: CGFloat) -> StrokeStyle { StrokeStyle(lineWidth: w, lineCap: .round, lineJoin: .round) }
        if picked { context.stroke(path, with: .color(.white), style: style(width + 5)) }
        context.stroke(path, with: .color(.black.opacity(picked ? 0.8 : 0.55)), style: style(width + 2))
        context.stroke(path, with: .color(paint), style: style(width))
    }

    private func addHead(_ path: inout Path, from a: CGPoint, to b: CGPoint) {
        let long = hypot(b.x - a.x, b.y - a.y)
        guard long > 0 else { return }
        let back = atan2(a.y - b.y, a.x - b.x), head = min(16 * scale, long * 0.5)
        for side in [-CGFloat.pi / 6, CGFloat.pi / 6] {
            path.move(to: b)
            path.addLine(to: CGPoint(x: b.x + cos(back + side) * head, y: b.y + sin(back + side) * head))
        }
    }

    /// Through the middle of every two points, bent by the point between them.
    private func addSmooth(_ path: inout Path, _ p: [CGPoint]) {
        path.move(to: p[0])
        if p.count > 2 {
            for i in 1..<(p.count - 1) {
                path.addQuadCurve(to: CGPoint(x: (p[i].x + p[i + 1].x) / 2, y: (p[i].y + p[i + 1].y) / 2), control: p[i])
            }
        }
        path.addLine(to: p[p.count - 1])
    }

    private func addArc(_ path: inout Path, _ p: [CGPoint]) {
        let one = hypot(p[0].x - p[1].x, p[0].y - p[1].y), two = hypot(p[2].x - p[1].x, p[2].y - p[1].y)
        let r = min(22 * scale, min(one, two) * 0.5)
        guard r > 2 else { return }
        let from = atan2(p[0].y - p[1].y, p[0].x - p[1].x)
        var turn = atan2(p[2].y - p[1].y, p[2].x - p[1].x) - from
        if turn > .pi { turn -= 2 * .pi } else if turn < -.pi { turn += 2 * .pi }
        path.move(to: CGPoint(x: p[1].x + cos(from) * r, y: p[1].y + sin(from) * r))
        path.addRelativeArc(center: p[1], radius: r, startAngle: .radians(from), delta: .radians(turn))
    }

    private var font: Font {
        #if os(macOS)
        (scale > 1.25 ? Font.title3 : .body).weight(.bold).monospacedDigit()
        #else
        (scale > 1.25 ? Font.headline : .footnote).weight(.bold).monospacedDigit()
        #endif
    }

    /// The degrees sit outside the corner, where no leg runs; at the picture's edge they go inside the angle.
    private func label(_ text: String, near p: [CGPoint], _ paint: Color, in context: inout GraphicsContext) {
        let words = context.resolve(Text(text).font(font).foregroundStyle(.black))
        let box = words.measure(in: size)
        let one = atan2(p[0].y - p[1].y, p[0].x - p[1].x), two = atan2(p[2].y - p[1].y, p[2].x - p[1].x)
        var turn = two - one
        if turn > .pi { turn -= 2 * .pi } else if turn < -.pi { turn += 2 * .pi }
        let middle = one + turn / 2
        let out = 10 * scale + hypot(box.width, box.height) / 2 + 4
        let outside = CGPoint(x: p[1].x - cos(middle) * out, y: p[1].y - sin(middle) * out)
        let room = CGRect(origin: .zero, size: size).insetBy(dx: box.width / 2 + 6, dy: box.height / 2 + 4)
        let inside = CGPoint(x: p[1].x + cos(middle) * (out + 22 * scale), y: p[1].y + sin(middle) * (out + 22 * scale))
        tag(words, box, at: room.contains(outside) ? outside : inside, paint, in: &context)
    }

    /// Black words on the mark's own colour, kept inside the picture.
    private func tag(_ words: GraphicsContext.ResolvedText, _ box: CGSize, at c: CGPoint, _ paint: Color, in context: inout GraphicsContext) {
        let w = box.width + 10, h = box.height + 4
        let x = min(max(c.x, w / 2 + 1), max(size.width - w / 2 - 1, w / 2 + 1))
        let y = min(max(c.y, h / 2 + 1), max(size.height - h / 2 - 1, h / 2 + 1))
        let shape = Path(roundedRect: CGRect(x: x - w / 2, y: y - h / 2, width: w, height: h), cornerRadius: 6)
        context.fill(shape, with: .color(paint))
        context.stroke(shape, with: .color(.black.opacity(0.55)), lineWidth: 1)
        context.draw(words, at: CGPoint(x: x, y: y), anchor: .center)
    }

    private func handle(_ c: CGPoint, _ paint: Color, in context: inout GraphicsContext) {
        let r: CGFloat = 8
        let dot = Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r))
        context.stroke(dot, with: .color(.black.opacity(0.7)), lineWidth: 5)
        context.fill(dot, with: .color(.white))
        context.stroke(dot, with: .color(paint), lineWidth: 3)
    }
}
