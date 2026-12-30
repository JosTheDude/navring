import AppKit
import PDFKit

enum PDFCompressQuality: String, CaseIterable, Codable {
    case high, balanced, smallest

    var title: String {
        switch self {
        case .high: "High quality"
        case .balanced: "Balanced"
        case .smallest: "Smallest size"
        }
    }
}

enum PDFSplitMode: Equatable {
    case everyPage
    case everyN(Int)
    case ranges(String)
    case choose([Int])
}

enum SignElementKind: String, Codable, CaseIterable {
    case signature, text, date, tick
}

struct SignatureStroke: Codable, Equatable {
    var points: [CGPoint]
    var width: Double
}

struct SignatureInk: Codable, Equatable {
    var strokes: [SignatureStroke]
    var isEmpty: Bool { strokes.isEmpty || strokes.allSatisfy { $0.points.count < 2 } }
}

struct SignPlacement {
    var kind: SignElementKind
    var pageIndex: Int
    var rect: CGRect
    var text: String = ""
    var ink: SignatureInk?
}

struct PDFFormFieldValue: Equatable, Sendable {
    var pageIndex: Int
    var annotationIndex: Int
    var fieldType: String
    var stringValue: String?
    var buttonState: Int
    var buttonStateString: String
}

enum PDFImageFormat: String {
    case jpg, png

    var fileExtension: String { rawValue }
    var bitmapFileType: NSBitmapImageRep.FileType { self == .jpg ? .jpeg : .png }
}

enum PDFPageNumberPosition: String, CaseIterable, Codable {
    case bottomRight, bottomCenter, bottomLeft, topRight, topCenter, topLeft

    var title: String {
        switch self {
        case .bottomRight: "Bottom right"
        case .bottomCenter: "Bottom center"
        case .bottomLeft: "Bottom left"
        case .topRight: "Top right"
        case .topCenter: "Top center"
        case .topLeft: "Top left"
        }
    }
}

enum PDFKitError {
    static func unreadable(_ url: URL) -> ToolError { ToolError("\(url.lastPathComponent) could not be opened as a PDF") }
}

/// One reading of a PDF. The password check, the restrictions, the pages and what the person saw all come from the same bytes,
/// so a file that is replaced halfway cannot mix two documents.
struct PDFInput: Sendable {
    let url: URL
    let data: Data

    init(_ url: URL) throws {
        self.url = url
        // shortcut: the whole file sits in memory, move to a private copy on disk if multi-gigabyte PDFs matter
        do { data = try Data(contentsOf: url) } catch { throw PDFKitError.unreadable(url) }
    }

    func document() throws -> PDFDocument {
        guard let document = PDFDocument(data: data) else { throw PDFKitError.unreadable(url) }
        return document
    }

    func document(password: String?) throws -> PDFDocument {
        let document = try document()
        // The owner password also counts on a file that opens without one
        if document.isEncrypted, let password, !password.isEmpty { document.unlock(withPassword: password) }
        if document.isLocked {
            throw ToolError(password == nil ? "\(url.lastPathComponent) is locked" : "That password did not unlock \(url.lastPathComponent)")
        }
        return document
    }
}

enum PDFOpen {
    static func document(at url: URL, password: String? = nil) throws -> PDFDocument {
        try PDFInput(url).document(password: password)
    }

    static func isLocked(_ url: URL) -> Bool {
        PDFDocument(url: url)?.isLocked ?? false
    }

    static func isEncrypted(_ url: URL) -> Bool {
        PDFDocument(url: url)?.isEncrypted ?? false
    }

    static func isPDF(_ url: URL) -> Bool {
        url.pathExtension.lowercased() == "pdf"
    }
}

enum PDFGeometry {
    static func normalizedRotation(_ rotation: Int) -> Int {
        let value = rotation % 360
        return value < 0 ? value + 360 : value
    }

    static func displaySize(for page: PDFPage, box: PDFDisplayBox = .cropBox) -> CGSize {
        let bounds = page.bounds(for: box)
        let rotation = normalizedRotation(page.rotation)
        return rotation == 90 || rotation == 270 ? CGSize(width: bounds.height, height: bounds.width) : bounds.size
    }

    /// Maps an unrotated page-space rectangle to the displayed, crop-box-relative coordinate space.
    static func displayRect(_ rect: CGRect, on page: PDFPage, box: PDFDisplayBox = .cropBox) -> CGRect {
        mapRect(rect, by: page.transform(for: box))
    }

    /// Maps a rectangle in displayed, crop-box-relative coordinates back to unrotated page space.
    static func pageRect(_ rect: CGRect, on page: PDFPage, box: PDFDisplayBox = .cropBox) -> CGRect {
        mapRect(rect, by: page.transform(for: box).inverted())
    }

