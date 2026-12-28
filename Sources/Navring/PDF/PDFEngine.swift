import AppKit
import PDFKit

struct PDFOrganizePage {
    var sourceIndex: Int
    var rotation: Int
}

enum PDFEngine {
    static func merge(_ inputs: [URL], destination: URL, password: String? = nil, progress: (Double) -> Void = { _ in }) throws {
        guard inputs.count >= 2 else { throw ToolError("Merge needs two or more PDFs") }
        let merged = PDFDocument()
        for (inputIndex, input) in inputs.enumerated() {
            try throwIfCancelled()
            let document = try PDFOpen.document(at: input, password: password)
            for pageIndex in 0..<document.pageCount {
                guard let page = document.page(at: pageIndex)?.copy() as? PDFPage else {
                    throw ToolError("A page in \(input.lastPathComponent) could not be read")
                }
                merged.insert(page, at: merged.pageCount)
            }
            progress(Double(inputIndex + 1) / Double(inputs.count))
        }
        guard merged.pageCount > 0 else { throw ToolError("Those PDFs have no pages") }
        try write(merged, to: destination, options: protection(password))
    }

    static func split(_ source: URL, mode: PDFSplitMode, password: String? = nil, progress: (Double) -> Void = { _ in }) throws -> [URL] {
        let document = try PDFOpen.document(at: source, password: password)
        let pageCount = document.pageCount
        guard pageCount > 0 else { throw ToolError("That PDF has no pages") }

        switch mode {
        case .everyPage:
            return try inOutputFolder(for: source, suffix: "pages") { folder in
                var urls: [URL] = []
                for index in 0..<pageCount {
                    try throwIfCancelled()
                    let url = folder.appendingPathComponent("page \(index + 1).pdf")
                    try write(document, pages: [index], to: url, password: password)
                    urls.append(url)
                    progress(Double(index + 1) / Double(pageCount))
                }
                return urls
            }

        case .everyN(let n):
            guard n > 0 else { throw ToolError("Enter a page count of 1 or more") }
            return try inOutputFolder(for: source, suffix: "parts") { folder in
                var urls: [URL] = []
                var start = 0
                var part = 1
                let total = Int(ceil(Double(pageCount) / Double(n)))
                while start < pageCount {
                    try throwIfCancelled()
                    let end = min(pageCount, start + n)
                    let url = folder.appendingPathComponent("part \(part).pdf")
                    try write(document, pages: Array(start..<end), to: url, password: password)
                    urls.append(url)
                    part += 1
                    start = end
                    progress(Double(part - 1) / Double(total))
                }
                return urls
            }

        case .ranges(let text):
            let ranges = try parseRanges(text, pageCount: pageCount)
            return try inOutputFolder(for: source, suffix: "ranges") { folder in
                var urls: [URL] = []
                for (offset, range) in ranges.enumerated() {
                    try throwIfCancelled()
                    let name = range.count == 1 ? "page \(range[0] + 1).pdf" : "pages \(range[0] + 1)-\(range.last! + 1).pdf"
                    let url = folder.appendingPathComponent(name)
                    try write(document, pages: range, to: url, password: password)
                    urls.append(url)
                    progress(Double(offset + 1) / Double(ranges.count))
                }
                return urls
            }

        case .choose(let pages):
            let zeroBased = try validateChosenPages(pages, pageCount: pageCount)
            let destination = Output.sibling(of: source, suffix: "extracted")
            try write(document, pages: zeroBased, to: destination, password: password)
            progress(1)
            return [destination]
        }
    }

    static func organize(_ source: URL, pages: [PDFOrganizePage], destination: URL, password: String? = nil) throws {
        let document = try PDFOpen.document(at: source, password: password)
        guard !pages.isEmpty else { throw ToolError("At least one page must stay in the PDF") }
        let output = PDFDocument()
        output.documentAttributes = document.documentAttributes
        for edit in pages {
            guard edit.sourceIndex >= 0, edit.sourceIndex < document.pageCount,
                  let page = document.page(at: edit.sourceIndex)?.copy() as? PDFPage else {
                throw ToolError("One of the pages could not be read")
            }
            page.rotation = PDFGeometry.normalizedRotation(page.rotation + edit.rotation)
            output.insert(page, at: output.pageCount)
        }
        try write(output, to: destination, options: protection(password))
    }

