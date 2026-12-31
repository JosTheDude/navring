// Draws the picture behind the disk image's window. Regenerate Resources/disk-image/background.tiff with: swift scripts/disk-image.swift
// If an icon has to move, change scripts/disk-image.py to match.
import AppKit

let size = NSSize(width: 660, height: 440)
let cream = NSColor(srgbRed: 1, green: 0.95, blue: 0.86, alpha: 1)
let ink = NSColor(srgbRed: 0.16, green: 0.06, blue: 0.20, alpha: 1)

func render(_ scale: Int) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width) * scale, pixelsHigh: Int(size.height) * scale, bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    rep.size = size
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let context = NSGraphicsContext.current!.cgContext
    // Measured from the top, like the icon positions in Finder
    context.translateBy(x: 0, y: size.height)
    context.scaleBy(x: 1, y: -1)
    NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: true)

    cream.setFill()
    NSRect(origin: .zero, size: size).fill()

    // Ordered dithering: a dot is drawn where the shade is above the threshold for its place in the grid
    let bayer: [[CGFloat]] = [[0, 8, 2, 10], [12, 4, 14, 6], [3, 11, 1, 9], [15, 7, 13, 5]]
    func dither(_ area: NSRect, dot: CGFloat, _ color: NSColor, shade: (CGPoint) -> CGFloat) {
        color.setFill()
        for row in 0..<Int(area.height / dot) {
            for column in 0..<Int(area.width / dot) {
                let square = NSRect(x: area.minX + CGFloat(column) * dot, y: area.minY + CGFloat(row) * dot, width: dot, height: dot)
                if shade(CGPoint(x: square.midX, y: square.midY)) > (bayer[row % 4][column % 4] + 0.5) / 16 { square.fill() }
            }
        }
    }
    let orange = NSColor(srgbRed: 1, green: 0.58, blue: 0.13, alpha: 1)
    // A glow in two corners, clear of the words
    dither(NSRect(origin: .zero, size: size), dot: 4, orange.withAlphaComponent(0.55)) { p in
        max(1 - hypot(p.x - size.width, p.y) / 140, 1 - hypot(p.x, p.y - size.height) / 100) * 0.9
    }
    // The arrow between the two icons, getting more solid toward Applications
    dither(NSRect(x: 278, y: 176, width: 104, height: 68), dot: 4, NSColor(srgbRed: 0.94, green: 0.35, blue: 0.11, alpha: 1)) { p in
        let head = p.x > 346 && abs(p.y - 210) < 382 - p.x
        let shaft = p.x <= 346 && abs(p.y - 210) < 12
        return head || shaft ? 0.15 + (p.x - 278) / 80 : 0
    }

    func write(_ text: String, _ font: NSFont, _ color: NSColor, y: CGFloat) {
        let style = NSMutableParagraphStyle()
        style.alignment = .center
        (text as NSString).draw(in: NSRect(x: 0, y: y, width: size.width, height: 60),
                                withAttributes: [.font: font, .foregroundColor: color, .paragraphStyle: style])
    }
    write("Drag Navring into Applications", .systemFont(ofSize: 28, weight: .bold), ink, y: 40)
    write("If macOS blocks it the first time", .systemFont(ofSize: 14, weight: .semibold), ink, y: 344)
    write("Open System Settings → Privacy & Security, scroll down, and choose Open Anyway.", .systemFont(ofSize: 13), ink.withAlphaComponent(0.8), y: 365)
    return rep.tiffRepresentation!
}

// One file with both sizes, so the picture is sharp on every display
let folder = FileManager.default.temporaryDirectory
let files = [1, 2].map { folder.appendingPathComponent("disk-image@\($0)x.tiff") }
for (scale, file) in zip([1, 2], files) { try render(scale).write(to: file) }
let tiffutil = try Process.run(URL(fileURLWithPath: "/usr/bin/tiffutil"),
                               arguments: ["-cathidpicheck"] + files.map(\.path) + ["-out", "Resources/disk-image/background.tiff"])
tiffutil.waitUntilExit()
exit(tiffutil.terminationStatus)
