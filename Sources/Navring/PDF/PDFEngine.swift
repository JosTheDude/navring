import AppKit
import PDFKit

struct PDFOrganizePage {
    var sourceIndex: Int
    var rotation: Int
}

enum PDFEngine {
    static func merge(_ inputs: [URL], destination: URL, password: String? = nil, progress: (Double) -> Void = { _ in }) throws {
        guard inputs.count >= 2 else { throw ToolError("Merge needs two or more PDFs") }
        let files = try inputs.map(PDFInput.init)
        let outputProtection = try protectionOptions(for: files, password: password)
        let merged = PDFDocument()
        for (inputIndex, input) in files.enumerated() {
            try throwIfCancelled()
            let document = try input.document(password: password)
            for pageIndex in 0..<document.pageCount {
                try throwIfCancelled()
                guard let page = document.page(at: pageIndex)?.copy() as? PDFPage else {
                    throw ToolError("A page in \(input.url.lastPathComponent) could not be read")
                }
                merged.insert(page, at: merged.pageCount)
            }
            progress(Double(inputIndex + 1) / Double(inputs.count))
        }
        guard merged.pageCount > 0 else { throw ToolError("Those PDFs have no pages") }
        try throwIfCancelled()
        try write(merged, to: destination, options: outputProtection)
    }

    static func split(_ source: URL, mode: PDFSplitMode, password: String? = nil, progress: (Double) -> Void = { _ in }) throws -> [URL] {
        let input = try PDFInput(source)
        let document = try input.document(password: password)
        let outputProtection = try protectionOptions(for: [input], password: password)
        let pageCount = document.pageCount
        guard pageCount > 0 else { throw ToolError("That PDF has no pages") }

        switch mode {
        case .everyPage:
            return try inOutputFolder(for: source, suffix: "pages") { folder in
                var urls: [URL] = []
                for index in 0..<pageCount {
                    try throwIfCancelled()
                    let url = Output.free(in: folder, base: "page \(index + 1)", ext: "pdf")
                    try write(document, pages: [index], to: url, options: outputProtection)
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
                    let url = Output.free(in: folder, base: "part \(part)", ext: "pdf")
                    try write(document, pages: Array(start..<end), to: url, options: outputProtection)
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
                    let last = range.last ?? (range[0] + 1)
                    let base = range.count == 1 ? "page \(range[0] + 1)" : "pages \(range[0] + 1)-\(last + 1)"
                    let url = Output.free(in: folder, base: base, ext: "pdf")
                    try write(document, pages: range, to: url, options: outputProtection)
                    urls.append(url)
                    progress(Double(offset + 1) / Double(ranges.count))
                }
                return urls
            }

        case .choose(let pages):
            let zeroBased = try validateChosenPages(pages, pageCount: pageCount)
            let destination = Output.sibling(of: source, suffix: "extracted")
            try write(document, pages: zeroBased, to: destination, options: outputProtection)
            progress(1)
            return [destination]
        }
    }

    /// `opened` is what the person arranged on screen. The file itself may have changed since.
    static func organize(_ source: URL, pages: [PDFOrganizePage], destination: URL, password: String? = nil, opened: PDFInput? = nil) throws {
        let input = try opened ?? PDFInput(source)
        let document = try input.document(password: password)
        let outputProtection = try protectionOptions(for: [input], password: password)
        guard !pages.isEmpty else { throw ToolError("At least one page must stay in the PDF") }
        let output = PDFDocument()
        output.documentAttributes = document.documentAttributes
        for edit in pages {
            try throwIfCancelled()
            guard edit.sourceIndex >= 0, edit.sourceIndex < document.pageCount,
                  let page = document.page(at: edit.sourceIndex)?.copy() as? PDFPage else {
                throw ToolError("One of the pages could not be read")
            }
            page.rotation = PDFGeometry.normalizedRotation(page.rotation + edit.rotation)
            output.insert(page, at: output.pageCount)
        }
        try throwIfCancelled()
        try write(output, to: destination, options: outputProtection)
    }

