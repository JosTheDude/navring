import CoreImage
import Foundation
import NaturalLanguage
import Vision

enum RedactionStyle: String, CaseIterable, Identifiable, Sendable {
    case solid, pixelate, blur
    var id: String { rawValue }
    var title: String {
        switch self {
        case .solid: "Solid"
        case .pixelate: "Pixelate"
        case .blur: "Blur"
        }
    }
}

enum SensitiveKind: String, Sendable {
    case face, name, phone, email, address, card, code, link, barcode, manual

    var title: String {
        switch self {
        case .face: "Face"
        case .name: "Name"
        case .phone: "Phone"
        case .email: "Email"
        case .address: "Address"
        case .card: "Card number"
        case .code: "Code or key"
        case .link: "Link"
        case .barcode: "Barcode"
        case .manual: "Manual"
        }
    }
}

struct RedactionRegion: Identifiable, Equatable, Sendable {
    var id = UUID()
    /// Unit coordinates, origin at the image's top left.
    var rect: CGRect
    var kind: SensitiveKind
    var text: String
    var style: RedactionStyle = .solid
    var enabled = true
}

struct SensitiveMatch: Equatable {
    var kind: SensitiveKind
    var text: String
    var range: NSRange
}

/// String-only sensitive-data classification. Keeping this separate lets the rules be tested
/// without Vision, image fixtures, the pasteboard or any application state.
enum PrivacyClassifier {
    static func matches(in text: String) -> [SensitiveMatch] {
        var found: [SensitiveMatch] = []
        let full = NSRange(text.startIndex..<text.endIndex, in: text)

        func addRegex(_ pattern: String, kind: SensitiveKind, options: NSRegularExpression.Options = []) {
            guard let regex = try? NSRegularExpression(pattern: pattern, options: options) else { return }
            for result in regex.matches(in: text, range: full) {
                guard let range = Range(result.range, in: text) else { continue }
                found.append(SensitiveMatch(kind: kind, text: String(text[range]), range: result.range))
            }
        }

        addRegex(#"\b[A-Z0-9._%+-]+@[A-Z0-9.-]+\.[A-Z]{2,}\b"#, kind: .email, options: [.caseInsensitive])
        addRegex(#"\b(?:sk-|gh[pousr]_|github_pat_|xox[baprs]-|AKIA)[A-Za-z0-9_-]{12,}"#, kind: .code)
        addRegex(#"\b[A-F0-9]{32,}\b"#, kind: .code, options: [.caseInsensitive])
        addRegex(#"\b[A-Z0-9]{4,8}(?:-[A-Z0-9]{4,8}){2,}\b"#, kind: .code)
        addRegex(#"\b\d{6,8}\b"#, kind: .code)

        // Cards are not just digit count: a candidate only survives the Luhn checksum.
        // An expiry date or security code may follow the number, so every stretch of whole digit groups is tried.
        if let runs = try? NSRegularExpression(pattern: #"\b\d(?:[ -]?\d){12,}\b"#) {
            for run in runs.matches(in: text, range: full).compactMap({ Range($0.range, in: text) }) {
                let groups = text[run].split { !$0.isNumber }
                var first = 0
                while first < groups.count {
                    let last = (first..<min(first + 19, groups.count)).last { luhn(groups[first...$0].joined()) }
                    if let last {
                        let range = groups[first].startIndex..<groups[last].endIndex
                        found.append(SensitiveMatch(kind: .card, text: String(text[range]), range: NSRange(range, in: text)))
                    }
                    first = (last ?? first) + 1
                }
            }
        }

        let detectorTypes: NSTextCheckingResult.CheckingType = [.phoneNumber, .link, .address]
        if let detector = try? NSDataDetector(types: detectorTypes.rawValue) {
            for result in detector.matches(in: text, range: full) {
                switch result.resultType {
                case .phoneNumber:
                    found.append(SensitiveMatch(kind: .phone, text: result.phoneNumber ?? nsString(text, result.range), range: result.range))
                case .link:
                    found.append(SensitiveMatch(kind: .link, text: result.url?.absoluteString ?? nsString(text, result.range), range: result.range))
                case .address:
                    let value = result.addressComponents?.values.joined(separator: " ")
                    if let value, !value.isEmpty {
                        found.append(SensitiveMatch(kind: .address, text: value, range: result.range))
                    } else {
                        found.append(SensitiveMatch(kind: .address, text: nsString(text, result.range), range: result.range))
                    }
                default: break
                }
            }
        }

        let tagger = NLTagger(tagSchemes: [.nameType])
        tagger.string = text
        tagger.enumerateTags(in: text.startIndex..<text.endIndex, unit: .word, scheme: .nameType,
                             options: [.omitWhitespace, .omitPunctuation, .joinNames]) { tag, range in
            if tag == .personalName {
                let ns = NSRange(range, in: text)
                found.append(SensitiveMatch(kind: .name, text: String(text[range]), range: ns))
            }
            return true
        }

        return deduplicated(found)
    }

    static func luhn(_ digits: String) -> Bool {
        guard digits.count >= 13, digits.count <= 19, digits.allSatisfy(\.isNumber) else { return false }
        var sum = 0
        for (index, character) in digits.reversed().enumerated() {
            guard var digit = Int(String(character)) else { return false }
            if index % 2 == 1 {
                digit *= 2
                if digit > 9 { digit -= 9 }
            }
            sum += digit
        }
        return sum % 10 == 0
    }

    private static func nsString(_ text: String, _ range: NSRange) -> String {
        guard let swiftRange = Range(range, in: text) else { return "" }
        return String(text[swiftRange])
    }

    private static func priority(_ kind: SensitiveKind) -> Int {
        switch kind {
        case .card: 0
        case .email: 1
        case .phone: 2
        case .link: 3
        case .code: 4
        case .address: 5
        case .name: 6
        case .barcode, .face, .manual: 7
        }
    }

    private static func deduplicated(_ matches: [SensitiveMatch]) -> [SensitiveMatch] {
        var accepted: [SensitiveMatch] = []
        for match in matches.sorted(by: { priority($0.kind) < priority($1.kind) || ($0.range.location < $1.range.location && priority($0.kind) == priority($1.kind)) }) {
            // Only what is covered already: a link with an email inside still has the rest of the link to hide, and an address the street beside its postcode
            let isCovered = accepted.contains { NSIntersectionRange($0.range, match.range) == match.range }
            if !isCovered, match.range.length > 0 { accepted.append(match) }
        }
        return accepted.sorted { $0.range.location < $1.range.location }
    }
}

enum PrivacyAnalyzer {
    static func analyze(_ image: CGImage) throws -> [RedactionRegion] {
        let faces = VNDetectFaceRectanglesRequest()
        let text = VNRecognizeTextRequest()
        text.recognitionLevel = .accurate
        text.usesLanguageCorrection = true
        let barcodes = VNDetectBarcodesRequest()
        let handler = VNImageRequestHandler(cgImage: image, options: [:])
        try handler.perform([faces, text, barcodes])

        var regions: [RedactionRegion] = []
        for face in faces.results ?? [] {
            regions.append(RedactionRegion(rect: expand(topLeftRect(fromVision: face.boundingBox), by: 0.12),
                                           kind: .face, text: "Face"))
        }

        for observation in text.results ?? [] {
            guard let candidate = observation.topCandidates(1).first else { continue }
            let string = candidate.string
            for match in PrivacyClassifier.matches(in: string) {
                var box = observation.boundingBox
                if let range = Range(match.range, in: string), let precise = try? candidate.boundingBox(for: range) {
                    box = precise.boundingBox
                }
                regions.append(RedactionRegion(rect: expand(topLeftRect(fromVision: box), by: 0.04),
                                               kind: match.kind, text: match.text))
            }
        }

        for barcode in barcodes.results ?? [] {
            let payload = barcode.payloadStringValue ?? "Barcode"
            regions.append(RedactionRegion(rect: expand(topLeftRect(fromVision: barcode.boundingBox), by: 0.06),
                                           kind: .barcode, text: payload))
        }
        return mergeDuplicateBoxes(regions)
    }

    static func topLeftRect(fromVision rect: CGRect) -> CGRect {
        CGRect(x: rect.minX, y: 1 - rect.maxY, width: rect.width, height: rect.height).integralClampedUnit
    }

    static func expand(_ rect: CGRect, by fraction: Double) -> CGRect {
        let dx = rect.width * CGFloat(fraction)
        let dy = rect.height * CGFloat(fraction)
        return rect.insetBy(dx: -dx, dy: -dy).integralClampedUnit
    }

    private static func mergeDuplicateBoxes(_ regions: [RedactionRegion]) -> [RedactionRegion] {
        var output: [RedactionRegion] = []
        for region in regions {
            if !output.contains(where: { $0.rect.intersection(region.rect).area / max($0.rect.union(region.rect).area, 0.0001) > 0.92 && $0.kind == region.kind }) {
                output.append(region)
            }
        }
        return output
    }
}

extension CGRect {
    var integralClampedUnit: CGRect {
        let unit = CGRect(x: 0, y: 0, width: 1, height: 1)
        return intersection(unit)
    }
    var area: CGFloat { width * height }
}

enum RedactionEngine {
    /// Re-renders the image with opaque replacement pixels. The original pixels are not copied
    /// through a mask or metadata: the result is a freshly rendered bitmap.
    static func apply(_ image: CGImage, regions: [RedactionRegion]) throws -> CGImage {
        let bounds = CGRect(x: 0, y: 0, width: image.width, height: image.height)
        var output = CIImage(cgImage: image).cropped(to: bounds)
        for region in regions where region.enabled {
            let topLeft = region.rect.integralClampedUnit
            guard topLeft.width > 0, topLeft.height > 0 else { continue }
            let rect = CGRect(x: topLeft.minX * bounds.width,
                              y: (1 - topLeft.minY - topLeft.height) * bounds.height,
                              width: topLeft.width * bounds.width,
                              height: topLeft.height * bounds.height).integral.intersection(bounds)
            guard rect.width >= 1, rect.height >= 1 else { continue }
            let replacement: CIImage
            switch region.style {
            case .solid:
                replacement = CIImage(color: CIColor(red: 0, green: 0, blue: 0, alpha: 1)).cropped(to: rect)
            case .pixelate:
                replacement = pixelated(rect, in: output, colorSpace: image.colorSpace)
            case .blur:
                let radius = max(14, min(rect.width, rect.height) / 5)
                replacement = filtered(rect, in: output, filter: "CIGaussianBlur", values: [kCIInputRadiusKey: radius])
            }
            output = try replacing(output, with: replacement, in: rect, bounds: bounds)
        }
        return try ImageEngine.render(output, colorSpace: image.colorSpace)
    }

    /// A binary mask chooses the replacement instead of alpha-compositing it over the original.
    private static func replacing(_ base: CIImage, with replacement: CIImage, in rect: CGRect, bounds: CGRect) throws -> CIImage {
        guard let filter = CIFilter(name: "CIBlendWithMask") else { throw ToolError("The redaction could not be rendered.") }
        let transparent = CIImage(color: CIColor(red: 0, green: 0, blue: 0, alpha: 0)).cropped(to: bounds)
        let mask = CIImage(color: CIColor(red: 1, green: 1, blue: 1, alpha: 1)).cropped(to: rect)
            .composited(over: transparent)
        filter.setValue(replacement, forKey: kCIInputImageKey)
        filter.setValue(base, forKey: kCIInputBackgroundImageKey)
        filter.setValue(mask, forKey: kCIInputMaskImageKey)
        guard let output = filter.outputImage else { throw ToolError("The redaction could not be rendered.") }
        return output.cropped(to: bounds)
    }

    private static func pixelated(_ rect: CGRect, in image: CIImage, colorSpace: CGColorSpace?) -> CIImage {
        let solid = CIImage(color: CIColor(red: 0, green: 0, blue: 0, alpha: 1)).cropped(to: rect)
        guard let source = try? ImageEngine.render(image.cropped(to: rect), colorSpace: colorSpace) else { return solid }
        let block = max(12, min(96, min(rect.width, rect.height) / 3))
        let smallWidth = max(1, Int(ceil(rect.width / block)))
        let smallHeight = max(1, Int(ceil(rect.height / block)))
        guard let smallContext = try? ImageEngine.bitmapContext(width: smallWidth, height: smallHeight, colorSpace: colorSpace),
              let outputContext = try? ImageEngine.bitmapContext(width: Int(rect.width), height: Int(rect.height), colorSpace: colorSpace) else { return solid }
        smallContext.interpolationQuality = .high
        smallContext.draw(source, in: CGRect(x: 0, y: 0, width: smallWidth, height: smallHeight))
        guard let small = smallContext.makeImage() else { return solid }
        // CIPixellate copies sample pixels unchanged; resampling averages every block instead.
        outputContext.setFillColor(CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 1))
        outputContext.fill(CGRect(x: 0, y: 0, width: rect.width, height: rect.height))
        outputContext.interpolationQuality = .none
        outputContext.draw(small, in: CGRect(x: 0, y: 0, width: rect.width, height: rect.height))
        guard let pixelated = outputContext.makeImage() else { return solid }
        return CIImage(cgImage: pixelated)
            .transformed(by: CGAffineTransform(translationX: rect.minX, y: rect.minY))
            .cropped(to: rect)
    }

    private static func filtered(_ rect: CGRect, in image: CIImage, filter name: String, values: [String: Any]) -> CIImage {
        // Extend the edge pixels outward: otherwise the filter fades to transparent at the edges and the original shows through
        let input = image.cropped(to: rect).clampedToExtent()
        // Never fall back to the original pixels
        let solid = CIImage(color: CIColor(red: 0, green: 0, blue: 0, alpha: 1)).cropped(to: rect)
        guard let filter = CIFilter(name: name) else { return solid }
        filter.setValue(input, forKey: kCIInputImageKey)
        for (key, value) in values { filter.setValue(value, forKey: key) }
        guard let output = filter.outputImage?.cropped(to: rect) else { return solid }
        return output.composited(over: solid)
    }

    static func encodeStripped(_ image: CGImage, format: ImageFormat, quality: Double = 0.9) throws -> Data {
        let encoded = try ImageEngine.encode(image, format: format, quality: quality, metadata: [:] as CFDictionary)
        switch format {
        case .jpg: return stripJPEGApplicationMetadata(encoded)
        case .png: return stripPNGAncillaryMetadata(encoded)
        case .heic, .tiff: return encoded
        }
    }

    static func writeStripped(_ image: CGImage, format: ImageFormat, to destination: URL) async throws {
        let data = try encodeStripped(image, format: format)
        try await Output.write(to: destination) { temp in try data.write(to: temp, options: .atomic) }
    }

    /// JPEG EXIF, XMP and thumbnails live in APPn/COM segments. ImageIO can synthesize an EXIF
    /// dimension block even when handed no metadata, so privacy output removes those segments itself.
    /// ICC colour-profile segments are kept because they describe pixel colour, not the person or device.
    private static func stripJPEGApplicationMetadata(_ data: Data) -> Data {
        let bytes = [UInt8](data)
        guard bytes.count > 4, bytes[0] == 0xFF, bytes[1] == 0xD8 else { return data }
        var output = Data([0xFF, 0xD8])
        var index = 2
        while index + 4 < bytes.count {
            guard bytes[index] == 0xFF else {
                output.append(contentsOf: bytes[index...])
                return output
            }
            var markerIndex = index + 1
            while markerIndex < bytes.count, bytes[markerIndex] == 0xFF { markerIndex += 1 }
            guard markerIndex < bytes.count else { break }
            let marker = bytes[markerIndex]
            if marker == 0xDA {
                output.append(contentsOf: bytes[index...])
                return output
            }
            if marker == 0xD9 || marker == 0x01 || (0xD0...0xD7).contains(marker) {
                output.append(contentsOf: bytes[index...markerIndex])
                index = markerIndex + 1
                continue
            }
            guard markerIndex + 2 < bytes.count else { break }
            let length = Int(bytes[markerIndex + 1]) << 8 | Int(bytes[markerIndex + 2])
            guard length >= 2 else { break }
            let end = markerIndex + 1 + length
            guard end <= bytes.count else { break }
            let isMetadata = marker == 0xFE || (0xE0...0xEF).contains(marker)
            let payloadStart = markerIndex + 3
            let isICC = marker == 0xE2 && payloadStart + 11 <= end &&
                bytes[payloadStart..<(payloadStart + 11)].elementsEqual(Array("ICC_PROFILE".utf8))
            if !isMetadata || isICC { output.append(contentsOf: bytes[index..<end]) }
            index = end
        }
        return output
    }

    private static func stripPNGAncillaryMetadata(_ data: Data) -> Data {
        let signature: [UInt8] = [137, 80, 78, 71, 13, 10, 26, 10]
        let bytes = [UInt8](data)
        guard bytes.count > signature.count + 12, Array(bytes.prefix(signature.count)) == signature else { return data }
        var output = Data(signature)
        var index = signature.count
        let critical: Set<String> = ["IHDR", "PLTE", "tRNS", "iCCP", "sRGB", "gAMA", "cHRM", "IDAT", "IEND"] // colour, not metadata
        while index + 12 <= bytes.count {
            let length = Int(bytes[index]) << 24 | Int(bytes[index + 1]) << 16 | Int(bytes[index + 2]) << 8 | Int(bytes[index + 3])
            let end = index + 12 + length
            guard length >= 0, end <= bytes.count else { break }
            let typeBytes = bytes[(index + 4)..<(index + 8)]
            let type = String(bytes: typeBytes, encoding: .ascii) ?? ""
            if critical.contains(type) { output.append(contentsOf: bytes[index..<end]) }
            index = end
        }
        return output
    }
}
