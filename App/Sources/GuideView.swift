import SwiftUI
import FormCheckCore

/// "How it works": one card per part with a few one-sentence lines, then "Signs in this app".
/// The words are in FormCheckCore's `Guide`; the pictures are made by Tools/guide-pictures.py (day and night).
struct GuideView: View {
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        Page {
            Text("The app in a minute. Tap a picture to see it bigger.")
                .font(.subheadline).foregroundStyle(.secondary).padding(.horizontal, 4)
                .accessibilityIdentifier("guide-screen")
            ForEach(Guide.parts) { part in
                let colour = Color(hex: part.hex)
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 8) {
                        IconBadge(symbol: part.symbol, colour: colour, size: 36)
                        PartHeading(text: part.title, colour: colour)
                    }
                    GuidePicture(part: part, colour: colour)
                    ForEach(Array(part.lines.enumerated()), id: \.offset) { i, line in
                        HStack(alignment: .firstTextBaseline, spacing: 6) {
                            if GuidePicture.marks(part.id).contains(where: { $0.n == i + 1 }) { GuideNumber(n: i + 1, colour: colour) }
                            else { Circle().fill(Theme.ink(colour, scheme)).frame(width: 5, height: 5).offset(y: -2).frame(width: 20).accessibilityHidden(true) }
                            Text(line).font(.subheadline).fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Theme.wash(colour, scheme), in: RoundedRectangle(cornerRadius: Theme.corner, style: .continuous))
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("guide-part-\(part.id)")
            }
            PartHeading(text: "Signs in this app", colour: Theme.storage).padding(.top, 6).padding(.leading, 4)
            VStack(spacing: 0) {
                ForEach(Guide.signs) { sign in
                    HStack(spacing: 10) {
                        IconBadge(symbol: sign.symbol, colour: Color(hex: sign.hex), size: 32)
                        VStack(alignment: .leading, spacing: 0) {
                            Text(sign.name).font(.subheadline.weight(.semibold))
                            Text(sign.meaning).font(.subheadline).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(.vertical, 6).padding(.horizontal, Theme.inner)
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("guide-sign-\(sign.id)")
                    if sign.id != Guide.signs.last?.id { Divider().padding(.leading, 50) }
                }
            }
            .background(Theme.cardBack, in: RoundedRectangle(cornerRadius: Theme.corner, style: .continuous))
            .screenID("guide-signs")
        }
        .navigationTitle("How it works")
        .inlineTitle()
    }
}

/// A numbered circle: on the picture, and in front of the line it belongs to.
struct GuideNumber: View {
    var n: Int
    var colour: Color
    var body: some View {
        Text("\(n)").font(.system(size: 12, weight: .bold)).foregroundStyle(.white)
            .frame(width: 20, height: 20).background(colour, in: Circle()).overlay { Circle().strokeBorder(.white, lineWidth: 1.5) }
            .accessibilityHidden(true)
    }
}

/// One picture of the real screen with invented clips, and where its numbers sit (as a share of its size).
struct GuidePicture: View {
    var part: Guide.Part
    var colour: Color
    @State private var big = false
    struct Mark { var n: Int; var x: Double; var y: Double }

    static func marks(_ id: String) -> [Mark] {
        switch id {
        case "home": [Mark(n: 1, x: 0.04, y: 0.096), Mark(n: 2, x: 0.93, y: 0.205), Mark(n: 3, x: 0.5, y: 0.269), Mark(n: 4, x: 0.54, y: 0.917)]
        case "film": [Mark(n: 1, x: 0.05, y: 0.837), Mark(n: 2, x: 0.37, y: 0.837), Mark(n: 3, x: 0.7, y: 0.371)]
        case "clip": [Mark(n: 1, x: 0.19, y: 0.80), Mark(n: 2, x: 0.62, y: 0.86), Mark(n: 3, x: 0.05, y: 0.929), Mark(n: 4, x: 0.29, y: 0.929), Mark(n: 5, x: 0.81, y: 0.86)]
        case "marks": [Mark(n: 1, x: 0.05, y: 0.737), Mark(n: 2, x: 0.65, y: 0.313), Mark(n: 3, x: 0.62, y: 0.737), Mark(n: 4, x: 0.72, y: 0.81)]
        case "figure": [Mark(n: 1, x: 0.22, y: 0.863)]
        case "beside": [Mark(n: 1, x: 0.18, y: 0.929), Mark(n: 2, x: 0.05, y: 0.786), Mark(n: 3, x: 0.75, y: 0.613), Mark(n: 4, x: 0.61, y: 0.857)]
        case "together": [Mark(n: 1, x: 0.05, y: 0.588), Mark(n: 2, x: 0.95, y: 0.173)]
        case "opinion": [Mark(n: 2, x: 0.05, y: 0.76)]
        default: []
        }
    }
    private var name: String { "guide-" + part.id }

    var body: some View {
        Button { big = true } label: { picture.frame(maxHeight: 300) }
            .buttonStyle(.plain).frame(maxWidth: .infinity)
            .accessibilityLabel("Picture: \(part.title)").accessibilityHint("Shows it bigger").accessibilityIdentifier("guide-picture-\(part.id)")
            .sheet(isPresented: $big) {
                VStack(spacing: Theme.gap) {
                    HStack { Text(part.title).font(.headline); Spacer(); Button("Done") { big = false }.keyboardShortcut(.cancelAction).fontWeight(.semibold) }
                    picture.frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                .padding(12).background(Theme.page)
                #if os(macOS)
                .frame(width: 560, height: 720)
                #endif
            }
    }
    private var picture: some View {
        Image(name).resizable().scaledToFit()
            .overlay { GeometryReader { g in
                ForEach(Self.marks(part.id), id: \.n) { m in GuideNumber(n: m.n, colour: colour).position(x: g.size.width * m.x, y: g.size.height * m.y) }
            } }
            .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
            .overlay { RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(.secondary.opacity(0.35), lineWidth: 1) }
    }
}

/// "What's new": every version, newest first.
struct WhatsNewView: View {
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        Page {
            ForEach(ChangeLog.entries) { entry in
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 8) {
                        IconBadge(symbol: "sparkles", colour: Theme.storage, size: 36)
                        VStack(alignment: .leading, spacing: 0) {
                            Text("Version \(entry.version)").font(.headline)
                            Text(entry.date).font(.footnote).foregroundStyle(.secondary)
                        }
                    }
                    // One colour for all three: green, orange and blue mean parts of the app.
                    group("New", entry.new, Theme.storage)
                    group("Changed", entry.changed, Theme.storage)
                    group("Fixed", entry.fixed, Theme.storage)
                }
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Theme.cardBack, in: RoundedRectangle(cornerRadius: Theme.corner, style: .continuous))
                .accessibilityIdentifier("whatsnew-\(entry.version)")
            }
        }
        .screenID("whatsnew-screen")
        .navigationTitle("What's new")
        .inlineTitle()
    }

    @ViewBuilder private func group(_ title: String, _ items: [String], _ colour: Color) -> some View {
        if !items.isEmpty {
            PartHeading(text: title, colour: colour).padding(.top, 4)
            ForEach(Array(items.enumerated()), id: \.offset) { _, text in
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Circle().fill(Theme.ink(colour, scheme)).frame(width: 5, height: 5).offset(y: -2).accessibilityHidden(true)
                    Text(text).font(.subheadline).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }
}
