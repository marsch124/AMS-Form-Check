import SwiftUI
import AVFoundation
import Vision
import FormCheckCore

/// The body's outline from the start of last time's clip, laid over the live picture: when he stands inside it, the
/// iPhone stands where it stood then. Worked out on this device.
@MainActor
final class LastOutline: ObservableObject {
    struct Drawn {
        var day: String
        /// Around the body, in parts of the picture (0,0 = top left). Nil = nobody was found; then the picture itself is shown, faint.
        var line: Path?
        var picture: CGImage
        /// Width ÷ height.
        var shape: CGFloat
        var tall: Bool { shape < 1 }
    }
    @Published private(set) var drawn: Drawn?
    private var opened = false

    func open(_ data: FormCheckData, movement: String, person: String) async {
        guard !opened else { return }
        opened = true
        // Last time: the newest own film of this movement; one that stands in Photos on this device or in iCloud.
        guard let clip = ClipRules.clips(in: data, person: person, movement: movement).first(where: { !$0.isModel && !$0.isGuest }) else { return }
        guard case .asset(let asset) = await Library.shared.video(for: clip) else { return }
        let maker = AVAssetImageGenerator(asset: asset)
        maker.appliesPreferredTrackTransform = true
        maker.maximumSize = CGSize(width: 960, height: 960)
        let at = clip.sport(in: data) == .golf ? Swing.stills(of: clip)[0] : Trim.range(of: clip).start
        guard let image = try? await maker.image(at: CMTime(seconds: at, preferredTimescale: 600)).image else { return }
        let sample = clip.sample
        let line = await Task.detached(priority: .userInitiated) {
            (sample.isEmpty ? OutlineFinder.body(in: image) : SampleVideo.shadow(sample, at: at)).flatMap(OutlineFinder.line)
        }.value
        if Task.isCancelled { return }
        drawn = Drawn(day: Words.day(clip.takenAt), line: line, picture: image, shape: CGFloat(image.width) / CGFloat(max(image.height, 1)))
    }
}

private extension Clip {
    func sport(in data: FormCheckData) -> Sport { data.movement(movementID)?.knownSport ?? .other }
}

enum OutlineFinder {
    /// White where a body is, black elsewhere; nil when this device cannot tell.
    static func body(in image: CGImage) -> CGImage? {
        let ask = VNGeneratePersonSegmentationRequest()
        ask.qualityLevel = .accurate
        ask.outputPixelFormat = kCVPixelFormatType_OneComponent8
        guard (try? VNImageRequestHandler(cgImage: image, options: [:]).perform([ask])) != nil, let mask = ask.results?.first?.pixelBuffer else { return nil }
        let picture = CIImage(cvPixelBuffer: mask)
        return CIContext().createCGImage(picture, from: picture.extent)
    }

    /// The line around the largest white patch, in parts of the picture; nil when there is none worth showing.
    static func line(around mask: CGImage) -> Path? {
        let ask = VNDetectContoursRequest()
        ask.detectsDarkOnLight = false
        ask.contrastAdjustment = 1
        ask.maximumImageDimension = 512
        guard (try? VNImageRequestHandler(cgImage: mask, options: [:]).perform([ask])) != nil, let found = ask.results?.first else { return nil }
        func size(_ c: VNContour) -> CGFloat { let b = c.normalizedPath.boundingBox; return b.width * b.height }
        guard let largest = found.topLevelContours.max(by: { size($0) < size($1) }), size(largest) > 0.004 else { return nil }
        let smooth = (try? largest.polygonApproximation(epsilon: 0.002)) ?? largest
        // Vision counts upwards from the bottom.
        return Path(smooth.normalizedPath).applying(CGAffineTransform(a: 1, b: 0, c: 0, d: -1, tx: 0, ty: 1))
    }
}

/// Draws it over the live picture, in the very place the picture itself takes in its frame.
struct OutlineLayer: View {
    var drawn: LastOutline.Drawn
    /// The front camera shows a mirror picture; the film is not one.
    var mirrored: Bool
    var body: some View {
        GeometryReader { geo in
            let s = PlayerFit.size(CGSize(width: drawn.shape * 1000, height: 1000), in: geo.size)
            Group {
                if let line = drawn.line {
                    let path = line.applying(CGAffineTransform(scaleX: s.width, y: s.height))
                    ZStack {
                        path.stroke(.black.opacity(0.5), style: StrokeStyle(lineWidth: 5, lineCap: .round, lineJoin: .round))
                        path.stroke(.white.opacity(0.9), style: StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round, dash: [9, 7]))
                    }
                } else {
                    Image(decorative: drawn.picture, scale: 1).resizable().opacity(0.35)
                }
            }
            .frame(width: s.width, height: s.height)
            .scaleEffect(x: mirrored ? -1 : 1)
            .frame(width: geo.size.width, height: geo.size.height)
        }
        .allowsHitTesting(false).accessibilityHidden(true)
    }
}
