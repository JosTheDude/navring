import AppKit
import CoreImage
import ImageIO
import UniformTypeIdentifiers
import Vision

enum ImageFormat: String, CaseIterable, Sendable {
    case jpg, png, heic, tiff

    var ext: String { rawValue }
    var type: UTType {
        switch self {
        case .jpg: .jpeg
        case .png: .png
        case .heic: .heic
        case .tiff: .tiff
        }
    }

    var supportsTransparency: Bool { self == .png || self == .tiff }
    var lossy: Bool { self == .jpg || self == .heic }
}

enum ResizeMode: String, CaseIterable, Sendable {
    case fit, fill, stretch
}

enum CollageLayout: String, CaseIterable, Identifiable, Sendable {
    case grid, row, column, mosaic
    var id: String { rawValue }
    var title: String {
        switch self {
        case .grid: "Grid"
        case .row: "Row"
        case .column: "Column"
        case .mosaic: "Mosaic"
        }
    }
}


func imageFormat(forFileExtension ext: String) -> ImageFormat {
    switch ext.lowercased() {
    case "jpg", "jpeg": return .jpg
    case "png": return .png
    case "heic": return .heic
    case "tif", "tiff": return .tiff
    default: return .png
    }
}

struct CompressResult: Sendable {
    var data: Data
    var quality: Double
    var pixelSize: Int
}