    private static func mapRect(_ rect: CGRect, by transform: CGAffineTransform) -> CGRect {
        let points = [
            CGPoint(x: rect.minX, y: rect.minY), CGPoint(x: rect.maxX, y: rect.minY),
            CGPoint(x: rect.minX, y: rect.maxY), CGPoint(x: rect.maxX, y: rect.maxY),
        ].map { $0.applying(transform) }
        guard var minX = points.first?.x, var minY = points.first?.y else { return rect }
        var maxX = minX, maxY = minY
        for point in points.dropFirst() {
            minX = min(minX, point.x); minY = min(minY, point.y)
            maxX = max(maxX, point.x); maxY = max(maxY, point.y)
        }
        return CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
    }
}

enum PDFRenderer {
    static func image(of page: PDFPage, dpi: CGFloat = 200) -> NSImage? {
        let size = PDFGeometry.displaySize(for: page)
        guard size.width > 0, size.height > 0 else { return nil }
        return page.thumbnail(of: pixels(for: size, dpi: dpi), for: .cropBox)
    }

    /// At most 100 megapixels, which an A0 page at 200 dpi fits in: the file chooses the page size, and a huge one would fill the memory.
    static func pixels(for size: CGSize, dpi: CGFloat) -> CGSize {
        let scale = min(dpi / 72, sqrt(100_000_000 / (size.width * size.height)), 30_000 / max(size.width, size.height))
        return CGSize(width: max(1, size.width * scale), height: max(1, size.height * scale))
    }

    static func cgImage(of page: PDFPage, dpi: CGFloat = 200) -> CGImage? {
        image(of: page, dpi: dpi)?.cgImage(forProposedRect: nil, context: nil, hints: nil)
    }

    /// Cuts `displayRect` out of a picture of the whole page.
    static func crop(_ full: CGImage, of page: PDFPage, to displayRect: CGRect) -> CGImage? {
        let size = PDFGeometry.displaySize(for: page)
        guard size.width > 0, size.height > 0 else { return nil }
        let scaleX = CGFloat(full.width) / size.width
        let scaleY = CGFloat(full.height) / size.height
        let pixels = CGRect(x: displayRect.minX * scaleX, y: (size.height - displayRect.maxY) * scaleY,
                            width: displayRect.width * scaleX, height: displayRect.height * scaleY)
        return full.cropping(to: pixels.integral.intersection(CGRect(x: 0, y: 0, width: full.width, height: full.height)))
    }

    static func bitmapData(of page: PDFPage, format: PDFImageFormat, dpi: CGFloat = 200, jpegQuality: Double = 0.9) -> Data? {
        guard let cg = cgImage(of: page, dpi: dpi) else { return nil }
        let rep = NSBitmapImageRep(cgImage: cg)
        let properties: [NSBitmapImageRep.PropertyKey: Any] = format == .jpg ? [.compressionFactor: jpegQuality] : [:]
        return rep.representation(using: format.bitmapFileType, properties: properties)
    }
}

enum SignatureStore {
    static var directoryForTesting: URL?

    static var directory: URL {
        if let directoryForTesting { return directoryForTesting }
        let root = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return root.appendingPathComponent("Navring", isDirectory: true)
    }

    static var fileURL: URL { directory.appendingPathComponent("signature.json") }

    static func load() -> SignatureInk? {
        guard let data = try? Data(contentsOf: fileURL) else { return nil }
        return try? JSONDecoder().decode(SignatureInk.self, from: data)
    }

    static func save(_ ink: SignatureInk) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: directory.path)
        let data = try JSONEncoder().encode(ink)
        try data.write(to: fileURL, options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: fileURL.path)
    }
}

extension String {
    var xmlEscaped: String {
        var result = ""
        result.reserveCapacity(count)
        for scalar in unicodeScalars {
            switch scalar {
            case "&": result += "&amp;"
            case "<": result += "&lt;"
            case ">": result += "&gt;"
            case "\"": result += "&quot;"
            case "'": result += "&apos;"
            default:
                if scalar.value == 0x9 || scalar.value == 0xA || scalar.value == 0xD ||
                    (scalar.value >= 0x20 && scalar.value <= 0xD7FF) ||
                    (scalar.value >= 0xE000 && scalar.value <= 0xFFFD) ||
                    (scalar.value >= 0x10000 && scalar.value <= 0x10FFFF) {
                    result.append(Character(scalar))
                }
            }
        }
        return result
    }
}

extension NSColor {
    var hexRGB: String {
        guard let rgb = usingColorSpace(.sRGB) else { return "000000" }
        func part(_ value: CGFloat) -> String { String(format: "%02X", Int((max(0, min(1, value)) * 255).rounded())) }
        return part(rgb.redComponent) + part(rgb.greenComponent) + part(rgb.blueComponent)
    }
}

extension NSImage {
    func jpegData(compression: Double) -> Data? {
        guard let cg = cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
        return NSBitmapImageRep(cgImage: cg).representation(using: .jpeg, properties: [.compressionFactor: compression])
    }

    func pngData() -> Data? {
        guard let cg = cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
        return NSBitmapImageRep(cgImage: cg).representation(using: .png, properties: [:])
    }
}