    static func copyText(from source: URL, password: String? = nil) throws -> String {
        let document = try PDFOpen.document(at: source, password: password)
        try requireCopyingAllowed(document, source: source)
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
        try requireCopyingAllowed(document, source: source)
        guard document.pageCount > 0 else { throw ToolError("That PDF has no pages") }
        func render(_ index: Int, to url: URL) throws -> URL {
            try throwIfCancelled()
            // Without a pool the bitmap of every page stays in memory until the last one is done
            try autoreleasepool {
                guard let page = document.page(at: index),
                      let data = PDFRenderer.bitmapData(of: page, format: format, dpi: dpi) else {
                    throw ToolError("Page \(index + 1) could not be rendered")
                }
                try writeData(data, to: url)
            }
            progress(Double(index + 1) / Double(document.pageCount))
            return url
        }
        guard document.pageCount > 1 else { return [try render(0, to: Output.sibling(of: source, ext: format.fileExtension))] }
        return try inOutputFolder(for: source, suffix: format.rawValue.uppercased()) { folder in
            try (0..<document.pageCount).map { try render($0, to: folder.appendingPathComponent("page \($0 + 1).\(format.fileExtension)")) }
        }
    }

    static func compress(_ source: URL, destination: URL, quality: PDFCompressQuality, password: String? = nil, progress: (Double) -> Void = { _ in }) throws {
        let input = try PDFInput(source)
        let document = try input.document(password: password)
        // Only scans are replaced; every other page stays put so bookmarks and form fields survive
        for index in 0..<document.pageCount {
            try throwIfCancelled()
            autoreleasepool {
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
            }
            progress(Double(index + 1) / Double(max(1, document.pageCount)) * 0.7)
        }

        var options: [PDFDocumentWriteOption: Any] = [.saveImagesAsJPEGOption: true]
        if quality != .high { options[.optimizeImagesForScreenOption] = true }
        if let protection = try protectionOptions(for: [input], password: password) {
            options.merge(protection) { _, new in new }
        }

        let temp = Output.temporary(ext: destination.pathExtension)
        defer { try? FileManager.default.removeItem(at: temp) }
        guard document.write(to: temp, withOptions: options) else { throw ToolError("The compressed PDF could not be written") }
        progress(0.9)
        let before = input.data.count
        let after = (try? temp.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
        guard after < before else {
            throw ToolError("This PDF is already as small as this tool can make it")
        }
        guard !FileManager.default.fileExists(atPath: destination.path) else { throw ToolError("A file with that name already exists") }
        try throwIfCancelled()
        try FileManager.default.moveItem(at: temp, to: destination)
        progress(1)
    }

    static func makeSearchable(_ source: URL, destination: URL, password: String? = nil, progress: (Double) -> Void = { _ in }) throws {
        let input = try PDFInput(source)
        let document = try input.document(password: password)
        let outputProtection = try protectionOptions(for: [input], password: password)
        struct Geometry {
            var rotation: Int
            var cropBox: CGRect
        }
        var originalGeometry: [Geometry] = []
        for index in 0..<document.pageCount {
            try throwIfCancelled()
            guard let page = document.page(at: index) else { continue }
            originalGeometry.append(Geometry(rotation: page.rotation, cropBox: page.bounds(for: .cropBox)))
            // Quartz OCR places hidden text incorrectly when it has to undo a page rotation.
            // Recognize the page upright, then put the rotation back before the final write.
            page.rotation = 0
        }
        progress(0.2)
        try throwIfCancelled()
        let ocrtemp = Output.temporary(ext: "pdf")
        defer { try? FileManager.default.removeItem(at: ocrtemp) }
        guard document.write(to: ocrtemp, withOptions: [.saveTextFromOCROption: true]),
              let ocred = try? PDFOpen.document(at: ocrtemp, password: password) else {
            throw ToolError("The searchable PDF could not be written")
        }
        progress(0.75)
        for (index, geometry) in originalGeometry.enumerated() {
            try throwIfCancelled()
            guard let page = ocred.page(at: index) else { continue }
            page.rotation = geometry.rotation
            page.setBounds(geometry.cropBox, for: .cropBox)
        }
        try throwIfCancelled()
        try write(ocred, to: destination, options: outputProtection)
        progress(1)
    }

    static func lock(_ source: URL, destination: URL, password: String) throws {
        guard !password.isEmpty else { throw ToolError("Enter a password") }
        let document = try PDFOpen.document(at: source)
        try write(document, to: destination, options: encryption(password))
    }

    static func unlock(_ source: URL, destination: URL, password: String) throws {
        let document = try PDFOpen.document(at: source, password: password)
        guard document.permissionsStatus == .owner || !isRestricted(document) else {
            throw ToolError("Enter the owner password to unlock \(source.lastPathComponent)")
        }
        let rebuilt = PDFDocument()
        rebuilt.documentAttributes = document.documentAttributes
        for index in 0..<document.pageCount {
            try throwIfCancelled()
            guard let page = document.page(at: index)?.copy() as? PDFPage else {
                throw ToolError("A page could not be copied")
            }
            rebuilt.insert(page, at: rebuilt.pageCount)
        }
        try throwIfCancelled()
        try write(rebuilt, to: destination)
    }

    static func addPageNumbers(_ source: URL, destination: URL, position: PDFPageNumberPosition = .bottomRight, startAt: Int = 1, password: String? = nil) throws {
        let input = try PDFInput(source)
        let document = try input.document(password: password)
        let outputProtection = try protectionOptions(for: [input], password: password)
        for index in 0..<document.pageCount {
            try throwIfCancelled()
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
        var options: [PDFDocumentWriteOption: Any] = [.burnInAnnotationsOption: true]
        if let outputProtection { options.merge(outputProtection) { _, new in new } }
        try throwIfCancelled()
        try write(document, to: destination, options: options)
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

    static func requireCopyingAllowed(_ document: PDFDocument, source: URL) throws {
        guard document.allowsCopying else {
            throw ToolError("\(source.lastPathComponent) does not allow copying. Enter its owner password to copy its contents.")
        }
    }

    private static let everythingAllowed: UInt = 255

    /// Always false once the owner password is in: PDFKit then allows everything.
    static func isRestricted(_ document: PDFDocument) -> Bool {
        document.isEncrypted && document.accessPermissions.rawValue != everythingAllowed
    }

    /// Pages copied out of a protected PDF lose its encryption, so a rebuilt copy gets it again.
    /// A file with restrictions needs its owner password. One without them only needs the password that opens it.
    static func protectionOptions(for sources: [PDFInput], password: String?) throws -> [PDFDocumentWriteOption: Any]? {
        var isProtected = false
        var allOpenFreely = true
        var permissions = everythingAllowed
        for source in sources {
            let probe = try source.document()
            guard probe.isEncrypted else { continue }
            let document = try source.document(password: password)
            let isOwner = document.permissionsStatus == .owner
            guard isOwner || !isRestricted(document) else {
                throw ToolError("Enter the owner password for \(source.url.lastPathComponent) so the copy keeps its protection")
            }
            if !probe.isLocked {
                // Encrypted, but it opens without a password and allows everything: there is nothing to keep
                if !isOwner { continue }
                permissions &= probe.accessPermissions.rawValue
            } else {
                allOpenFreely = false
                if isOwner {
                    guard let original = storedPermissions(in: source.data) else {
                        throw ToolError("The restrictions on \(source.url.lastPathComponent) could not be read, so a copy cannot keep them. Unlock it first.")
                    }
                    permissions &= original
                }
            }
            isProtected = true
        }
        guard isProtected, let password else { return nil }
        return try encryption(password, opensFreely: allOpenFreely, permissions: permissions)
    }

    private static func encryption(_ password: String, opensFreely: Bool = false, permissions: UInt = everythingAllowed) throws -> [PDFDocumentWriteOption: Any] {
        guard password.canBeConverted(to: .ascii) else { throw ToolError("This Mac's PDF writer supports ASCII passwords only") }
        // macOS writes related permissions together: allowing form filling also reads back as allowing changes, and so on.
        // Leave out any that would allow more than the original did.
        let writtenAs: [UInt: UInt] = [1: 3, 2: 3, 4: 204, 8: 12, 16: 48, 32: 32, 64: 196, 128: 132]
        let kept = writtenAs.reduce(UInt(0)) { $1.value & ~permissions == 0 ? $0 | $1.key : $0 }
        return [
            .ownerPasswordOption: password,
            .userPasswordOption: opensFreely ? "" : password,
            PDFDocumentWriteOption(rawValue: "PDFDocumentAccessPermissionsOption"): kept,
            // Quartz's public writer tops out at 128-bit AES on this platform; ask for it explicitly.
            PDFDocumentWriteOption(rawValue: "kCGPDFContextEncryptionKeyLength"): 128,
        ]
    }

    /// PDFKit hides the original restrictions once the owner password is in, so they are read from the file itself.
    private static func storedPermissions(in data: Data) -> UInt? {
        func text(_ range: Range<Data.Index>, _ length: Int) -> String {
            String(decoding: data[range.lowerBound..<min(data.endIndex, range.lowerBound + length)], as: Unicode.ASCII.self)
        }
        func number(_ pattern: String, in text: String) -> String? {
            guard let match = text.range(of: pattern, options: .regularExpression) else { return nil }
            return text[match].split(whereSeparator: \.isWhitespace).dropFirst().joined(separator: " ")
        }
        var end = data.endIndex
        while let found = data.range(of: Data("/Encrypt".utf8), options: .backwards, in: data.startIndex..<end) {
            end = found.lowerBound
            guard let reference = number(#"^/Encrypt\s+\d+\s+\d+(?=\s+R)"#, in: text(found, 64)) else { continue }
            var start = data.startIndex
            while let object = data.range(of: Data("\(reference) obj".utf8), in: start..<data.endIndex) {
                start = object.upperBound
                if object.lowerBound > data.startIndex, (48...57).contains(data[object.lowerBound - 1]) { continue }
                guard let digits = number(#"/P\s+-?\d+"#, in: text(object, 4096)), let value = Int64(digits) else { continue }
                let bits = UInt32(truncatingIfNeeded: value)
                var result: UInt = 0
                for (bit, permission) in [(4, 1), (2048, 2), (8, 4), (1024, 8 | 4), (16, 16), (512, 32), (32, 64 | 4), (256, 128 | 4)] as [(UInt32, UInt)]
                where bits & bit != 0 { result |= permission }
                return result
            }
        }
        return nil
    }

    private static func validateChosenPages(_ pages: [Int], pageCount: Int) throws -> [Int] {
        let unique = Array(Set(pages)).sorted()
        guard !unique.isEmpty, unique.allSatisfy({ $0 > 0 && $0 <= pageCount }) else {
            throw ToolError("Choose pages between 1 and \(pageCount)")
        }
        return unique.map { $0 - 1 }
    }

    private static func write(_ sourceDocument: PDFDocument, pages indexes: [Int], to destination: URL, options: [PDFDocumentWriteOption: Any]?) throws {
        let output = PDFDocument()
        output.documentAttributes = sourceDocument.documentAttributes
        for index in indexes {
            try throwIfCancelled()
            guard index >= 0, index < sourceDocument.pageCount,
                  let page = sourceDocument.page(at: index)?.copy() as? PDFPage else {
                throw ToolError("A page could not be copied")
            }
            output.insert(page, at: output.pageCount)
        }
        try throwIfCancelled()
        try write(output, to: destination, options: options)
    }

    private static func inOutputFolder(for source: URL, suffix: String, _ body: (URL) throws -> [URL]) throws -> [URL] {
        let base = source.deletingPathExtension().lastPathComponent + " " + suffix
        let folder = Output.free(in: Output.folder(for: source), base: base, ext: "")
        var made: [URL] = []
        try Output.writeFolder(to: folder) { made = try body($0) }
        return made.map { folder.appendingPathComponent($0.lastPathComponent) }
    }

    static func write(_ document: PDFDocument, to destination: URL, options: [PDFDocumentWriteOption: Any]? = nil) throws {
        guard !FileManager.default.fileExists(atPath: destination.path) else { throw ToolError("A file with that name already exists") }
        let temp = Output.temporary(ext: destination.pathExtension)
        defer { try? FileManager.default.removeItem(at: temp) }
        guard document.write(to: temp, withOptions: options) else { throw ToolError("The PDF could not be written") }
        try throwIfCancelled()
        try FileManager.default.moveItem(at: temp, to: destination)
    }

    static func writeData(_ data: Data, to destination: URL) throws {
        guard !FileManager.default.fileExists(atPath: destination.path) else { throw ToolError("A file with that name already exists") }
        let temp = Output.temporary(ext: destination.pathExtension)
        defer { try? FileManager.default.removeItem(at: temp) }
        try data.write(to: temp)
        try throwIfCancelled()
        try FileManager.default.moveItem(at: temp, to: destination)
    }

    private static func throwIfCancelled() throws {
        if Task.isCancelled { throw CancellationError() }
    }
}