/// The shared ImageIO path used by every image tool. Loading applies orientation once;
/// encoding then decides whether metadata is appropriate for the tool.
enum ImageEngine {
    static func load(_ url: URL, maxPixelSize: Int? = nil) throws -> CGImage {
        // Read into memory first. ImageIO decodes late, and from a URL it would then read whatever the file has become,
        // so a picture that was checked on screen could be saved with other content.
        guard let data = try? Data(contentsOf: url), let source = CGImageSourceCreateWithData(data as CFData, nil) else {
            throw ToolError("This image could not be opened.")
        }
        let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [String: Any]
        let orientation = (properties?[kCGImagePropertyOrientation as String] as? NSNumber)?.intValue ?? 1
        let decoded: CGImage?
        if let maxPixelSize {
            let options: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: maxPixelSize,
            ]
            decoded = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
        } else {
            decoded = CGImageSourceCreateImageAtIndex(source, 0, nil)
        }
        guard var image = decoded else { throw ToolError("This image could not be decoded.") }
        // The thumbnail option above has already turned the picture upright
        if maxPixelSize == nil, orientation > 1 { image = try applyEXIFOrientation(image, orientation) }
        return image
    }

    static func preview(_ url: URL, maxPixelSize: Int = 1600) throws -> CGImage {
        try load(url, maxPixelSize: maxPixelSize)
    }

    static func size(of url: URL) -> CGSize? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [String: Any],
              let width = (properties[kCGImagePropertyPixelWidth as String] as? NSNumber)?.doubleValue,
              let height = (properties[kCGImagePropertyPixelHeight as String] as? NSNumber)?.doubleValue
        else { return nil }
        let orientation = (properties[kCGImagePropertyOrientation as String] as? NSNumber)?.intValue ?? 1
        if orientation >= 5 { return CGSize(width: height, height: width) }
        return CGSize(width: width, height: height)
    }

    static func applyEXIFOrientation(_ image: CGImage, _ orientation: Int) throws -> CGImage {
        guard orientation > 1 else { return image }
        let oriented = CIImage(cgImage: image).oriented(forExifOrientation: Int32(orientation))
        return try render(oriented, colorSpace: image.colorSpace)
    }

    static func render(_ ciImage: CIImage, colorSpace: CGColorSpace? = nil) throws -> CGImage {
        let extent = ciImage.extent.integral
        guard extent.width >= 1, extent.height >= 1 else { throw ToolError("The image is empty.") }
        // Core Image falls back to sRGB unless told, which flattens wide-colour photos
        let space = colorSpace.flatMap { $0.model == .rgb && $0.supportsOutput ? $0 : nil } ?? CGColorSpace(name: CGColorSpace.sRGB)!
        let context = CIContext(options: [.workingColorSpace: space])
        guard let output = context.createCGImage(ciImage, from: extent, format: .RGBA8, colorSpace: space) else {
            throw ToolError("The image could not be rendered.")
        }
        return output
    }

    static func flattenOnWhite(_ image: CGImage) throws -> CGImage {
        guard image.alphaInfo != .none else { return image }
        let extent = CGRect(x: 0, y: 0, width: image.width, height: image.height)
        let white = CIImage(color: CIColor(red: 1, green: 1, blue: 1, alpha: 1)).cropped(to: extent)
        return try render(CIImage(cgImage: image).composited(over: white), colorSpace: image.colorSpace)
    }

    static func resized(_ image: CGImage, maxDimension: Int) throws -> CGImage {
        guard maxDimension > 0 else { throw ToolError("The size must be positive.") }
        let largest = max(image.width, image.height)
        guard largest > maxDimension else { return image }
        let scale = Double(maxDimension) / Double(largest)
        // Whole pixels, or the last row and column come out half transparent
        func scaled(_ side: Int) -> Int { max(1, Int((Double(side) * scale).rounded())) }
        return try resizedExact(image, width: scaled(image.width), height: scaled(image.height), mode: .stretch)
    }

    static func resizedExact(_ image: CGImage, width: Int, height: Int, mode: ResizeMode) throws -> CGImage {
        guard width > 0, height > 0 else { throw ToolError("Width and height must be positive.") }
        let target = CGRect(x: 0, y: 0, width: width, height: height)
        let context = try bitmapContext(width: width, height: height, colorSpace: image.colorSpace)
        let scale: CGFloat
        switch mode {
        case .fit: scale = min(target.width / CGFloat(image.width), target.height / CGFloat(image.height))
        case .fill: scale = max(target.width / CGFloat(image.width), target.height / CGFloat(image.height))
        case .stretch: scale = 1
        }
        let drawn: CGRect
        if mode == .stretch {
            drawn = target
        } else {
            let size = CGSize(width: CGFloat(image.width) * scale, height: CGFloat(image.height) * scale)
            drawn = CGRect(x: target.midX - size.width / 2, y: target.midY - size.height / 2, width: size.width, height: size.height)
        }
        context.saveGState()
        context.clip(to: target)
        context.draw(image, in: drawn)
        context.restoreGState()
        guard let output = context.makeImage() else { throw ToolError("The image could not be resized.") }
        return output
    }

    static func rotated(_ image: CGImage, quarterTurnsClockwise turns: Int) throws -> CGImage {
        switch ((turns % 4) + 4) % 4 {
        case 0: return image
        case 1: return try render(CIImage(cgImage: image).oriented(forExifOrientation: 6), colorSpace: image.colorSpace)
        case 2: return try render(CIImage(cgImage: image).oriented(forExifOrientation: 3), colorSpace: image.colorSpace)
        default: return try render(CIImage(cgImage: image).oriented(forExifOrientation: 8), colorSpace: image.colorSpace)
        }
    }

    static func flipped(_ image: CGImage, horizontal: Bool) throws -> CGImage {
        let width = image.width, height = image.height
        let context = try bitmapContext(width: width, height: height, colorSpace: image.colorSpace)
        context.saveGState()
        if horizontal {
            context.translateBy(x: CGFloat(width), y: 0)
            context.scaleBy(x: -1, y: 1)
        } else {
            context.translateBy(x: 0, y: CGFloat(height))
            context.scaleBy(x: 1, y: -1)
        }
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        context.restoreGState()
        guard let output = context.makeImage() else { throw ToolError("The image could not be flipped.") }
        return output
    }

    static func cropped(_ image: CGImage, normalizedTopLeftRect rect: CGRect, aspectRatio: CGFloat? = nil) throws -> CGImage {
        let bounds = CGRect(x: 0, y: 0, width: image.width, height: image.height)
        // Sizes are rounded on their own, so a square crop stays square
        var size = CGSize(width: (rect.width * bounds.width).rounded(), height: (rect.height * bounds.height).rounded())
        if let aspectRatio, aspectRatio > 0 {
            // The rectangle was drawn on a smaller preview, whose own rounding shifts the shape a little
            size.width = min(size.width, bounds.width, (bounds.height * aspectRatio).rounded(.down))
            size.height = min(bounds.height, (size.width / aspectRatio).rounded())
        }
        let pixel = CGRect(origin: CGPoint(x: max(0, min((rect.minX * bounds.width).rounded(), bounds.width - size.width)),
                                           y: max(0, min((rect.minY * bounds.height).rounded(), bounds.height - size.height))),
                           size: size).intersection(bounds)
        guard pixel.width >= 1, pixel.height >= 1, let output = image.cropping(to: pixel) else {
            throw ToolError("Choose a larger area to crop.")
        }
        return output
    }

    static func bitmapContext(width: Int, height: Int, colorSpace: CGColorSpace? = nil, alpha: Bool = true) throws -> CGContext {
        guard width > 0, height > 0 else { throw ToolError("The image is empty.") }
        guard let sRGB = CGColorSpace(name: CGColorSpace.sRGB) else { throw ToolError("The system colour space is unavailable.") }
        let space: CGColorSpace
        if let colorSpace, colorSpace.model == .rgb, colorSpace.supportsOutput { space = colorSpace } else { space = sRGB }
        let alphaInfo = alpha ? CGImageAlphaInfo.premultipliedLast.rawValue : CGImageAlphaInfo.noneSkipLast.rawValue
        guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: space, bitmapInfo: alphaInfo) else {
            throw ToolError("The image could not be prepared.")
        }
        context.interpolationQuality = .high
        return context
    }

    static func decode(_ data: Data) throws -> CGImage {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
            throw ToolError("The encoded image could not be decoded.")
        }
        return image
    }

    static func metadata(from url: URL) throws -> [String: Any] {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [String: Any] else {
            return [:]
        }
        return properties
    }

    /// Orientation is already baked into pixels. Thumbnails are removed because redacted output
    /// must not carry a second, unredacted copy of the picture.
    static func cleanedMetadata(_ properties: [String: Any], stripAll: Bool) -> CFDictionary {
        if stripAll { return [:] as CFDictionary }
        func clean(_ value: Any, key: String) -> Any? {
            let lower = key.lowercased()
            if lower.contains("thumbnail") || key == kCGImagePropertyOrientation as String { return nil }
            if let dictionary = value as? [String: Any] {
                var output: [String: Any] = [:]
                for (childKey, childValue) in dictionary {
                    if let cleaned = clean(childValue, key: childKey) { output[childKey] = cleaned }
                }
                return output
            }
            if let array = value as? [Any] { return array.compactMap { clean($0, key: key) } }
            return value
        }
        var output: [String: Any] = [:]
        for (key, value) in properties {
            if let cleaned = clean(value, key: key) { output[key] = cleaned }
        }
        return output as CFDictionary
    }

    static func encode(_ image: CGImage, format: ImageFormat, quality: Double = 0.85,
                       metadata: CFDictionary = [:] as CFDictionary) throws -> Data {
        var outputImage = image
        if !format.supportsTransparency { outputImage = try flattenOnWhite(outputImage) }
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, format.type.identifier as CFString, 1, nil) else {
            throw ToolError("This Mac cannot write \(format.rawValue.uppercased()) images.")
        }
        let imageProperties = NSMutableDictionary(dictionary: metadata)
        if format.lossy { imageProperties[kCGImageDestinationLossyCompressionQuality] = min(max(quality, 0.01), 1) }
        CGImageDestinationAddImage(destination, outputImage, imageProperties as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { throw ToolError("The image could not be encoded.") }
        return data as Data
    }

    static func write(_ image: CGImage, format: ImageFormat, quality: Double = 0.85,
                      to destination: URL, metadata: CFDictionary = [:] as CFDictionary) async throws {
        try await write(encode(image, format: format, quality: quality, metadata: metadata), to: destination)
    }

    static func write(_ data: Data, to destination: URL) async throws {
        try await Output.write(to: destination) { temp in try data.write(to: temp, options: .atomic) }
    }

    /// Loads, edits and encodes one picture of a batch. The pool frees its bitmaps before the next picture is loaded.
    static func reencoded(_ url: URL, format: ImageFormat, edit: (CGImage) throws -> CGImage = { $0 }) throws -> Data {
        try autoreleasepool {
            let sourceMetadata = cleanedMetadata((try? metadata(from: url)) ?? [:], stripAll: false)
            return try encode(edit(load(url)), format: format, metadata: sourceMetadata)
        }
    }

    static func convert(_ urls: [URL], to format: ImageFormat, progress: @escaping @Sendable (Double) -> Void) async throws -> JobResult {
        try await Jobs.batch(urls, progress: progress, message: { $0 == 1 ? "Image converted" : "\($0) images converted" }) { url, _ in
            let data = try reencoded(url, format: format)
            let destination = Output.sibling(of: url, suffix: "converted", ext: format.ext)
            try await write(data, to: destination)
            return destination
        }
    }

    static func compressedData(_ image: CGImage, quality: Double, maxPixelSize: Int?) throws -> Data {
        var working = image
        if let maxPixelSize { working = try resized(working, maxDimension: maxPixelSize) }
        return try encode(working, format: .jpg, quality: quality)
    }

    /// Binary-search JPEG quality first. If even the lowest useful quality is too large,
    /// halve dimensions until the real encoded bytes fit the target.
    static func compressToTarget(_ image: CGImage, targetBytes: Int, maxPixelSize: Int?) throws -> CompressResult {
        guard targetBytes >= 1024 else { throw ToolError("Choose a target of at least 1 KB.") }
        var pixelSize = max(maxPixelSize ?? max(image.width, image.height), 16)
        var working = try resized(image, maxDimension: pixelSize)
        for _ in 0..<20 {
            try Task.checkCancellation()
            var low = 0.02, high = 1.0
            var best: (data: Data, quality: Double)?
            var smallest = Data()
            for _ in 0..<14 {
                try Task.checkCancellation()
                let q = (low + high) / 2
                let data = try encode(working, format: .jpg, quality: q)
                if smallest.isEmpty || data.count < smallest.count { smallest = data }
                if data.count <= targetBytes {
                    best = (data, q)
                    low = q
                } else {
                    high = q
                }
            }
            if let best { return CompressResult(data: best.data, quality: best.quality, pixelSize: pixelSize) }
            if pixelSize <= 16 {
                if smallest.count <= targetBytes { return CompressResult(data: smallest, quality: 0.02, pixelSize: pixelSize) }
                throw ToolError("This image cannot be compressed that far.")
            }
            pixelSize = max(16, Int(Double(pixelSize) * 0.72))
            working = try resized(image, maxDimension: pixelSize)
        }
        throw ToolError("This image cannot be compressed that far.")
    }

    static func compressAndWrite(_ urls: [URL], quality: Double, maxPixelSize: Int?, targetBytes: Int?,
                                 progress: @escaping @Sendable (Double) -> Void) async throws -> JobResult {
        var totalBefore = 0
        var totalAfter = 0
        var result = try await Jobs.batch(urls, progress: progress, message: { $0 == 1 ? "Image compressed" : "\($0) images compressed" }) { url, _ in
            let data = try autoreleasepool {
                let image = try load(url)
                if let targetBytes { return try compressToTarget(image, targetBytes: targetBytes, maxPixelSize: maxPixelSize).data }
                return try compressedData(image, quality: quality, maxPixelSize: maxPixelSize)
            }
            let destination = Output.sibling(of: url, suffix: "compressed", ext: ImageFormat.jpg.ext)
            try await write(data, to: destination)
            totalBefore += ((try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize) ?? 0
            totalAfter += data.count
            return destination
        }
        let sizes = "\(ByteCountFormatter.string(fromByteCount: Int64(totalBefore), countStyle: .file)) → \(ByteCountFormatter.string(fromByteCount: Int64(totalAfter), countStyle: .file))"
        result.detail = [sizes, result.detail].compactMap { $0 }.joined(separator: " ")
        return result
    }

    static func resizeAndWrite(_ urls: [URL], maxDimension: Int?, exact: CGSize? = nil, mode: ResizeMode = .fit,
                               suffix: String, progress: @escaping @Sendable (Double) -> Void) async throws -> JobResult {
        try await Jobs.batch(urls, progress: progress, message: { $0 == 1 ? "Image resized" : "\($0) images resized" }) { url, _ in
            let format = imageFormat(forFileExtension: url.pathExtension)
            let data = try reencoded(url, format: format) { image in
                if let exact { return try resizedExact(image, width: Int(exact.width), height: Int(exact.height), mode: mode) }
                if let maxDimension { return try resized(image, maxDimension: maxDimension) }
                return image
            }
            let destination = Output.sibling(of: url, suffix: suffix, ext: format.ext)
            try await write(data, to: destination)
            return destination
        }
    }

    static func writePDF(urls: [URL], to destination: URL, progress: @escaping @Sendable (Double) -> Void) async throws {
        guard let first = urls.first else { throw ToolError("Choose at least one image.") }
        let firstSize: CGSize
        if let measured = size(of: first) {
            firstSize = measured
        } else {
            firstSize = try autoreleasepool { () throws -> CGSize in
                let image = try load(first)
                return CGSize(width: image.width, height: image.height)
            }
        }
        try await Output.write(to: destination) { temp in
            var mediaBox = CGRect(origin: .zero, size: firstSize)
            guard let context = CGContext(temp as CFURL, mediaBox: &mediaBox, nil) else {
                throw ToolError("The PDF could not be created.")
            }
            for (index, url) in urls.enumerated() {
                try Task.checkCancellation()
                try autoreleasepool {
                    let image = try load(url)
                    let flattened = try flattenOnWhite(image)
                    var box = CGRect(x: 0, y: 0, width: flattened.width, height: flattened.height)
                    let boxData = withUnsafeBytes(of: &box) { Data($0) }
                    context.beginPDFPage([kCGPDFContextMediaBox as String: boxData] as CFDictionary)
                    context.draw(flattened, in: box)
                    context.endPDFPage()
                }
                progress(Double(index + 1) / Double(urls.count))
            }
            context.closePDF()
        }
    }

    static func convertToPDF(urls: [URL], progress: @escaping @Sendable (Double) -> Void) async throws -> JobResult {
        guard let first = urls.first else { throw ToolError("Choose at least one image.") }
        let destination = Output.sibling(of: first, suffix: "images", ext: "pdf")
        try await writePDF(urls: urls, to: destination, progress: progress)
        progress(1)
        return JobResult(message: "PDF saved", urls: [destination])
    }

    static func removeBackground(_ image: CGImage) throws -> CGImage {
        let request = VNGenerateForegroundInstanceMaskRequest()
        let ciImage = CIImage(cgImage: image)
        let handler = VNImageRequestHandler(ciImage: ciImage, options: [:])
        try handler.perform([request])
        guard let observation = request.results?.first else {
            throw ToolError("No foreground subject was found.")
        }
        let buffer = try observation.generateMaskedImage(ofInstances: observation.allInstances, from: handler, croppedToInstancesExtent: false)
        let masked = CIImage(cvPixelBuffer: buffer)
        return try render(masked, colorSpace: image.colorSpace)
    }

    static func addBackground(_ image: CGImage, colors: [String], direction: GradientDirection = .down, padding: Int,
                              shadowRadius: Double, shadowOpacity: Double) throws -> CGImage {
        let pad = max(0, padding)
        let width = image.width + pad * 2
        let height = image.height + pad * 2
        let context = try bitmapContext(width: width, height: height, colorSpace: image.colorSpace)
        let bounds = CGRect(x: 0, y: 0, width: width, height: height)
        func cgColor(_ hex: String) -> CGColor {
            var digits = hex.hasPrefix("#") ? String(hex.dropFirst()) : hex
            if digits.count != 6 { digits = "FFFFFF" }
            let n = UInt32(digits, radix: 16) ?? 0xFFFFFF
            return CGColor(srgbRed: CGFloat(n >> 16 & 255) / 255, green: CGFloat(n >> 8 & 255) / 255, blue: CGFloat(n & 255) / 255, alpha: 1)
        }
        context.setFillColor(cgColor(colors.first ?? "#FFFFFF"))
        context.fill(bounds)
        // No locations: the colours are spread evenly.
        if colors.count > 1, let gradient = CGGradient(colorsSpace: context.colorSpace, colors: colors.map(cgColor) as CFArray, locations: nil) {
            let top = CGPoint(x: 0, y: bounds.maxY), centre = CGPoint(x: bounds.midX, y: bounds.midY)
            switch direction {
            case .down: context.drawLinearGradient(gradient, start: top, end: .zero, options: [])
            case .across: context.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: bounds.maxX, y: 0), options: [])
            case .diagonal: context.drawLinearGradient(gradient, start: top, end: CGPoint(x: bounds.maxX, y: 0), options: [])
            case .round:
                context.drawRadialGradient(gradient, startCenter: centre, startRadius: 0, endCenter: centre,
                                           endRadius: hypot(bounds.midX, bounds.midY), options: [])
            }
        }
        if shadowRadius > 0, shadowOpacity > 0 {
            context.setShadow(offset: CGSize(width: 0, height: -CGFloat(shadowRadius) / 3), blur: CGFloat(shadowRadius),
                              color: CGColor(srgbRed: 0, green: 0, blue: 0, alpha: CGFloat(shadowOpacity)))
        }
        context.draw(image, in: CGRect(x: pad, y: pad, width: image.width, height: image.height))
        context.setShadow(offset: .zero, blur: 0, color: nil)
        guard let output = context.makeImage() else { throw ToolError("The background could not be added.") }
        return output
    }

    /// 400 MB as a bitmap. A row of hundreds of pictures would otherwise ask for more memory than the Mac has.
    static let collagePixelLimit = 100_000_000

    static func collageMetrics(count: Int, layout: CollageLayout, spacing: Int, maxPixels: Int, cell: Int = 1000) -> (columns: Int, rows: Int, width: Int, height: Int, cell: Int, gap: Int) {
        let gap = max(0, spacing)
        let columns: Int
        let rows: Int
        switch layout {
        case .grid:
            columns = count == 1 ? 1 : Int(ceil(sqrt(Double(count))))
            rows = Int(ceil(Double(count) / Double(columns)))
        case .row: columns = count; rows = 1
        case .column: columns = 1; rows = count
        case .mosaic: columns = 2; rows = max(1, count - 1)
        }
        let width = columns * cell + max(0, columns - 1) * gap
        let height = rows * cell + max(0, rows - 1) * gap
        let pixels = Double(width) * Double(height)
        if pixels > Double(maxPixels), cell > 1 {
            let scale = (Double(maxPixels) / pixels).squareRoot()
            return collageMetrics(count: count, layout: layout, spacing: Int(Double(gap) * scale), maxPixels: .max, cell: max(1, Int(Double(cell) * scale)))
        }
        return (columns, rows, width, height, cell, gap)
    }

    private static func collageRect(index: Int, count: Int, layout: CollageLayout, metrics: (columns: Int, rows: Int, width: Int, height: Int, cell: Int, gap: Int)) -> CGRect {
        if layout == .mosaic, count > 1 {
            if index == 0 { return CGRect(x: 0, y: 0, width: metrics.cell, height: metrics.height) }
            let row = index - 1
            let y = metrics.height - (row + 1) * metrics.cell - row * metrics.gap
            return CGRect(x: metrics.cell + metrics.gap, y: y, width: metrics.cell, height: metrics.cell)
        }
        let column = index % metrics.columns
        let row = index / metrics.columns
        let x = column * (metrics.cell + metrics.gap)
        let y = metrics.height - (row + 1) * metrics.cell - row * metrics.gap
        return CGRect(x: x, y: y, width: metrics.cell, height: metrics.cell)
    }

    private static func drawAspectFill(_ image: CGImage, in rect: CGRect, context: CGContext) {
        let scale = max(rect.width / CGFloat(image.width), rect.height / CGFloat(image.height))
        let size = CGSize(width: CGFloat(image.width) * scale, height: CGFloat(image.height) * scale)
        let draw = CGRect(x: rect.midX - size.width / 2, y: rect.midY - size.height / 2, width: size.width, height: size.height)
        context.saveGState()
        context.clip(to: rect)
        context.draw(image, in: draw)
        context.restoreGState()
    }

    private static func collageContext(width: Int, height: Int, colorSpace: CGColorSpace?, backgroundHex: String) throws -> CGContext {
        let context = try bitmapContext(width: width, height: height, colorSpace: colorSpace)
        var digits = backgroundHex.hasPrefix("#") ? String(backgroundHex.dropFirst()) : backgroundHex
        if digits.count != 6 { digits = "FFFFFF" }
        let n = UInt32(digits, radix: 16) ?? 0xFFFFFF
        context.setFillColor(CGColor(srgbRed: CGFloat(n >> 16 & 255) / 255, green: CGFloat(n >> 8 & 255) / 255, blue: CGFloat(n & 255) / 255, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        return context
    }

    private static func collageThumbnailLimit(for url: URL, in rect: CGRect) -> Int {
        guard let source = size(of: url), source.width > 0, source.height > 0 else {
            return max(1, Int(ceil(max(rect.width, rect.height))))
        }
        let scale = max(rect.width / source.width, rect.height / source.height)
        return max(1, Int(ceil(max(source.width, source.height) * scale)))
    }

    static func collage(urls: [URL], layout: CollageLayout, spacing: Int, backgroundHex: String = "#FFFFFF", maxPixels: Int = collagePixelLimit) throws -> CGImage {
        guard !urls.isEmpty else { throw ToolError("Choose at least one image.") }
        let metrics = collageMetrics(count: urls.count, layout: layout, spacing: spacing, maxPixels: maxPixels)
        var context: CGContext?
        for (index, url) in urls.enumerated() {
            try Task.checkCancellation()
            try autoreleasepool {
                let rect = collageRect(index: index, count: urls.count, layout: layout, metrics: metrics)
                let image = try load(url, maxPixelSize: collageThumbnailLimit(for: url, in: rect))
                let target: CGContext
                if let existing = context {
                    target = existing
                } else {
                    let made = try collageContext(width: metrics.width, height: metrics.height, colorSpace: image.colorSpace, backgroundHex: backgroundHex)
                    context = made
                    target = made
                }
                drawAspectFill(image, in: rect, context: target)
            }
        }
        guard let output = context?.makeImage() else { throw ToolError("The collage could not be rendered.") }
        return output
    }

    static func collage(_ images: [CGImage], layout: CollageLayout, spacing: Int, backgroundHex: String = "#FFFFFF", maxPixels: Int = collagePixelLimit) throws -> CGImage {
        guard !images.isEmpty else { throw ToolError("Choose at least one image.") }
        let metrics = collageMetrics(count: images.count, layout: layout, spacing: spacing, maxPixels: maxPixels)
        let context = try collageContext(width: metrics.width, height: metrics.height, colorSpace: images[0].colorSpace, backgroundHex: backgroundHex)
        for (index, image) in images.enumerated() {
            try Task.checkCancellation()
            drawAspectFill(image, in: collageRect(index: index, count: images.count, layout: layout, metrics: metrics), context: context)
        }
        guard let output = context.makeImage() else { throw ToolError("The collage could not be rendered.") }
        return output
    }

    static func recognizeText(_ image: CGImage) throws -> String {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = true
        let handler = VNImageRequestHandler(cgImage: image, options: [:])
        try handler.perform([request])
        let lines = (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }
        return lines.joined(separator: "\n")
    }

    static func readBarcodes(_ image: CGImage) throws -> [String] {
        let request = VNDetectBarcodesRequest()
        let handler = VNImageRequestHandler(cgImage: image, options: [:])
        try handler.perform([request])
        return (request.results ?? []).compactMap(\.payloadStringValue)
    }
}
