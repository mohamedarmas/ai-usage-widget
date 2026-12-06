// Renders the Meterly app icon (AppIcon.iconset) and menu-bar template icon.
// Design: an "m" made of three usage meters (based on the Figma concept "Meterly D").
// Usage: swift Icon/make_icon.swift <outdir>
import AppKit
let out = CommandLine.arguments[1]
let orange = NSColor(red: 0.851, green: 0.467, blue: 0.341, alpha: 1)
let green = NSColor(red: 0.063, green: 0.639, blue: 0.498, alpha: 1)

/// Draws the "m" in a 1024-unit coordinate space scaled by `s`.
func drawM(_ s: CGFloat, template: Bool) {
    let w: CGFloat = 118 * s
    let xs: [CGFloat] = [318, 512, 706].map { $0 * s }
    let bottom: CGFloat = 300 * s, top: CGFloat = 610 * s
    let r = (xs[1] - xs[0]) / 2
    // Track: the m outline.
    let m = NSBezierPath()
    m.move(to: NSPoint(x: xs[0], y: bottom)); m.line(to: NSPoint(x: xs[0], y: top))
    m.appendArc(withCenter: NSPoint(x: xs[0] + r, y: top), radius: r, startAngle: 180, endAngle: 0, clockwise: true)
    m.line(to: NSPoint(x: xs[1], y: bottom)); m.move(to: NSPoint(x: xs[1], y: top))
    m.appendArc(withCenter: NSPoint(x: xs[1] + r, y: top), radius: r, startAngle: 180, endAngle: 0, clockwise: true)
    m.line(to: NSPoint(x: xs[2], y: bottom))
    m.lineWidth = w; m.lineCapStyle = .round; m.lineJoinStyle = .round
    (template ? NSColor.black.withAlphaComponent(0.35) : NSColor(white: 1, alpha: 0.22)).setStroke(); m.stroke()
    // Meter fills.
    func bar(_ x: CGFloat, _ h: CGFloat, _ c: NSColor) {
        let p = NSBezierPath(roundedRect: NSRect(x: x - w/2, y: bottom - w/2, width: w, height: h * s + w), xRadius: w/2, yRadius: w/2)
        c.setFill(); p.fill()
    }
    bar(xs[0], 230, template ? .black : orange)
    bar(xs[1], 420, template ? .black : NSColor(white: 0.97, alpha: 1))
    bar(xs[2], 150, template ? .black : green)
}

func png(_ px: Int, _ draw: (CGFloat) -> Void) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
                               isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    draw(CGFloat(px) / 1024)
    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

func appIcon(_ s: CGFloat) {
    let tile = NSBezierPath(roundedRect: NSRect(x: 100*s, y: 100*s, width: 824*s, height: 824*s), xRadius: 185*s, yRadius: 185*s)
    NSGradient(colors: [NSColor(red: 0.17, green: 0.17, blue: 0.19, alpha: 1), NSColor(red: 0.09, green: 0.09, blue: 0.10, alpha: 1)])!.draw(in: tile, angle: -90)
    drawM(s, template: false)
}

let set = out + "/AppIcon.iconset"
try? FileManager.default.createDirectory(atPath: set, withIntermediateDirectories: true)
for b in [16, 32, 128, 256, 512] {
    try! png(b, appIcon).write(to: URL(fileURLWithPath: "\(set)/icon_\(b)x\(b).png"))
    try! png(b * 2, appIcon).write(to: URL(fileURLWithPath: "\(set)/icon_\(b)x\(b)@2x.png"))
}
// Menu-bar template icons (18pt @1x/@2x); the m is enlarged to fill the canvas.
for (name, px) in [("MenuIcon.png", 18), ("MenuIcon@2x.png", 36)] {
    let d = png(px) { s in
        let k = s * 1.4
        NSGraphicsContext.current!.cgContext.translateBy(x: -(512 * k - 512 * s), y: -(470 * k - 512 * s))
        drawM(k, template: true)
    }
    try! d.write(to: URL(fileURLWithPath: "\(out)/\(name)"))
}
