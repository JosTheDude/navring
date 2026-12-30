import AppKit
import SwiftUI

func loadImageAsync(_ url: URL, fullSize: Bool = false, maxPixelSize: Int = 1600) async throws -> CGImage {
    try await Task.detached(priority: .userInitiated) {
        try ImageEngine.load(url, maxPixelSize: fullSize ? nil : maxPixelSize)
    }.value
}

struct Checkerboard: View {
    var body: some View {
        Canvas { context, size in
            let tile = 14.0
            let rows = Int(ceil(size.height / tile))
            let columns = Int(ceil(size.width / tile))
            for row in 0...max(0, rows) {
                for column in 0...max(0, columns) where (row + column) % 2 == 0 {
                    context.fill(Path(CGRect(x: Double(column) * tile, y: Double(row) * tile, width: tile, height: tile)),
                                 with: .color(Color(white: 0.24)))
                }
            }
        }
        .background(Color(white: 0.34))
    }
}

struct ImagePreview: View {
    let image: CGImage?
    var message: String = "Loading image…"

    var body: some View {
        GeometryReader { geometry in
            ZStack {
                Color(white: 0.12)
                if let image {
                    let fitted = fittedSize(of: image, in: geometry.size, padding: 12)
                    Checkerboard()
                        .frame(width: fitted.width, height: fitted.height)
                        .clipShape(RoundedRectangle(cornerRadius: 2, style: .continuous))
                        .accessibilityHidden(true)
                    Image(decorative: image, scale: 1)
                        .resizable()
                        .frame(width: fitted.width, height: fitted.height)
                        .accessibilityLabel("Image preview")
                } else {
                    ProgressView(message)
                        .foregroundStyle(.secondary)
                }
            }
            .frame(width: geometry.size.width, height: geometry.size.height)
        }
    }

    private func fittedSize(of image: CGImage, in size: CGSize, padding: CGFloat) -> CGSize {
        let available = CGSize(width: max(1, size.width - padding * 2), height: max(1, size.height - padding * 2))
        let scale = min(available.width / CGFloat(image.width), available.height / CGFloat(image.height))
        return CGSize(width: max(1, CGFloat(image.width) * scale), height: max(1, CGFloat(image.height) * scale))
    }
}

@MainActor func copyImage(_ image: CGImage) throws {
    let pasteboard = NSPasteboard.general
    pasteboard.clearContents()
    guard pasteboard.writeObjects([NSImage(cgImage: image, size: NSSize(width: image.width, height: image.height))]) else {
        throw ToolError("The image could not be copied.")
    }
}

@MainActor func copyTextToPasteboard(_ text: String) throws {
    let pasteboard = NSPasteboard.general
    pasteboard.clearContents()
    guard pasteboard.setString(text, forType: .string) else { throw ToolError("The text could not be copied.") }
}

func format(for url: URL) -> ImageFormat {
    imageFormat(forFileExtension: url.pathExtension)
}

func byteString(_ count: Int) -> String {
    ByteCountFormatter.string(fromByteCount: Int64(count), countStyle: .file)
}

func hexString(for color: Color) -> String {
    guard let converted = NSColor(color).usingColorSpace(.sRGB) else { return "#FFFFFF" }
    let r = Int(round(Double(converted.redComponent) * 255))
    let g = Int(round(Double(converted.greenComponent) * 255))
    let b = Int(round(Double(converted.blueComponent) * 255))
    return String(format: "#%02X%02X%02X", r, g, b)
}

extension Binding where Value == String {
    /// A saved hex colour, for a colour button.
    @MainActor var color: Binding<Color> {
        Binding<Color>(get: { Color(nsColor: HexColor.color(from: wrappedValue) ?? .white) }, set: { wrappedValue = hexString(for: $0) })
    }
}

enum DemoImage {
    static func make(width: Int = 1200, height: Int = 800) -> CGImage? {
        guard let context = try? ImageEngine.bitmapContext(width: width, height: height) else { return nil }
        let bounds = CGRect(x: 0, y: 0, width: width, height: height)
        if let gradient = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: [
            CGColor(srgbRed: 0.15, green: 0.36, blue: 0.62, alpha: 1),
            CGColor(srgbRed: 0.80, green: 0.49, blue: 0.24, alpha: 1),
        ] as CFArray, locations: [0, 1]) {
            context.drawLinearGradient(gradient, start: CGPoint(x: 0, y: bounds.maxY), end: CGPoint(x: bounds.maxX, y: 0), options: [])
        }
        context.setFillColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 0.86))
        context.fillEllipse(in: CGRect(x: width / 8, y: height / 7, width: width / 3, height: height / 2))
        context.setFillColor(CGColor(srgbRed: 0.12, green: 0.14, blue: 0.18, alpha: 1))
        context.fill(CGRect(x: width / 2, y: height / 4, width: width / 3, height: height / 3))
        return context.makeImage()
    }
}

struct MissingImageView: View {
    var body: some View {
        ContentUnavailableView("No image", systemImage: "photo", description: Text("Drop an image on Navring to use this tool."))
    }
}
