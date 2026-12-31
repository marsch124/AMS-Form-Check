import AppKit
import CoreGraphics

// App icon: a calm indigo with a gentle light-to-deep fall, and ONE white hand-drawn symbol — a picture of a
// video (a frame with round corners) with an angle drawn on it: two lines from one corner and the small arc
// between them. That is what Form Check does to a clip. 24-point grid, one 1.9 stroke with round ends, no fill,
// opaque on iPhone (TestFlight refuses transparency). Hand-drawn, because Apple's licence does not allow
// SF Symbols in app icons.   Run from the repo:  swift Tools/make-icon.swift
let top = CGColor(red: 0x5E / 255.0, green: 0x63 / 255.0, blue: 0xD6 / 255.0, alpha: 1)
let bottom = CGColor(red: 0x3F / 255.0, green: 0x43 / 255.0, blue: 0xAE / 255.0, alpha: 1)
func symbol(_ ctx: CGContext) {
    func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: y) }
    // The frame of the video: four sides with round corners, not quite ruler-straight.
    let frame = CGMutablePath()
    frame.move(to: p(6.6, 4.7))
    frame.addCurve(to: p(17.5, 4.8), control1: p(10.2, 4.5), control2: p(13.9, 4.6))
    frame.addCurve(to: p(20.2, 7.5), control1: p(19.2, 4.8), control2: p(20.2, 5.8))
    frame.addCurve(to: p(20.1, 16.6), control1: p(20.4, 10.5), control2: p(20.3, 13.6))
    frame.addCurve(to: p(17.4, 19.3), control1: p(20.1, 18.3), control2: p(19.1, 19.3))
    frame.addCurve(to: p(6.5, 19.2), control1: p(13.8, 19.5), control2: p(10.1, 19.4))
    frame.addCurve(to: p(3.8, 16.5), control1: p(4.8, 19.2), control2: p(3.8, 18.2))
    frame.addCurve(to: p(3.9, 7.4), control1: p(3.6, 13.5), control2: p(3.7, 10.4))
    frame.addCurve(to: p(6.6, 4.7), control1: p(3.9, 5.7), control2: p(4.9, 4.7))
    ctx.addPath(frame)
    // The angle drawn on it: one line along the ground, one leaning up, and the arc between them.
    let mark = CGMutablePath()
    mark.move(to: p(16.6, 15.7)); mark.addCurve(to: p(7.6, 15.6), control1: p(13.6, 15.8), control2: p(10.6, 15.75))
    mark.addCurve(to: p(13.4, 8.2), control1: p(9.5, 13.1), control2: p(11.4, 10.7))
    mark.move(to: p(11.6, 15.5)); mark.addCurve(to: p(10.2, 12.5), control1: p(11.6, 14.3), control2: p(11.1, 13.3))
    ctx.addPath(mark)
    ctx.setLineWidth(1.9); ctx.strokePath()
}
/// `tile`: the part of the canvas the coloured tile fills (1 = edge to edge, for iPhone; the Mac tile is smaller and rounded).
func draw(size: Int, tile: CGFloat, rounded: Bool, alpha: Bool) -> CGImage {
    let cs = CGColorSpace(name: CGColorSpace.sRGB)!
    let info = alpha ? CGImageAlphaInfo.premultipliedLast.rawValue : CGImageAlphaInfo.noneSkipLast.rawValue
    let ctx = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0, space: cs, bitmapInfo: info)!
    let side = CGFloat(size) * tile, inset = (CGFloat(size) - side) / 2
    let rect = CGRect(x: inset, y: inset, width: side, height: side)
    ctx.saveGState()
    if rounded { ctx.addPath(CGPath(roundedRect: rect, cornerWidth: side * 0.2237, cornerHeight: side * 0.2237, transform: nil)); ctx.clip() } else { ctx.clip(to: rect) }
    let g = CGGradient(colorsSpace: cs, colors: [top, bottom] as CFArray, locations: [0, 1])!
    ctx.drawLinearGradient(g, start: CGPoint(x: 0, y: rect.maxY), end: CGPoint(x: 0, y: rect.minY), options: [])
    ctx.restoreGState()
    let share: CGFloat = 0.78, s = side * share / 24, off = inset + (side - 24 * s) / 2
    ctx.translateBy(x: off, y: CGFloat(size) - off)   // flip so the 24 grid reads top-down like an SVG
    ctx.scaleBy(x: s, y: -s)
    ctx.setStrokeColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
    ctx.setLineCap(.round); ctx.setLineJoin(.round)
    symbol(ctx)
    return ctx.makeImage()!
}
let dir = URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent("App/Resources/Assets.xcassets/AppIcon.appiconset")
try! FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
func write(_ img: CGImage, _ name: String) { try! NSBitmapImageRep(cgImage: img).representation(using: .png, properties: [:])!.write(to: dir.appendingPathComponent(name)) }
write(draw(size: 1024, tile: 1, rounded: false, alpha: false), "icon-1024.png")
for (name, px) in [("mac-16", 16), ("mac-16@2x", 32), ("mac-32", 32), ("mac-32@2x", 64), ("mac-128", 128), ("mac-128@2x", 256), ("mac-256", 256), ("mac-256@2x", 512), ("mac-512", 512), ("mac-512@2x", 1024)] {
    write(draw(size: px, tile: 0.805, rounded: true, alpha: true), name + ".png")
}
print("wrote icons to", dir.path)
