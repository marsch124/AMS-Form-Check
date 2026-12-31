import AppKit
import CoreGraphics

// App icon: a calm gold with a gentle light-to-deep fall, and ONE white hand-drawn symbol — an hourglass: a bar
// on top and below, two sides crossing in the middle, the sand's level above and its mound below. 24-point grid,
// one 1.9 stroke with round ends, no fill, opaque on iPhone (TestFlight refuses transparency). Hand-drawn,
// because Apple's licence does not allow SF Symbols in app icons.   Run from the repo:  swift Tools/make-icon.swift
let top = CGColor(red: 0xEC / 255.0, green: 0xA8 / 255.0, blue: 0x1C / 255.0, alpha: 1)
let bottom = CGColor(red: 0xCB / 255.0, green: 0x78 / 255.0, blue: 0x08 / 255.0, alpha: 1)
func symbol(_ ctx: CGContext) {
    func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: y) }
    let bars = CGMutablePath()
    bars.move(to: p(6.8, 4.6)); bars.addCurve(to: p(17.3, 4.6), control1: p(10.3, 4.4), control2: p(13.8, 4.4))
    bars.move(to: p(6.9, 19.4)); bars.addCurve(to: p(17.3, 19.4), control1: p(10.4, 19.6), control2: p(13.9, 19.6))
    ctx.addPath(bars)
    // The two sides, crossing a little off the middle, as if drawn by hand.
    let sides = CGMutablePath()
    sides.move(to: p(7.6, 4.9))
    sides.addCurve(to: p(11.9, 12.0), control1: p(7.7, 8.0), control2: p(9.2, 10.4))
    sides.addCurve(to: p(16.2, 19.2), control1: p(14.7, 13.7), control2: p(16.1, 16.2))
    sides.move(to: p(16.4, 4.9))
    sides.addCurve(to: p(12.1, 12.0), control1: p(16.3, 8.0), control2: p(14.8, 10.4))
    sides.addCurve(to: p(7.8, 19.2), control1: p(9.4, 13.7), control2: p(8.0, 16.1))
    ctx.addPath(sides)
    // The sand: its level above, its mound below.
    let sand = CGMutablePath()
    sand.move(to: p(9.7, 8.0)); sand.addCurve(to: p(14.3, 7.95), control1: p(11.2, 8.15), control2: p(12.8, 8.1))
    sand.move(to: p(10.0, 17.6)); sand.addCurve(to: p(14.0, 17.6), control1: p(11.2, 15.9), control2: p(12.8, 15.9))
    ctx.addPath(sand)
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
