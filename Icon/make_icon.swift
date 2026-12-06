// Renders the app icon: dark rounded tile with two concentric usage rings.
import AppKit
let out = CommandLine.arguments[1]
func render(_ px: Int) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let s = CGFloat(px) / 1024
    let tile = NSRect(x: 100*s, y: 100*s, width: 824*s, height: 824*s)
    let path = NSBezierPath(roundedRect: tile, xRadius: 185*s, yRadius: 185*s)
    NSGradient(colors: [NSColor(red: 0.16, green: 0.17, blue: 0.21, alpha: 1), NSColor(red: 0.07, green: 0.07, blue: 0.09, alpha: 1)])!
        .draw(in: path, angle: -90)
    let c = NSPoint(x: 512*s, y: 512*s)
    func ring(_ r: CGFloat, _ w: CGFloat, _ frac: CGFloat, _ col: NSColor) {
        let track = NSBezierPath(); track.appendArc(withCenter: c, radius: r*s, startAngle: 0, endAngle: 360)
        track.lineWidth = w*s; NSColor(white: 1, alpha: 0.10).setStroke(); track.stroke()
        let arc = NSBezierPath(); arc.appendArc(withCenter: c, radius: r*s, startAngle: 90, endAngle: 90 - 360*frac, clockwise: true)
        arc.lineWidth = w*s; arc.lineCapStyle = .round; col.setStroke(); arc.stroke()
    }
    ring(300, 64, 0.72, NSColor(red: 0.851, green: 0.467, blue: 0.341, alpha: 1)) // Claude orange
    ring(205, 64, 0.45, NSColor(red: 0.063, green: 0.639, blue: 0.498, alpha: 1)) // Codex green
    let dot = NSBezierPath(ovalIn: NSRect(x: c.x - 52*s, y: c.y - 52*s, width: 104*s, height: 104*s))
    NSColor(white: 0.95, alpha: 1).setFill(); dot.fill()
    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}
let set = out + "/AppIcon.iconset"
try? FileManager.default.createDirectory(atPath: set, withIntermediateDirectories: true)
for b in [16, 32, 128, 256, 512] {
    try! render(b).write(to: URL(fileURLWithPath: "\(set)/icon_\(b)x\(b).png"))
    try! render(b*2).write(to: URL(fileURLWithPath: "\(set)/icon_\(b)x\(b)@2x.png"))
}
