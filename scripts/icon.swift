// Draws the app icon. Regenerate Resources/AppIcon.icns with: swift scripts/icon.swift
import AppKit

func render(_ px: Int) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8, samplesPerPixel: 4,
                               hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    NSGraphicsContext.current!.cgContext.scaleBy(x: CGFloat(px) / 1024, y: CGFloat(px) / 1024)

    // macOS icon grid: 824pt body inset 100pt, with a soft drop shadow
    let squircle = NSBezierPath(roundedRect: NSRect(x: 100, y: 100, width: 824, height: 824), xRadius: 185, yRadius: 185)
    NSGraphicsContext.saveGraphicsState()
    let shadow = NSShadow()
    shadow.shadowColor = .black.withAlphaComponent(0.35)
    shadow.shadowOffset = NSSize(width: 0, height: -12)
    shadow.shadowBlurRadius = 24
    shadow.set()
    NSColor.black.setFill()
    squircle.fill()
    NSGraphicsContext.restoreGraphicsState()
    NSGradient(starting: NSColor(srgbRed: 1, green: 0.58, blue: 0.13, alpha: 1),
               ending: NSColor(srgbRed: 0.94, green: 0.29, blue: 0.11, alpha: 1))!.draw(in: squircle, angle: -90)

    // The gesture itself: the pointer picks a slice and the slice pops out of the ring
    let ink = NSColor(srgbRed: 0.16, green: 0.06, blue: 0.20, alpha: 1)
    let cream = NSColor(srgbRed: 1, green: 0.95, blue: 0.86, alpha: 1)
    let centre = CGPoint(x: 524, y: 500) // nudged away from the popped slice so the whole mark looks centred
    func point(_ radius: CGFloat, _ degrees: CGFloat, from c: CGPoint) -> CGPoint {
        CGPoint(x: c.x + radius * cos(degrees * .pi / 180), y: c.y + radius * sin(degrees * .pi / 180))
    }
    // The stroke rounds the corners
    func paint(_ path: NSBezierPath, _ color: NSColor) {
        path.lineJoinStyle = .round
        path.lineWidth = 24
        color.set()
        path.fill()
        path.stroke()
    }
    func arc(_ c: CGPoint, from start: CGFloat, to end: CGFloat) -> NSBezierPath {
        let path = NSBezierPath()
        path.appendArc(withCenter: c, radius: 300, startAngle: start, endAngle: end)
        path.appendArc(withCenter: c, radius: 178, startAngle: end, endAngle: start, clockwise: true)
        path.close()
        return path
    }
    paint(arc(centre, from: 135 + 30, to: 135 - 30 + 360), ink)
    paint(arc(point(50, 135, from: centre), from: 135 - 22, to: 135 + 22), cream)

    let tip = point(128, 135, from: centre)
    let pointer = NSBezierPath()
    pointer.move(to: tip)
    pointer.line(to: point(250, -45 - 24, from: tip))
    pointer.line(to: point(175, -45, from: tip))
    pointer.line(to: point(250, -45 + 24, from: tip))
    pointer.close()
    paint(pointer, cream)
    return rep.representation(using: .png, properties: [:])!
}

let set = FileManager.default.temporaryDirectory.appendingPathComponent("AppIcon.iconset")
try? FileManager.default.removeItem(at: set)
try FileManager.default.createDirectory(at: set, withIntermediateDirectories: true)
for size in [16, 32, 128, 256, 512] {
    try render(size).write(to: set.appendingPathComponent("icon_\(size)x\(size).png"))
    try render(size * 2).write(to: set.appendingPathComponent("icon_\(size)x\(size)@2x.png"))
}
try render(512).write(to: URL(fileURLWithPath: "docs/icon.png"))
let tool = Process()
tool.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
tool.arguments = ["-c", "icns", set.path, "-o", "Resources/AppIcon.icns"]
try tool.run()
tool.waitUntilExit()
exit(tool.terminationStatus)
