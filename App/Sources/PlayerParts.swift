import SwiftUI
import AVFoundation
import FormCheckCore

// The pieces both video pages are made of: the picture, the bar, the buttons, the stick figure, the waiting page.

// MARK: The picture

#if os(iOS)
/// The moving picture itself. Never SwiftUI's `VideoPlayer`.
struct PlayerSurface: UIViewRepresentable {
    var player: AVPlayer
    final class Surface: UIView {
        override static var layerClass: AnyClass { AVPlayerLayer.self }
        var shown: AVPlayerLayer { layer as! AVPlayerLayer }
    }
    func makeUIView(context: Context) -> Surface {
        let v = Surface()
        v.isUserInteractionEnabled = false
        v.backgroundColor = .clear
        v.shown.videoGravity = .resizeAspect
        v.shown.player = player
        return v
    }
    func updateUIView(_ v: Surface, context: Context) { if v.shown.player !== player { v.shown.player = player } }
    static func dismantleUIView(_ v: Surface, coordinator: ()) { v.shown.player = nil }
}
#else
/// The moving picture itself. Never SwiftUI's `VideoPlayer`: it ends the app on the Mac.
struct PlayerSurface: NSViewRepresentable {
    var player: AVPlayer
    final class Surface: NSView {
        let shown = AVPlayerLayer()
        init() {
            super.init(frame: .zero)
            layer = shown
            wantsLayer = true
        }
        required init?(coder: NSCoder) { nil }
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
    }
    func makeNSView(context: Context) -> Surface {
        let v = Surface()
        v.shown.videoGravity = .resizeAspect
        v.shown.player = player
        return v
    }
    func updateNSView(_ v: Surface, context: Context) { if v.shown.player !== player { v.shown.player = player } }
    static func dismantleNSView(_ v: Surface, coordinator: ()) { v.shown.player = nil }
}
#endif

enum PlayerFit {
    /// The largest size of a picture's shape inside a space.
    static func size(_ shape: CGSize, in space: CGSize) -> CGSize {
        guard shape.width > 0, shape.height > 0, space.width > 0, space.height > 0 else { return .zero }
        let k = min(space.width / shape.width, space.height / shape.height)
        return CGSize(width: shape.width * k, height: shape.height * k)
    }
}

// MARK: The stick figure

/// The stick figure over a video: looked for whenever the video stands still, and up to eight times a second
/// while it runs. Laid exactly over the picture by its parent.
struct PlayerFigure: View {
    var clip: Clip
    var player: ClipPlayer
    @State private var pose: Pose?
    @State private var nobody = false

    var body: some View {
        if clip.sample.isEmpty {
            SkeletonLayer(pose: pose)
                .overlay(alignment: .bottom) {
                    if nobody {
                        Text("Nobody found in this picture")
                            .font(.footnote.weight(.semibold)).foregroundStyle(.white)
                            .padding(.horizontal, 8).padding(.vertical, 4)
                            .background(.black.opacity(0.6), in: Capsule())
                            .padding(6)
                    }
                }
                .allowsHitTesting(false)
                .task(id: clip.id) { await watch() }
        } else {
            Drawn(name: clip.sample, clock: player.clock).allowsHitTesting(false)
        }
    }

    /// An invented clip: the figure is known, nothing is looked for.
    private struct Drawn: View {
        var name: String
        @ObservedObject var clock: PlayerClock
        var body: some View { SkeletonLayer(pose: SampleVideo.pose(name, at: clock.time)) }
    }

    private func watch() async {
        pose = nil; nobody = false
        var seen = -1
        var lag = 0.0
        while !Task.isCancelled {
            let running = player.playing
            let at = player.clock.time
            let picture = player.picture(at: at)
            if player.isReady, running || picture != seen {
                let begun = Date()
                // While it runs, look a little ahead: by the time the figure is found, that picture is on show.
                let ahead = running ? min(at + lag * player.rate, player.range.end) : at
                var found: Pose?
                let image = await player.image(at: ahead)
                if let image { found = await PoseFinder.find(in: image) }
                if Task.isCancelled { return }
                lag = min(Date().timeIntervalSince(begun), 0.5)
                seen = running ? -1 : picture
                // The video went on to another picture meanwhile: the next round looks again.
                if running == player.playing, running || player.picture(at: player.clock.time) == picture {
                    pose = found
                    nobody = !running && image != nil && found == nil
                }
            }
            try? await Task.sleep(for: .milliseconds(running ? max(20, 125 - Int(lag * 1000)) : 60))
        }
    }
}

// MARK: The bar

/// The time and the bar to move through the video, with a small flag at the moment two clips are lined up at.
struct PlayerBar: View {
    @ObservedObject var clock: PlayerClock
    var from: Double
    var to: Double
    var moment: Double?
    /// The part that is played, shown while it is being set.
    var cut: (start: Double, end: Double)?
    var colour: Color
    var id: String
    var words: (Double) -> String
    var move: (Double) -> Void
    @Environment(\.colorScheme) private var scheme

    private func part(_ t: Double) -> CGFloat { to > from ? CGFloat(min(max((t - from) / (to - from), 0), 1)) : 0 }

