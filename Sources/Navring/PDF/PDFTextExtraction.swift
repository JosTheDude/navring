import AppKit
import PDFKit
import Vision

struct PDFTextRun {
    var text: String
    var fontName: String
    var fontSize: CGFloat
    var colorHex: String
}

struct PDFTextLine {
    var text: String
    var bounds: CGRect
    var runs: [PDFTextRun]
}

struct PDFWord {
    var text: String
    var bounds: CGRect
}

struct OCRTextLine {
    var text: String
    var bounds: CGRect
}

enum PDFTextExtraction {
    static func lines(on page: PDFPage) -> [PDFTextLine] {
        let count = page.numberOfCharacters
        guard count > 0, let selection = page.selection(for: NSRange(location: 0, length: count)) else { return [] }
        let lineSelections = selection.selectionsByLine()
        var result: [PDFTextLine] = []
        for lineSelection in lineSelections {
            guard let rawText = lineSelection.string?.trimmingCharacters(in: .whitespacesAndNewlines), !rawText.isEmpty else { continue }
            let bounds = PDFGeometry.displayRect(lineSelection.bounds(for: page), on: page)
            var runs: [PDFTextRun] = []
            if let attributed = lineSelection.attributedString {
                attributed.enumerateAttributes(in: NSRange(location: 0, length: attributed.length)) { attributes, range, _ in
                    guard range.length > 0, range.location >= 0, NSMaxRange(range) <= attributed.length else { return }
                    let text = attributed.attributedSubstring(from: range).string
                    let font = attributes[.font] as? NSFont
                    let color = attributes[.foregroundColor] as? NSColor
                    runs.append(PDFTextRun(
                        text: text,
                        fontName: font?.familyName ?? font?.fontName ?? "Helvetica",
                        fontSize: font?.pointSize ?? 11,
                        colorHex: color?.hexRGB ?? "000000"
                    ))
                }
            }
            if runs.isEmpty {
                runs = [PDFTextRun(text: rawText, fontName: "Helvetica", fontSize: 11, colorHex: "000000")]
            }
            result.append(PDFTextLine(text: rawText, bounds: bounds, runs: runs))
        }
        return result.sorted { lhs, rhs in
            if abs(lhs.bounds.maxY - rhs.bounds.maxY) > 2 { return lhs.bounds.maxY > rhs.bounds.maxY }
            return lhs.bounds.minX < rhs.bounds.minX
        }
    }

    static func words(on page: PDFPage) -> [PDFWord] {
        let count = page.numberOfCharacters
        guard count > 0, let selection = page.selection(for: NSRange(location: 0, length: count)) else { return [] }
        var result: [PDFWord] = []
        for lineSelection in selection.selectionsByLine() {
            guard lineSelection.numberOfTextRanges(on: page) > 0,
                  let lineText = lineSelection.string else { continue }
            let lineRange = lineSelection.range(at: 0, on: page)
            let nsText = lineText as NSString
            var search = 0
            while search < nsText.length {
                while search < nsText.length, CharacterSet.whitespacesAndNewlines.containsUnicodeScalar(nsText.character(at: search)) { search += 1 }
                guard search < nsText.length else { break }
                var end = search
                while end < nsText.length, !CharacterSet.whitespacesAndNewlines.containsUnicodeScalar(nsText.character(at: end)) { end += 1 }
                let global = NSRange(location: lineRange.location + search, length: end - search)
                if let wordSelection = page.selection(for: global) {
                    let bounds = PDFGeometry.displayRect(wordSelection.bounds(for: page), on: page)
                    result.append(PDFWord(text: nsText.substring(with: NSRange(location: search, length: end - search)), bounds: bounds))
                }
                search = end
            }
        }
        return result
    }

    static func ocrLines(on page: PDFPage, dpi: CGFloat = 200) -> [OCRTextLine] {
        guard let cg = PDFRenderer.cgImage(of: page, dpi: dpi) else { return [] }
        var recognized: [OCRTextLine] = []
        let request = VNRecognizeTextRequest { request, _ in
            guard let observations = request.results as? [VNRecognizedTextObservation] else { return }
            let size = PDFGeometry.displaySize(for: page)
            for observation in observations {
                guard let candidate = observation.topCandidates(1).first else { continue }
                let box = observation.boundingBox
                let rect = CGRect(x: box.minX * size.width,
                                  y: box.minY * size.height,
                                  width: box.width * size.width,
                                  height: box.height * size.height)
                recognized.append(OCRTextLine(text: candidate.string, bounds: rect))
            }
        }
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = true
        let handler = VNImageRequestHandler(cgImage: cg, options: [:])
        try? handler.perform([request])
        return recognized.sorted { lhs, rhs in
            if abs(lhs.bounds.maxY - rhs.bounds.maxY) > 2 { return lhs.bounds.maxY > rhs.bounds.maxY }
            return lhs.bounds.minX < rhs.bounds.minX
        }
    }
}

private extension CharacterSet {
    func containsUnicodeScalar(_ scalar: UInt16) -> Bool {
        guard let value = UnicodeScalar(scalar) else { return false }
        return contains(value)
    }
}
