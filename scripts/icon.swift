// Draws the app icon. Regenerate Resources/AppIcon.icns with: swift scripts/icon.swift
import AppKit

func render(_ px: Int) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8, samplesPerPixel: 4,
                               hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let ctx = NSGraphicsContext.current!.cgContext
    ctx.scaleBy(x: CGFloat(px) / 1024, y: CGFloat(px) / 1024)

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
    NSGradient(starting: NSColor(srgbRed: 0.12, green: 0.24, blue: 0.29, alpha: 1),
               ending: NSColor(srgbRed: 0.04, green: 0.09, blue: 0.13, alpha: 1))!.draw(in: squircle, angle: -90)

    // Eight slices of a wheel, the north-east one lit and pushed out like a compass bearing
    let centre = CGPoint(x: 512, y: 512)
    for i in 0..<8 {
        let lit = i == 1
        let mid = 90 - CGFloat(i) * 45
        let out: CGFloat = lit ? 26 : 0
        let c = CGPoint(x: centre.x + out * cos(mid * .pi / 180), y: centre.y + out * sin(mid * .pi / 180))
        let slice = NSBezierPath()
        // A wider angle inside keeps the gap between slices the same width all the way along
        slice.appendArc(withCenter: c, radius: 300, startAngle: mid - 20.2, endAngle: mid + 20.2)
        slice.appendArc(withCenter: c, radius: 142, startAngle: mid + 17.4, endAngle: mid - 17.4, clockwise: true)
        slice.close()
        slice.lineJoinStyle = .round
        slice.lineWidth = 14
        let color = lit ? NSColor(srgbRed: 1, green: 0.70, blue: 0.25, alpha: 1) : NSColor(white: 1, alpha: 0.90 - CGFloat((i + 6) % 8) * 0.075)
        color.setFill(); color.setStroke()
        // Fill and stroke as one shape so the translucent edge does not double up
        ctx.beginTransparencyLayer(auxiliaryInfo: nil)
        ctx.setBlendMode(.copy)
        slice.fill(); slice.stroke()
        ctx.endTransparencyLayer()
    }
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