    static func copyText(from source: URL, password: String? = nil) throws -> String {
        let document = try PDFOpen.document(at: source, password: password)
        guard let text = document.string, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw ToolError("No selectable text was found")
        }
        return text
    }

    static func saveText(from source: URL, destination: URL, password: String? = nil) throws {
        let text = try copyText(from: source, password: password)
        try writeData(Data(text.utf8), to: destination)
    }

    static func convertToImages(_ source: URL, format: PDFImageFormat, dpi: CGFloat = 200, password: String? = nil, progress: (Double) -> Void = { _ in }) throws -> [URL] {
        let document = try PDFOpen.document(at: source, password: password)
        guard document.pageCount > 0 else { throw ToolError("That PDF has no pages") }
        func render(_ index: Int, to url: URL) throws -> URL {
            try throwIfCancelled()
            guard let page = document.page(at: index),
                  let data = PDFRenderer.bitmapData(of: page, format: format, dpi: dpi) else {
                throw ToolError("Page \(index + 1) could not be rendered")
            }
            try writeData(data, to: url)
            progress(Double(index + 1) / Double(document.pageCount))
            return url
        }
        guard document.pageCount > 1 else { return [try render(0, to: Output.sibling(of: source, ext: format.fileExtension))] }
        return try inOutputFolder(for: source, suffix: format.rawValue.uppercased()) { folder in
            try (0..<document.pageCount).map { try render($0, to: folder.appendingPathComponent("page \($0 + 1).\(format.fileExtension)")) }
        }
    }

    static func compress(_ source: URL, destination: URL, quality: PDFCompressQuality, password: String? = nil, progress: (Double) -> Void = { _ in }) throws {
        let document = try PDFOpen.document(at: source, password: password)
        // Only scans are replaced; every other page stays put so bookmarks and form fields survive
        for index in 0..<document.pageCount {
            try throwIfCancelled()
            if quality == .smallest, let page = document.page(at: index), isScanOnly(page), let image = PDFRenderer.image(of: page, dpi: 144) {
                let options: [PDFPage.ImageInitializationOption: Any] = [
                    .mediaBox: NSValue(rect: CGRect(origin: .zero, size: PDFGeometry.displaySize(for: page))),
                    .upscaleIfSmaller: true,
                    .compressionQuality: 0.42,
                ]
                if let imagePage = PDFPage(image: image, options: options) {
                    document.removePage(at: index)
                    document.insert(imagePage, at: index)
                }
            }
            progress(Double(index + 1) / Double(max(1, document.pageCount)) * 0.7)
        }

        var options: [PDFDocumentWriteOption: Any] = [.saveImagesAsJPEGOption: true]
        if quality != .high { options[.optimizeImagesForScreenOption] = true }

        let temp = Output.temporary(ext: destination.pathExtension)
        defer { try? FileManager.default.removeItem(at: temp) }
        guard document.write(to: temp, withOptions: options) else { throw ToolError("The compressed PDF could not be written") }
        progress(0.9)
        let before = (try? source.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
        let after = (try? temp.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
        guard before == 0 || after < before else {
            throw ToolError("This PDF is already as small as this tool can make it")
        }
        guard !FileManager.default.fileExists(atPath: destination.path) else { throw ToolError("A file with that name already exists") }
        try FileManager.default.moveItem(at: temp, to: destination)
        progress(1)
    }

    static func makeSearchable(_ source: URL, destination: URL, password: String? = nil, progress: (Double) -> Void = { _ in }) throws {
        let document = try PDFOpen.document(at: source, password: password)
        struct Geometry {
            var rotation: Int
            var cropBox: CGRect
        }
        var originalGeometry: [Geometry] = []
        for index in 0..<document.pageCount {
            guard let page = document.page(at: index) else { continue }
            originalGeometry.append(Geometry(rotation: page.rotation, cropBox: page.bounds(for: .cropBox)))
            // Quartz OCR places hidden text incorrectly when it has to undo a page rotation.
            // Recognize the page upright, then put the rotation back before the final write.
            page.rotation = 0
        }
        progress(0.2)
        let ocrtemp = Output.temporary(ext: "pdf")
        defer { try? FileManager.default.removeItem(at: ocrtemp) }
        guard document.write(to: ocrtemp, withOptions: [.saveTextFromOCROption: true]),
              let ocred = try? PDFOpen.document(at: ocrtemp, password: password) else {
            throw ToolError("The searchable PDF could not be written")
        }
        progress(0.75)
        for (index, geometry) in originalGeometry.enumerated() {
            guard let page = ocred.page(at: index) else { continue }
            page.rotation = geometry.rotation
            page.setBounds(geometry.cropBox, for: .cropBox)
        }
        try write(ocred, to: destination)
        progress(1)
    }

    static func lock(_ source: URL, destination: URL, password: String) throws {
        guard !password.isEmpty else { throw ToolError("Enter a password") }
        let document = try PDFOpen.document(at: source)
        try write(document, to: destination, options: protection(password))
    }

    /// Pages copied out of a protected PDF lose its encryption, so a rebuilt copy gets the same password again.
    private static func protection(_ password: String?) throws -> [PDFDocumentWriteOption: Any]? {
        guard let password, !password.isEmpty else { return nil }
        guard password.canBeConverted(to: .ascii) else { throw ToolError("This Mac's PDF writer supports ASCII passwords only") }
        var options: [PDFDocumentWriteOption: Any] = [
            .ownerPasswordOption: password,
            .userPasswordOption: password,
        ]
        // Quartz's public writer tops out at 128-bit AES on this platform; ask for it explicitly.
        options[PDFDocumentWriteOption(rawValue: "kCGPDFContextEncryptionKeyLength")] = 128
        return options
    }

    static func unlock(_ source: URL, destination: URL, password: String) throws {
        let document = try PDFOpen.document(at: source, password: password)
        let rebuilt = PDFDocument()
        rebuilt.documentAttributes = document.documentAttributes
        for index in 0..<document.pageCount {
            guard let page = document.page(at: index)?.copy() as? PDFPage else {
                throw ToolError("A page could not be copied")
            }
            rebuilt.insert(page, at: rebuilt.pageCount)
        }
        try write(rebuilt, to: destination)
    }

    static func addPageNumbers(_ source: URL, destination: URL, position: PDFPageNumberPosition = .bottomRight, startAt: Int = 1, password: String? = nil) throws {
        let document = try PDFOpen.document(at: source, password: password)
        for index in 0..<document.pageCount {
            guard let page = document.page(at: index) else { continue }
            let size = PDFGeometry.displaySize(for: page)
            let width: CGFloat = 54, height: CGFloat = 20, margin: CGFloat = 24
            let x: CGFloat
            switch position {
            case .bottomLeft, .topLeft: x = margin
            case .bottomCenter, .topCenter: x = (size.width - width) / 2
            case .bottomRight, .topRight: x = size.width - width - margin
            }
            let y = switch position {
            case .bottomLeft, .bottomCenter, .bottomRight: margin
            case .topLeft, .topCenter, .topRight: size.height - margin - height
            }
            let displayRect = CGRect(x: x, y: y, width: width, height: height)
            let pageRect = PDFGeometry.pageRect(displayRect, on: page)
            let annotation = PDFAnnotation(bounds: pageRect, forType: PDFAnnotationSubtype(rawValue: "/FreeText"), withProperties: [:])
            annotation.contents = "\(startAt + index)"
            annotation.font = NSFont.systemFont(ofSize: 10)
            annotation.fontColor = NSColor(white: 0.4, alpha: 1) // fixed: a system colour turns white in Dark Mode
            annotation.color = NSColor.clear
            annotation.alignment = .center
            page.addAnnotation(annotation)
        }
        try write(document, to: destination, options: [.burnInAnnotationsOption: true])
    }

    static func parseRanges(_ text: String, pageCount: Int) throws -> [[Int]] {
        var ranges: [[Int]] = []
        for piece in text.split(separator: ",").map({ $0.trimmingCharacters(in: .whitespaces) }) where !piece.isEmpty {
            if let dash = piece.firstIndex(of: "-") {
                let firstText = String(piece[..<dash]), lastText = String(piece[piece.index(after: dash)...])
                guard let first = Int(firstText), let last = Int(lastText), first > 0, last >= first, last <= pageCount else {
                    throw ToolError("Use ranges such as 1-3, 5")
                }
                ranges.append(Array((first - 1)..<last))
            } else {
                guard let page = Int(piece), page > 0, page <= pageCount else {
                    throw ToolError("Use ranges such as 1-3, 5")
                }
                ranges.append([page - 1])
            }
        }
        guard !ranges.isEmpty else { throw ToolError("Enter at least one page or range") }
        return ranges
    }

    static func isScanOnly(_ page: PDFPage) -> Bool {
        let text = page.string?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return text.isEmpty && PDFImageExtractor.pageHasImages(page)
    }

    private static func validateChosenPages(_ pages: [Int], pageCount: Int) throws -> [Int] {
        let unique = Array(Set(pages)).sorted()
        guard !unique.isEmpty, unique.allSatisfy({ $0 > 0 && $0 <= pageCount }) else {
            throw ToolError("Choose pages between 1 and \(pageCount)")
        }
        return unique.map { $0 - 1 }
    }

    private static func write(_ sourceDocument: PDFDocument, pages indexes: [Int], to destination: URL, password: String?) throws {
        let output = PDFDocument()
        output.documentAttributes = sourceDocument.documentAttributes
        for index in indexes {
            guard index >= 0, index < sourceDocument.pageCount,
                  let page = sourceDocument.page(at: index)?.copy() as? PDFPage else {
                throw ToolError("A page could not be copied")
            }
            output.insert(page, at: output.pageCount)
        }
        try write(output, to: destination, options: protection(password))
    }

    /// Makes a new folder and takes it away again if the work fails or is cancelled.
    private static func inOutputFolder(for source: URL, suffix: String, _ body: (URL) throws -> [URL]) throws -> [URL] {
        let base = source.deletingPathExtension().lastPathComponent + " " + suffix
        let folder = Output.free(in: Output.folder(for: source), base: base, ext: "")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        do { return try body(folder) } catch {
            try? FileManager.default.removeItem(at: folder)
            throw error
        }
    }

    static func write(_ document: PDFDocument, to destination: URL, options: [PDFDocumentWriteOption: Any]? = nil) throws {
        guard !FileManager.default.fileExists(atPath: destination.path) else { throw ToolError("A file with that name already exists") }
        let temp = Output.temporary(ext: destination.pathExtension)
        defer { try? FileManager.default.removeItem(at: temp) }
        guard document.write(to: temp, withOptions: options) else { throw ToolError("The PDF could not be written") }
        try FileManager.default.moveItem(at: temp, to: destination)
    }

    static func writeData(_ data: Data, to destination: URL) throws {
        guard !FileManager.default.fileExists(atPath: destination.path) else { throw ToolError("A file with that name already exists") }
        let temp = Output.temporary(ext: destination.pathExtension)
        defer { try? FileManager.default.removeItem(at: temp) }
        try data.write(to: temp)
        try FileManager.default.moveItem(at: temp, to: destination)
    }

    private static func throwIfCancelled() throws {
        if Task.isCancelled { throw CancellationError() }
    }
}