    var body: some View {
        HStack(spacing: 8) {
            Text(words(clock.time)).font(.subheadline.weight(.semibold).monospacedDigit())
                .lineLimit(1).fixedSize().frame(minWidth: 58, alignment: .leading)
                .accessibilityIdentifier(id + "-time")
            GeometryReader { geo in
                let knob: CGFloat = 20
                let w = max(geo.size.width - knob, 1)
                let mid = geo.size.height / 2
                let x = { (t: Double) -> CGFloat in knob / 2 + w * part(t) }
                ZStack(alignment: .topLeading) {
                    Capsule().fill(Theme.wash(colour, scheme)).frame(width: w + knob, height: 6).position(x: geo.size.width / 2, y: mid)
                    if let cut {
                        Capsule().fill(colour.opacity(0.55)).frame(width: max(x(cut.end) - x(cut.start), 3), height: 12)
                            .position(x: (x(cut.start) + x(cut.end)) / 2, y: mid)
                    } else {
                        Capsule().fill(colour).frame(width: max(x(clock.time), 6), height: 6).position(x: max(x(clock.time), 6) / 2, y: mid)
                    }
                    if let moment, moment >= from, moment <= to {
                        Image(systemName: "flag.fill").font(.system(size: 13, weight: .bold)).foregroundStyle(Theme.ink(colour, scheme))
                            // The pole of the flag stands on the moment.
                            .position(x: x(moment) + 5, y: 5)
                    }
                    Circle().fill(colour).overlay(Circle().strokeBorder(.white, lineWidth: 2)).frame(width: knob, height: knob)
                        .position(x: x(clock.time), y: mid)
                }
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 0).onChanged { g in
                    move(from + Double(min(max((g.location.x - knob / 2) / w, 0), 1)) * (to - from))
                })
            }
            .frame(height: 34)
            .accessibilityElement()
            .accessibilityLabel("Place in the video")
            .accessibilityValue(words(clock.time))
            .accessibilityAdjustableAction { way in
                let hop = (to - from) / 20
                move(min(max(clock.time + (way == .increment ? hop : -hop), from), to))
            }
            .accessibilityIdentifier(id)
        }
    }
}

// MARK: Buttons

/// A small button: a symbol with its word under it. On = full colour, off = washed in the colour.
struct PlayerTile: View {
    var title: String
    var symbol: String
    var colour: Color
    var on = false
    /// The symbol's own colour when it says something by itself (the yellow star).
    var symbolColour: Color?
    var id: String
    var action: () -> Void
    var body: some View {
        Button(action: action) { PlayerTileFace(title: title, symbol: symbol, colour: colour, on: on, symbolColour: symbolColour) }
            .buttonStyle(.plain)
            .accessibilityLabel(title)
            .accessibilityAddTraits(on ? .isSelected : [])
            .accessibilityIdentifier(id)
    }
}

struct PlayerTileFace: View {
    var title: String
    var symbol: String
    var colour: Color
    var on = false
    var symbolColour: Color?
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        VStack(spacing: 1) {
            Image(systemName: symbol).font(.system(size: 20, weight: .semibold)).frame(height: 24)
                .foregroundStyle(symbolColour ?? (on ? .white : Theme.ink(colour, scheme)))
            Text(title).font(.footnote.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.9)
                .foregroundStyle(on ? .white : Theme.ink(colour, scheme))
        }
        .padding(.horizontal, 3).padding(.vertical, 2)
        .frame(maxWidth: .infinity, minHeight: 44)
        .background(on ? colour : Theme.wash(colour, scheme), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
    }
}

/// Step back, Play, Step on. With a keyboard: the arrows and the space bar.
struct PlayerTransport: View {
    var playing: Bool
    var colour: Color
    /// "clip" or "beside": the start of the names for the screen tests.
    var name: String
    /// Keys only while this page is the one on top.
    var keys: Bool
    var step: (Int) -> Void
    var toggle: () -> Void
    var body: some View {
        HStack(spacing: Theme.gap) {
            PlayerTile(title: "Step back", symbol: "backward.frame.fill", colour: colour, id: name + "-step-back") { step(-1) }
                .keyboardShortcut(keys ? KeyboardShortcut(.leftArrow, modifiers: []) : nil)
                .buttonRepeatBehavior(.enabled)
            PlayerTile(title: playing ? "Pause" : "Play", symbol: playing ? "pause.fill" : "play.fill", colour: colour, on: true, id: name + "-play", action: toggle)
                .keyboardShortcut(keys ? KeyboardShortcut(.space, modifiers: []) : nil)
            PlayerTile(title: "Step on", symbol: "forward.frame.fill", colour: colour, id: name + "-step-forward") { step(1) }
                .keyboardShortcut(keys ? KeyboardShortcut(.rightArrow, modifiers: []) : nil)
                .buttonRepeatBehavior(.enabled)
        }
    }
}

