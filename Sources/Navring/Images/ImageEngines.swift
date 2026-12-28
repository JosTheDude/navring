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
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else {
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
        let transform = CGAffineTransform(scaleX: scale, y: scale)
        return try render(CIImage(cgImage: image).transformed(by: transform), colorSpace: image.colorSpace)
    }

    static func resizedExact(_ image: CGImage, width: Int, height: Int, mode: ResizeMode) throws -> CGImage {
        guard width > 0, height > 0 else { throw ToolError("Width and height must be positive.") }
        let source = CGSize(width: image.width, height: image.height)
        let target = CGSize(width: width, height: height)
        if mode == .stretch {
            let scale = CGAffineTransform(scaleX: target.width / source.width, y: target.height / source.height)
            return try render(CIImage(cgImage: image).transformed(by: scale), colorSpace: image.colorSpace)
        }
        let ratio = mode == .fit
            ? min(target.width / source.width, target.height / source.height)
            : max(target.width / source.width, target.height / source.height)
        let scaledSize = CGSize(width: source.width * ratio, height: source.height * ratio)
        let scaled = CIImage(cgImage: image).transformed(by: CGAffineTransform(scaleX: ratio, y: ratio))
        if mode == .fit {
            let canvas = CIImage(color: CIColor(red: 0, green: 0, blue: 0, alpha: 0)).cropped(to: CGRect(origin: .zero, size: target))
            let translated = scaled.transformed(by: CGAffineTransform(translationX: (target.width - scaledSize.width) / 2,
                                                                       y: (target.height - scaledSize.height) / 2))
            return try render(translated.composited(over: canvas), colorSpace: image.colorSpace)
        }
        let origin = CGPoint(x: (scaledSize.width - target.width) / 2, y: (scaledSize.height - target.height) / 2)
        let crop = CGRect(origin: origin, size: target).integral
        let cropped = scaled.cropped(to: crop).transformed(by: CGAffineTransform(translationX: -crop.minX, y: -crop.minY))
        return try render(cropped, colorSpace: image.colorSpace)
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

    static func cropped(_ image: CGImage, normalizedTopLeftRect rect: CGRect) throws -> CGImage {
        let bounds = CGRect(x: 0, y: 0, width: image.width, height: image.height)
        let pixel = CGRect(
            x: rect.minX * bounds.width,
            y: rect.minY * bounds.height,
            width: rect.width * bounds.width,
            height: rect.height * bounds.height
        ).integral.intersection(bounds)
        guard pixel.width >= 1, pixel.height >= 1, let output = image.cropping(to: pixel) else {
            throw ToolError("Choose a larger area to crop.")
        }
        return output
    }

    static func bitmapContext(width: Int, height: Int, colorSpace: CGColorSpace? = nil, alpha: Bool = true) throws -> CGContext {
        guard width > 0, height > 0 else { throw ToolError("The image is empty.") }
        guard let sRGB = CGColorSpace(name: CGColorSpace.sRGB) else { throw ToolError("The system colour space is unavailable.") }
        let space: CGColorSpace
        if let colorSpace, colorSpace.model == .rgb { space = colorSpace } else { space = sRGB }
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
        let data = try encode(image, format: format, quality: quality, metadata: metadata)
        try await Output.write(to: destination) { temp in
            try data.write(to: temp, options: .atomic)
        }
    }

    static func convert(_ urls: [URL], to format: ImageFormat, progress: @escaping @Sendable (Double) -> Void) async throws -> JobResult {
        var written: [URL] = []
        for (index, url) in urls.enumerated() {
            try Task.checkCancellation()
            let image = try load(url)
            let sourceMetadata = cleanedMetadata((try? metadata(from: url)) ?? [:], stripAll: false)
            let destination = Output.sibling(of: url, suffix: "converted", ext: format.ext)
            try await write(image, format: format, to: destination, metadata: sourceMetadata)
            written.append(destination)
            progress(Double(index + 1) / Double(urls.count))
        }
        return JobResult(message: written.count == 1 ? "Image converted" : "\(written.count) images converted", urls: written)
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
        var written: [URL] = []
        var totalBefore = 0
        var totalAfter = 0
        for (index, url) in urls.enumerated() {
            try Task.checkCancellation()
            let image = try load(url)
            let data: Data
            if let targetBytes {
                data = try compressToTarget(image, targetBytes: targetBytes, maxPixelSize: maxPixelSize).data
            } else {
                data = try compressedData(image, quality: quality, maxPixelSize: maxPixelSize)
            }
            totalBefore += ((try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize) ?? 0
            totalAfter += data.count
            let destination = Output.sibling(of: url, suffix: "compressed", ext: ImageFormat.jpg.ext)
            try await Output.write(to: destination) { temp in try data.write(to: temp, options: .atomic) }
            written.append(destination)
            progress(Double(index + 1) / Double(urls.count))
        }
        let detail = "\(ByteCountFormatter.string(fromByteCount: Int64(totalBefore), countStyle: .file)) → \(ByteCountFormatter.string(fromByteCount: Int64(totalAfter), countStyle: .file))"
        return JobResult(message: written.count == 1 ? "Image compressed" : "\(written.count) images compressed", detail: detail, urls: written)
    }

    static func resizeAndWrite(_ urls: [URL], maxDimension: Int?, exact: CGSize? = nil, mode: ResizeMode = .fit,
                               suffix: String, progress: @escaping @Sendable (Double) -> Void) async throws -> JobResult {
        var written: [URL] = []
        for (index, url) in urls.enumerated() {
            try Task.checkCancellation()
            var image = try load(url)
            if let exact { image = try resizedExact(image, width: Int(exact.width), height: Int(exact.height), mode: mode) }
            else if let maxDimension { image = try resized(image, maxDimension: maxDimension) }
            let sourceMetadata = cleanedMetadata((try? metadata(from: url)) ?? [:], stripAll: false)
            let format = imageFormat(forFileExtension: url.pathExtension)
            let destination = Output.sibling(of: url, suffix: suffix, ext: format.ext)
            try await write(image, format: format, to: destination, metadata: sourceMetadata)
            written.append(destination)
            progress(Double(index + 1) / Double(urls.count))
        }
        return JobResult(message: written.count == 1 ? "Image resized" : "\(written.count) images resized", urls: written)
    }

    static func writePDF(images: [CGImage], to destination: URL) async throws {
        guard !images.isEmpty else { throw ToolError("Choose at least one image.") }
        try await Output.write(to: destination) { temp in
            let first = images[0]
            var mediaBox = CGRect(x: 0, y: 0, width: first.width, height: first.height)
            guard let context = CGContext(temp as CFURL, mediaBox: &mediaBox, nil) else {
                throw ToolError("The PDF could not be created.")
            }
            for image in images {
                try Task.checkCancellation()
                let flattened = try flattenOnWhite(image)
                var box = CGRect(x: 0, y: 0, width: flattened.width, height: flattened.height)
                let boxData = withUnsafeBytes(of: &box) { Data($0) }
                context.beginPDFPage([kCGPDFContextMediaBox as String: boxData] as CFDictionary)
                context.draw(flattened, in: box)
                context.endPDFPage()
            }
            context.closePDF()
        }
    }

    static func convertToPDF(urls: [URL], progress: @escaping @Sendable (Double) -> Void) async throws -> JobResult {
        var images: [CGImage] = []
        for (index, url) in urls.enumerated() {
            try Task.checkCancellation()
            images.append(try load(url))
            progress(Double(index + 1) / Double(urls.count + 1))
        }
        guard let first = urls.first else { throw ToolError("Choose at least one image.") }
        let destination = Output.sibling(of: first, suffix: "images", ext: "pdf")
        try await writePDF(images: images, to: destination)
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

    static func addBackground(_ image: CGImage, colorHex: String, gradientHex: String?, padding: Int,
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
        if let gradientHex {
            let colors = [cgColor(colorHex), cgColor(gradientHex)] as CFArray
            if let gradient = CGGradient(colorsSpace: context.colorSpace, colors: colors, locations: [0, 1]) {
                context.drawLinearGradient(gradient, start: CGPoint(x: 0, y: bounds.maxY), end: CGPoint(x: 0, y: 0), options: [])
            } else {
                context.setFillColor(cgColor(colorHex)); context.fill(bounds)
            }
        } else {
            context.setFillColor(cgColor(colorHex)); context.fill(bounds)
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

    static func collage(_ images: [CGImage], layout: CollageLayout, spacing: Int, backgroundHex: String = "#FFFFFF") throws -> CGImage {
        guard !images.isEmpty else { throw ToolError("Choose at least one image.") }
        let gap = max(0, spacing)
        let count = images.count
        let cell = 1000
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
        let context = try bitmapContext(width: width, height: height, colorSpace: images[0].colorSpace)
        var digits = backgroundHex.hasPrefix("#") ? String(backgroundHex.dropFirst()) : backgroundHex
        if digits.count != 6 { digits = "FFFFFF" }
        let n = UInt32(digits, radix: 16) ?? 0xFFFFFF
        context.setFillColor(CGColor(srgbRed: CGFloat(n >> 16 & 255) / 255, green: CGFloat(n >> 8 & 255) / 255, blue: CGFloat(n & 255) / 255, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))

        func drawAspectFill(_ image: CGImage, in rect: CGRect) {
            let scale = max(rect.width / CGFloat(image.width), rect.height / CGFloat(image.height))
            let size = CGSize(width: CGFloat(image.width) * scale, height: CGFloat(image.height) * scale)
            let draw = CGRect(x: rect.midX - size.width / 2, y: rect.midY - size.height / 2, width: size.width, height: size.height)
            context.saveGState()
            context.clip(to: rect)
            context.draw(image, in: draw)
            context.restoreGState()
        }

        if layout == .mosaic, count > 1 {
            drawAspectFill(images[0], in: CGRect(x: 0, y: 0, width: CGFloat(cell), height: CGFloat(height)))
            for index in 1..<count {
                let row = index - 1
                let y = CGFloat(height - (row + 1) * cell - row * gap)
                drawAspectFill(images[index], in: CGRect(x: CGFloat(cell + gap), y: y, width: CGFloat(cell), height: CGFloat(cell)))
            }
        } else {
            for (index, image) in images.enumerated() {
                let column = index % columns
                let row = index / columns
                let x = CGFloat(column * (cell + gap))
                let y = CGFloat(height - (row + 1) * cell - row * gap)
                drawAspectFill(image, in: CGRect(x: x, y: y, width: CGFloat(cell), height: CGFloat(cell)))
            }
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