/// The four speeds.
struct PlayerSpeeds: View {
    @Binding var rate: Double
    var colour: Color
    var name: String
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        HStack(spacing: Theme.gap) {
            Text("Speed").font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink(colour, scheme)).fixedSize()
            ForEach(Words.speeds, id: \.rate) { s in
                let on = rate == s.rate
                Button { rate = s.rate } label: {
                    Text(s.word).font(.headline).foregroundStyle(on ? .white : Theme.ink(colour, scheme))
                        .frame(maxWidth: .infinity, minHeight: 32)
                        .background(on ? colour : Theme.wash(colour, scheme), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(s.rate == 1 ? "Real speed" : "Speed \(s.word)")
                .accessibilityAddTraits(on ? .isSelected : [])
                .accessibilityIdentifier("\(name)-speed-\(s.rate == 1 ? "1" : "\(s.rate)")")
            }
        }
    }
}

// MARK: Waiting, or no video

/// What stands in the video's place while there is none.
struct PlayerStateView: View {
    var state: ClipPlayer.State
    var colour: Color
    var again: () -> Void
    var remove: () -> Void
    @State private var asking = false

    var body: some View {
        VStack(spacing: 10) {
            switch state {
            case .ready: EmptyView()
            case .loading(let part):
                if let part {
                    ProgressView(value: min(max(part, 0), 1)).tint(colour).frame(maxWidth: 200)
                    say("Fetching the video from iCloud: \(Int(min(max(part, 0), 1) * 100)) %")
                } else {
                    ProgressView().controlSize(.large).tint(.white)
                    say("Opening the video…")
                }
            case .missing:
                sign("video.slash.fill")
                say("This video is not on this device (yet). It comes through iCloud Photos.")
                button("Try again", "arrow.clockwise", "player-again", again)
                Button { asking = true } label: {
                    Text("Take it off the list").font(.subheadline).underline().foregroundStyle(.white.opacity(0.85))
                        .padding(.horizontal, 12).frame(minHeight: 40).contentShape(Rectangle())
                }
                .buttonStyle(.plain).accessibilityIdentifier("player-remove")
                .confirmationDialog("Take this clip off the list?", isPresented: $asking, titleVisibility: .visible) {
                    Button("Take it off the list", role: .destructive, action: remove)
                    Button("Cancel", role: .cancel) {}
                } message: { Text("Its lines and notes go on all your devices. The video in Photos stays.") }
            case .noAccess:
                sign("lock.fill")
                #if os(iOS)
                say("Form Check may not see your videos. Open Settings, tap Photos, and choose Full Access.")
                button("Open Settings", "gear", "player-settings") {
                    if let u = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(u) }
                }
                #else
                say("Form Check may not see your videos. Open System Settings, Privacy & Security, Photos, and allow Form Check.")
                #endif
                button("Try again", "arrow.clockwise", "player-again", again)
            case .failed(let text):
                sign("exclamationmark.triangle.fill")
                say(text)
                button("Try again", "arrow.clockwise", "player-again", again)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .environment(\.colorScheme, .dark)
        .screenID("player-state")
    }
    private func sign(_ symbol: String) -> some View {
        Image(systemName: symbol).font(.system(size: 30, weight: .semibold)).foregroundStyle(.white).accessibilityHidden(true)
    }
    private func say(_ text: String) -> some View {
        Text(text).font(.subheadline).foregroundStyle(.white).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
    }
    private func button(_ title: String, _ symbol: String, _ id: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label { Text(title) } icon: { Image(systemName: symbol).font(.system(size: 20, weight: .semibold)) }
                .font(.subheadline.weight(.semibold)).foregroundStyle(.white)
                .padding(.horizontal, 12).frame(minHeight: 40)
                .background(colour, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain).accessibilityIdentifier(id)
    }
}

// MARK: The page

/// The video as large as the screen allows, the controls below it. On a low, wide screen (an iPhone on its
/// side) the controls stand beside it. Only the controls scroll, so drawing on the video never moves the page.
struct PlayerPage<Video: View, Controls: View>: View {
    @ViewBuilder var video: Video
    @ViewBuilder var controls: Controls
    @State private var tall: CGFloat = 330

    var body: some View {
        GeometryReader { geo in
            let low = geo.size.height < 520 && geo.size.width > geo.size.height
            let layout = low ? AnyLayout(HStackLayout(spacing: Theme.gap)) : AnyLayout(VStackLayout(spacing: Theme.gap))
            let room = max(geo.size.height - Theme.edge, 0)
            layout {
                video
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Color(hex: "101114"), in: RoundedRectangle(cornerRadius: Theme.corner, style: .continuous))
                    .clipShape(RoundedRectangle(cornerRadius: Theme.corner, style: .continuous))
                ScrollView {
                    VStack(spacing: Theme.gap) { controls }
                        .frame(maxWidth: 640)
                        .frame(maxWidth: .infinity)
                        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { tall = $0 }
                }
                .scrollBounceBehavior(.basedOnSize)
                .frame(width: low ? min(360, geo.size.width * 0.5) : nil)
                // Large text: the video keeps at least two fifths of the page, the controls scroll.
                .frame(height: low ? room : min(tall, room * 0.6))
            }
            .padding(.horizontal, Theme.edge).padding(.vertical, Theme.edge / 2)
        }
        .background(Theme.page)
    }
}
