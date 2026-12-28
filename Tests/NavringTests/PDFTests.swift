import AppKit
import PDFKit
import Testing
import Foundation
@testable import Navring

@Suite struct PDFTests {
    @MainActor @Test func pdfItemIDsAndAcceptance() throws {
        func flatten(_ items: [RingItem]) -> [RingItem] { items + items.flatMap { flatten($0.children) } }
        let items = flatten(PDFModule.items)
        let ids = Set(items.map(\.id))
        for id in [
            "pdf.convert", "pdf.convert.jpg", "pdf.convert.png", "pdf.convert.word", "pdf.convert.excel",
            "pdf.convert.powerpoint", "pdf.convert.text", "pdf.merge", "pdf.split", "pdf.organize", "pdf.sign",
            "pdf.compress", "pdf.password", "pdf.unlock", "pdf.searchable", "pdf.pageNumbers", "pdf.copyText",
        ] {
            #expect(ids.contains(id), "missing \(id)")
        }
        let pdf = [URL(fileURLWithPath: "/tmp/a.pdf")]
        let two = [URL(fileURLWithPath: "/tmp/a.pdf"), URL(fileURLWithPath: "/tmp/b.pdf")]
        let nonPDF = [URL(fileURLWithPath: "/tmp/a.png")]
        #expect(items.first { $0.id == "pdf.merge" }?.accepts(two) == true)
        #expect(items.first { $0.id == "pdf.merge" }?.accepts(pdf) == false)
        #expect(items.first { $0.id == "pdf.convert" }?.accepts(nonPDF) == false)

        let area = try TempArea()
        let unlocked = area.file("unlocked.pdf")
        let locked = area.file("locked.pdf")
        try makeTextPDF(unlocked, pageText: ["acceptance"], table: false)
        try PDFEngine.lock(unlocked, destination: locked, password: "acceptance-test")
        #expect(items.first { $0.id == "pdf.password" }?.accepts([unlocked]) == true)
        #expect(items.first { $0.id == "pdf.password" }?.accepts([locked]) == false)
        #expect(items.first { $0.id == "pdf.unlock" }?.accepts([locked]) == true)
        #expect(items.first { $0.id == "pdf.unlock" }?.accepts([unlocked]) == false)
    }

    @Test func mergeSplitOrganizeAndCopyText() throws {
        let area = try TempArea()
        let first = area.file("first.pdf")
        let second = area.file("second.pdf")
        try makeTextPDF(first, pageText: ["alpha one", "alpha two"], table: false)
        try makeTextPDF(second, pageText: ["beta one"], table: false)

        let merged = area.file("merged.pdf")
        try PDFEngine.merge([first, second], destination: merged)
        let mergedDocument = try #require(PDFDocument(url: merged))
        #expect(mergedDocument.pageCount == 3)
        #expect(pdfText(mergedDocument).contains("alpha one"))
        #expect(pdfText(mergedDocument).contains("beta one"))

        let every = try PDFEngine.split(merged, mode: .everyPage)
        #expect(every.count == 3)
        for url in every {
            #expect(PDFDocument(url: url)?.pageCount == 1)
        }

        let parts = try PDFEngine.split(merged, mode: .everyN(2))
        #expect(parts.count == 2)
        #expect(PDFDocument(url: parts[0])?.pageCount == 2)
        #expect(PDFDocument(url: parts[1])?.pageCount == 1)

        let ranges = try PDFEngine.split(merged, mode: .ranges("1-2, 3"))
        #expect(ranges.count == 2)
        let extracted = try PDFEngine.split(merged, mode: .choose([2, 3]))
        #expect(extracted.count == 1)
        let extractedDocument = try #require(PDFDocument(url: extracted[0]))
        #expect(extractedDocument.pageCount == 2)
        #expect(pdfText(extractedDocument).contains("alpha two"))

        let organized = area.file("organized.pdf")
        try PDFEngine.organize(merged, pages: [
            PDFOrganizePage(sourceIndex: 2, rotation: 90),
            PDFOrganizePage(sourceIndex: 0, rotation: 0),
        ], destination: organized)
        let organizedDocument = try #require(PDFDocument(url: organized))
        #expect(organizedDocument.pageCount == 2)
        #expect(organizedDocument.page(at: 0)?.rotation == 90)
        #expect(pdfText(organizedDocument.page(at: 0)).contains("beta one"))
        #expect(pdfText(organizedDocument).contains("alpha one"))
        #expect(!pdfText(organizedDocument).contains("alpha two"))

        let copied = try PDFEngine.copyText(from: merged)
        #expect(copied.contains("alpha one"))
        #expect(copied.contains("beta one"))
    }

    @Test func convertsPagesToPNGAndJPEG() throws {
        let area = try TempArea()
        let source = area.file("pages.pdf")
        try makeTextPDF(source, pageText: ["first page", "second page"], table: false)
        let pngs = try PDFEngine.convertToImages(source, format: .png, dpi: 72)
        #expect(pngs.count == 2)
        for url in pngs {
            let image = NSImage(contentsOf: url)
            #expect(image != nil)
            #expect((image?.size.width ?? 0) > 500)
        }
        let one = area.file("one.pdf")
        try makeTextPDF(one, pageText: ["only page"], table: false)
        let jpgs = try PDFEngine.convertToImages(one, format: .jpg, dpi: 72)
        #expect(jpgs.count == 1)
        #expect(jpgs[0].pathExtension == "jpg")
        #expect(NSImage(contentsOf: jpgs[0]) != nil)
    }

    @Test func compressesImagesButKeepsTextAndRefusesGrowth() throws {
        let area = try TempArea()
        let source = area.file("heavy.pdf")
        try makeImagePDF(source, text: "compress keeps this text", pixelsWide: 2200, pixelsHigh: 1500)
        let before = try fileSize(source)
        let compressed = area.file("heavy compressed.pdf")
        try PDFEngine.compress(source, destination: compressed, quality: .balanced)
        let after = try fileSize(compressed)
        #expect(after < before, "compressed \(after) should be smaller than \(before)")
        #expect(pdfText(PDFDocument(url: compressed)).contains("compress keeps this text"))
        let compressedDocument = try #require(PDFDocument(url: compressed))
        let compressedImages = PDFImageExtractor.images(in: compressedDocument)
        #expect((compressedImages.first?.pixelSize.width ?? 0) > 0)
        #expect((compressedImages.first?.pixelSize.width ?? 2200) < 2200)

        let tiny = area.file("tiny.pdf")
        try makeTextPDF(tiny, pageText: ["tiny"], table: false)
        let optimized = area.file("tiny optimized.pdf")
        if let tinyDocument = PDFDocument(url: tiny) {
            try PDFEngine.write(tinyDocument, to: optimized, options: [.saveImagesAsJPEGOption: true, .optimizeImagesForScreenOption: true])
        }
        var refused = false
        do {
            try PDFEngine.compress(optimized, destination: area.file("tiny compressed.pdf"), quality: .balanced)
        } catch let error as ToolError {
            refused = error.errorDescription?.contains("already as small") == true
        }
        #expect(refused)
        #expect(!FileManager.default.fileExists(atPath: area.file("tiny compressed.pdf").path))
    }

    @Test func searchableAddsInvisibleTextAndKeepsRotatedCropAppearance() throws {
        let area = try TempArea()
        let plainScan = area.file("scan.pdf")
        try makeScanPDF(plainScan, text: "SEARCHABLE SCAN TEST", rotateAndCrop: false)
        #expect(pdfText(PDFDocument(url: plainScan)).isEmpty)
        let searchable = area.file("scan searchable.pdf")
        try PDFEngine.makeSearchable(plainScan, destination: searchable)
        #expect(pdfText(PDFDocument(url: searchable)).contains("SEARCHABLE SCAN"))

        let rotated = area.file("rotated scan.pdf")
        try makeScanPDF(rotated, text: "ROTATED CROP SCAN", rotateAndCrop: true)
        let rotatedOut = area.file("rotated searchable.pdf")
        try PDFEngine.makeSearchable(rotated, destination: rotatedOut)
        #expect(pdfText(PDFDocument(url: rotatedOut)).contains("ROTATED"))
        let beforeDocument = try #require(PDFDocument(url: rotated))
        let afterDocument = try #require(PDFDocument(url: rotatedOut))
        let beforePage = try #require(beforeDocument.page(at: 0))
        let afterPage = try #require(afterDocument.page(at: 0))
        let scanLine = try #require(PDFTextExtraction.ocrLines(on: beforePage).first { $0.text.contains("ROTATED") })
        let hiddenLine = try #require(PDFTextExtraction.lines(on: afterPage).first { $0.text.contains("ROTATED") })
        #expect(abs(scanLine.bounds.midX - hiddenLine.bounds.midX) < 12, "hidden text x is misaligned")
        #expect(abs(scanLine.bounds.midY - hiddenLine.bounds.midY) < 12, "hidden text y is misaligned")
        let beforeImage = try #require(PDFRenderer.cgImage(of: beforePage, dpi: 72))
        let afterImage = try #require(PDFRenderer.cgImage(of: afterPage, dpi: 72))
        #expect(beforeImage.width == afterImage.width)
        #expect(beforeImage.height == afterImage.height)
        #expect(meanPixelDifference(beforeImage, afterImage) < 2.0)
    }

    @Test func passwordLocksAndUnlocksWithAES128ActuallyWritten() throws {
        let area = try TempArea()
        let source = area.file("secret.pdf")
        try makeTextPDF(source, pageText: ["secret words"], table: false)
        let locked = area.file("locked.pdf")
        let password = "test-pass-123"
        try PDFEngine.lock(source, destination: locked, password: password)
        let lockedDocument = try #require(PDFDocument(url: locked))
        #expect(lockedDocument.isLocked)
        #expect(!lockedDocument.unlock(withPassword: "wrong-pass"))
        #expect(lockedDocument.unlock(withPassword: password))
        #expect(pdfText(lockedDocument).contains("secret words"))

        let raw = try Data(contentsOf: locked)
        let text = String(decoding: raw, as: UTF8.self)
        #expect(text.contains("/V 4"))
        #expect(text.contains("/R 4"))
        #expect(text.contains("/Length 128"))
        #expect(text.contains("/CFM /AESV2"))
        #expect(!text.contains(password))

        #expect(throws: ToolError.self) { try PDFEngine.lock(source, destination: area.file("unicode.pdf"), password: "pässwörd") }

        let unlocked = area.file("unlocked.pdf")
        try PDFEngine.unlock(locked, destination: unlocked, password: password)
        let unlockedDocument = try #require(PDFDocument(url: unlocked))
        #expect(!unlockedDocument.isEncrypted)
        #expect(!unlockedDocument.isLocked)
        #expect(pdfText(unlockedDocument).contains("secret words"))
    }

    @Test func pageNumbersAreFlattened() throws {
        let area = try TempArea()
        let source = area.file("plain.pdf")
        try makeTextPDF(source, pageText: ["one", "two", "three"], table: false)
        let numbered = area.file("numbered.pdf")
        try PDFEngine.addPageNumbers(source, destination: numbered, position: .bottomRight, startAt: 7)
        let document = try #require(PDFDocument(url: numbered))
        #expect(pdfText(document).contains("7"))
        #expect(pdfText(document).contains("9"))
        #expect(document.page(at: 0)?.annotations.isEmpty == true)
    }

    @Test func signatureStorageAndFlattenedSigning() throws {
        let area = try TempArea()
        let store = area.folder("store")
        SignatureStore.directoryForTesting = store
        defer { SignatureStore.directoryForTesting = nil }
        let ink = SignatureInk(strokes: [
            SignatureStroke(points: [CGPoint(x: 0.1, y: 0.2), CGPoint(x: 0.4, y: 0.8), CGPoint(x: 0.9, y: 0.3)], width: 0.015),
        ])
        try SignatureStore.save(ink)
        #expect(SignatureStore.load() == ink)
        let directoryMode = try FileManager.default.attributesOfItem(atPath: store.path)[.posixPermissions] as? Int
        let fileMode = try FileManager.default.attributesOfItem(atPath: SignatureStore.fileURL.path)[.posixPermissions] as? Int
        #expect(directoryMode == 0o700)
        #expect(fileMode == 0o600)

        let source = area.file("sign me.pdf")
        try makeTextPDF(source, pageText: ["signature test"], table: false, rotateAndCrop: true)
        let document = try #require(PDFDocument(url: source))
        let page = try #require(document.page(at: 0))
        let displayRect = CGRect(x: 55, y: 45, width: 170, height: 70)
        let pageRect = PDFGeometry.pageRect(displayRect, on: page)
        let before = try #require(PDFRenderer.cgImage(of: page, dpi: 72))
        let signed = area.file("signed.pdf")
        try PDFSignEngine.sign(source, destination: signed, placements: [
            SignPlacement(kind: .signature, pageIndex: 0, rect: pageRect),
            SignPlacement(kind: .text, pageIndex: 0, rect: pageRect.offsetBy(dx: 0, dy: 65), text: "A person"),
            SignPlacement(kind: .tick, pageIndex: 0, rect: pageRect.offsetBy(dx: 150, dy: 65)),
        ], ink: ink)
        let signedDocument = try #require(PDFDocument(url: signed))
        #expect(signedDocument.page(at: 0)?.annotations.isEmpty == true)
        let afterPage = try #require(signedDocument.page(at: 0))
        let after = try #require(PDFRenderer.cgImage(of: afterPage, dpi: 72))
        #expect(meanPixelDifference(before, after) > 0.01)
    }

    @Test func embeddedImageExtractionFindsImageAndFrame() throws {
        let area = try TempArea()
        let source = area.file("image.pdf")
        try makeImagePDF(source, text: "picture test", pixelsWide: 320, pixelsHigh: 200)
        let document = try #require(PDFDocument(url: source))
        let images = PDFImageExtractor.images(in: document)
        #expect(!images.isEmpty)
        #expect(images[0].pixelSize.width == 320)
        #expect(images[0].frame.width > 400)
        #expect(images[0].frame.minX >= 20)
    }

    @Test func wordOutputIsValidOOXMLReadableAndStyled() throws {
        let area = try TempArea()
        let source = area.file("styled.pdf")
        try makeTextPDF(source, pageText: ["Word conversion title", "Second line of text"], table: false, includePicture: true)
        let docx = area.file("styled.docx")
        try PDFOfficeEngine.convertToWord(source, destination: docx)
        let unpacked = area.folder("docx-unzipped")
        try unzip(docx, into: unpacked)
        try assertAllXMLParses(in: unpacked)
        let documentXML = try String(contentsOf: unpacked.appendingPathComponent("word/document.xml"), encoding: .utf8)
        #expect(documentXML.contains("Word conversion title"))
        #expect(documentXML.contains("w:color"))
        #expect(documentXML.contains("w:sz"))
        #expect(documentXML.contains("<w:drawing>"))
        let txt = area.file("styled.txt")
        try runProcess(executable: "/usr/bin/textutil", arguments: ["-convert", "txt", docx.path, "-output", txt.path])
        #expect((try? String(contentsOf: txt, encoding: .utf8))?.contains("Word conversion title") == true)
    }

    @Test func excelOutputIsValidOOXMLWithPositionedRowsAndColumns() throws {
        let area = try TempArea()
        let source = area.file("table.pdf")
        try makeTextPDF(source, pageText: ["table"], table: true)
        let xlsx = area.file("table.xlsx")
        try PDFOfficeEngine.convertToExcel(source, destination: xlsx)
        let unpacked = area.folder("xlsx-unzipped")
        try unzip(xlsx, into: unpacked)
        try assertAllXMLParses(in: unpacked)
        let sheet = try String(contentsOf: unpacked.appendingPathComponent("xl/worksheets/sheet1.xml"), encoding: .utf8)
        #expect(sheet.contains("Name"))
        #expect(sheet.contains("Qty"))
        #expect(sheet.contains("A3"))
        // Every row's columns must go up, or Excel calls the file damaged
        for row in sheet.components(separatedBy: "<row ").dropFirst() {
            let columns = row.components(separatedBy: "<c r=\"").dropFirst().map { String($0.prefix { $0.isLetter }) }
            #expect(!columns.isEmpty && Set(columns).count == columns.count && columns == columns.sorted { ($0.count, $0) < ($1.count, $1) })
        }
            }

    @Test func powerPointOutputIsValidOOXMLWithEditableTextAndPictures() throws {
        let area = try TempArea()
        let source = area.file("slides.pdf")
        try makeTextPDF(source, pageText: ["Slide heading", "Slide body"], table: false, includePicture: true)
        let pptx = area.file("slides.pptx")
        try PDFOfficeEngine.convertToPowerPoint(source, destination: pptx)
        let unpacked = area.folder("pptx-unzipped")
        try unzip(pptx, into: unpacked)
        try assertAllXMLParses(in: unpacked)
        let slide = try String(contentsOf: unpacked.appendingPathComponent("ppt/slides/slide1.xml"), encoding: .utf8)
        #expect(slide.contains("txBox=\"1\""))
        #expect(slide.contains("Slide heading"))
        #expect(slide.contains("<p:pic>"))
        #expect(slide.contains("<a:off x=\"698500\" y=\"5461000\"/>"))
        let media = unpacked.appendingPathComponent("ppt/media")
        let mediaFiles = try FileManager.default.contentsOfDirectory(atPath: media.path)
        #expect(!mediaFiles.isEmpty)
    }



    @Test func signaturePlacementMatchesPreviewOnRotatedCroppedPage() throws {
        let area = try TempArea()
        let source = area.file("placement.pdf")
        try makeTextPDF(source, pageText: ["placement test"], table: false, rotateAndCrop: true)
        let document = try #require(PDFDocument(url: source))
        let page = try #require(document.page(at: 0))
        let display = CGRect(x: 100, y: 120, width: 150, height: 60)
        let pageRect = PDFGeometry.pageRect(display, on: page)
        let before = try #require(PDFRenderer.cgImage(of: page, dpi: 72))
        let ink = SignatureInk(strokes: [
            SignatureStroke(points: [CGPoint(x: 0.1, y: 0.2), CGPoint(x: 0.5, y: 0.8), CGPoint(x: 0.9, y: 0.2)], width: 0.02),
        ])
        let signed = area.file("placement signed.pdf")
        try PDFSignEngine.sign(source, destination: signed, placements: [
            SignPlacement(kind: .signature, pageIndex: 0, rect: pageRect),
        ], ink: ink)
        let outputDocument = try #require(PDFDocument(url: signed))
        let afterPage = try #require(outputDocument.page(at: 0))
        let after = try #require(PDFRenderer.cgImage(of: afterPage, dpi: 72))
        let changed = try #require(changedPixelBounds(before, after, threshold: 35))
        let displaySize = PDFGeometry.displaySize(for: page)
        let expectedCenter = CGPoint(x: display.midX, y: displaySize.height - display.midY)
        let actualCenter = CGPoint(x: changed.midX, y: changed.midY)
        #expect(abs(actualCenter.x - expectedCenter.x) < 10, "x \(actualCenter.x) expected \(expectedCenter.x)")
        #expect(abs(actualCenter.y - expectedCenter.y) < 10, "y \(actualCenter.y) expected \(expectedCenter.y)")
    }

    @Test func protectedPDFsStayProtectedAndCanBeSigned() throws {
        let area = try TempArea()
        let source = area.file("plain.pdf"), locked = area.file("locked.pdf")
        try makeTextPDF(source, pageText: ["one", "two"], table: false)
        try PDFEngine.lock(source, destination: locked, password: "abc")
        let organized = area.file("organized.pdf"), signed = area.file("signed.pdf"), merged = area.file("merged.pdf")
        try PDFEngine.organize(locked, pages: [PDFOrganizePage(sourceIndex: 1, rotation: 0)], destination: organized, password: "abc")
        try PDFEngine.merge([source, locked], destination: merged, password: "abc")
        // As the Sign window does it: the edited document goes through data, which locks it again
        let live = try #require(try PDFOpen.document(at: locked, password: "abc").dataRepresentation().flatMap { PDFDocument(data: $0) })
        try PDFSignEngine.sign(locked, destination: signed, placements: [
            SignPlacement(kind: .tick, pageIndex: 0, rect: CGRect(x: 40, y: 40, width: 30, height: 30)),
        ], ink: SignatureInk(strokes: []), password: "abc", liveDocument: live)
        for url in try [organized, signed, merged] + PDFEngine.split(locked, mode: .everyPage, password: "abc") {
            #expect(PDFOpen.isLocked(url), "\(url.lastPathComponent)")
            #expect(try PDFOpen.document(at: url, password: "abc").pageCount > 0)
        }
        let scan = area.file("scan.pdf"), lockedScan = area.file("locked scan.pdf"), searchable = area.file("searchable.pdf")
        try makeScanPDF(scan, text: "LOCKED SCAN", rotateAndCrop: false)
        try PDFEngine.lock(scan, destination: lockedScan, password: "abc")
        try PDFEngine.makeSearchable(lockedScan, destination: searchable, password: "abc")
        #expect(pdfText(try PDFOpen.document(at: searchable, password: "abc")).contains("LOCKED"))
    }

    @Test(arguments: [0, 90, 180, 270]) func signaturesAreUprightOnRotatedPages(rotation: Int) throws {
        let area = try TempArea()
        let source = area.file("a.pdf"), turned = area.file("b.pdf"), signed = area.file("c.pdf")
        try makeTextPDF(source, pageText: ["x"], table: false)
        let document = try #require(PDFDocument(url: source))
        document.page(at: 0)?.rotation = rotation
        #expect(document.write(to: turned))
        let page = try #require(PDFDocument(url: turned)?.page(at: 0))
        // A flat stroke: drawn sideways it would be tall and narrow
        let ink = SignatureInk(strokes: [SignatureStroke(points: [CGPoint(x: 0.1, y: 0.4), CGPoint(x: 0.9, y: 0.6)], width: 0.02)])
        try PDFSignEngine.sign(turned, destination: signed, placements: [
            SignPlacement(kind: .signature, pageIndex: 0, rect: PDFGeometry.pageRect(CGRect(x: 200, y: 200, width: 160, height: 60), on: page)),
        ], ink: ink)
        let before = try #require(PDFRenderer.cgImage(of: page, dpi: 72))
        let after = try #require(PDFDocument(url: signed)?.page(at: 0).flatMap { PDFRenderer.cgImage(of: $0, dpi: 72) })
        let changed = try #require(changedPixelBounds(before, after, threshold: 35))
        #expect(changed.width > 110 && changed.height < 40, "\(changed)")
    }

    @Test func pageNumbersShowInDarkMode() throws {
        let area = try TempArea()
        let source = area.file("a.pdf"), numbered = area.file("b.pdf")
        try makeTextPDF(source, pageText: ["x"], table: false)
        var failure: Error?
        NSAppearance(named: .darkAqua)?.performAsCurrentDrawingAppearance {
            do { try PDFEngine.addPageNumbers(source, destination: numbered) } catch { failure = error }
        }
        #expect(failure == nil)
        let before = try #require(PDFDocument(url: source)?.page(at: 0).flatMap { PDFRenderer.cgImage(of: $0, dpi: 72) })
        let after = try #require(PDFDocument(url: numbered)?.page(at: 0).flatMap { PDFRenderer.cgImage(of: $0, dpi: 72) })
        #expect(changedPixelBounds(before, after, threshold: 35) != nil)
    }

    /// The window is never shown.
    @MainActor @Test func placedItemsKeepTheirSpotWhenTheWindowOrPageChanges() throws {
        let area = try TempArea()
        let source = area.file("a.pdf")
        try makeTextPDF(source, pageText: ["one", "two"], table: false)
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 600, height: 700), styleMask: [.titled], backing: .buffered, defer: true)
        let editor = PDFPlacementEditorView(frame: CGRect(x: 0, y: 0, width: 600, height: 700))
        window.contentView = editor
        editor.document = PDFDocument(url: source)
        editor.layoutSubtreeIfNeeded()
        editor.addElement(kind: .signature, ink: PDFSnapshotFixture.sampleInk, text: "")
        let placed = try #require(editor.placements().first)
        let item = try #require(editor.subviews.compactMap { $0 as? PDFOverlayItemView }.first)
        let frame = item.frame
        #expect(abs(placed.rect.width - 170) < 1 && abs(placed.rect.height - 70) < 1)
        editor.addElement(kind: .text, ink: PDFSnapshotFixture.sampleInk, text: "Signed by Ada Lovelace")
        let signed = area.file("signed.pdf")
        try PDFSignEngine.sign(source, destination: signed, placements: [try #require(editor.placements().last)], ink: PDFSnapshotFixture.sampleInk)
        let lines = PDFTextExtraction.ocrLines(on: try #require(PDFDocument(url: signed)?.page(at: 0))).map(\.text)
        #expect(lines.contains("Signed by Ada Lovelace"), "\(lines)")

        editor.movePage(by: 1)
        editor.setFrameSize(CGSize(width: 400, height: 450))
        editor.layoutSubtreeIfNeeded()
        #expect(editor.placements().first?.rect == placed.rect)
        #expect(editor.placements().first?.pageIndex == 0)
        editor.movePage(by: -1)
        #expect(item.frame.width < frame.width)
        editor.setFrameSize(CGSize(width: 600, height: 700))
        editor.layoutSubtreeIfNeeded()
        #expect(abs(item.frame.minX - frame.minX) < 1.5 && abs(item.frame.minY - frame.minY) < 1.5, "\(item.frame) \(frame)")
    }

    @Test func compressKeepsBookmarks() throws {
        let area = try TempArea()
        let source = area.file("a.pdf"), marked = area.file("b.pdf"), small = area.file("c.pdf")
        try makeImagePDF(source, text: "picture", pixelsWide: 1600, pixelsHigh: 1200)
        let document = try #require(PDFDocument(url: source)), root = PDFOutline(), chapter = PDFOutline()
        chapter.label = "Chapter"
        chapter.destination = PDFDestination(page: try #require(document.page(at: 0)), at: .zero)
        root.insertChild(chapter, at: 0)
        document.outlineRoot = root
        #expect(document.write(to: marked))
        try PDFEngine.compress(marked, destination: small, quality: .balanced)
        #expect(PDFDocument(url: small)?.outlineRoot?.child(at: 0)?.label == "Chapter")
    }

    @Test func cancelledSplitLeavesNoFolder() async throws {
        let area = try TempArea()
        let source = area.file("a.pdf")
        try makeTextPDF(source, pageText: ["one", "two", "three"], table: false)
        let task = Task { try PDFEngine.split(source, mode: .everyPage) { _ in withUnsafeCurrentTask { $0?.cancel() } } }
        await #expect(throws: CancellationError.self) { _ = try await task.value }
        #expect(try FileManager.default.contentsOfDirectory(atPath: area.root.path) == ["a.pdf"])
    }

    @Test func filledFormFieldsAreBurnedIntoSignedCopy() throws {
        let area = try TempArea()
        let source = area.file("form.pdf")
        try makeFormPDF(source)
        let document = try #require(PDFDocument(url: source))
        let page = try #require(document.page(at: 0))
        let field = try #require(page.annotations.first { $0.widgetFieldType == .text })
        field.widgetStringValue = "Ada Lovelace"
        let ink = SignatureInk(strokes: [
            SignatureStroke(points: [CGPoint(x: 0.1, y: 0.2), CGPoint(x: 0.6, y: 0.8), CGPoint(x: 0.9, y: 0.3)], width: 0.015),
        ])
        let roundTripped = try #require(document.dataRepresentation().flatMap { PDFDocument(data: $0) })
        let signed = area.file("form signed.pdf")
        try PDFSignEngine.sign(source, destination: signed, placements: [
            SignPlacement(kind: .tick, pageIndex: 0, rect: CGRect(x: 390, y: 245, width: 34, height: 34)),
        ], ink: ink, liveDocument: roundTripped)
        let output = try #require(PDFDocument(url: signed))
        #expect(output.page(at: 0)?.annotations.isEmpty == true)
        let ocr = PDFTextExtraction.ocrLines(on: try #require(output.page(at: 0))).map(\.text).joined(separator: " ")
        #expect(ocr.localizedCaseInsensitiveContains("Ada"))
    }

    @Test func officeXMLEscapesSpecialCharacters() throws {
        let area = try TempArea()
        let source = area.file("special.pdf")
        try makeTextPDF(source, pageText: ["Fish <&> \"quotes\" 'single'"], table: false)
        let docx = area.file("special.docx")
        try PDFOfficeEngine.convertToWord(source, destination: docx)
        let unpacked = area.folder("special-unzipped")
        try unzip(docx, into: unpacked)
        try assertAllXMLParses(in: unpacked)
        let documentXML = try String(contentsOf: unpacked.appendingPathComponent("word/document.xml"), encoding: .utf8)
        #expect(documentXML.contains("&lt;&amp;&gt;"))
        #expect(documentXML.contains("&quot;"))
        #expect(documentXML.contains("&apos;"))
    }


    @Test func multiPagePowerPointHasOneSlidePerPage() throws {
        let area = try TempArea()
        let source = area.file("two slides.pdf")
        try makeTextPDF(source, pageText: ["First slide", "Second slide"], table: false)
        let pptx = area.file("two slides.pptx")
        try PDFOfficeEngine.convertToPowerPoint(source, destination: pptx)
        let unpacked = area.folder("two-pptx-unzipped")
        try unzip(pptx, into: unpacked)
        try assertAllXMLParses(in: unpacked)
        #expect(FileManager.default.fileExists(atPath: unpacked.appendingPathComponent("ppt/slides/slide1.xml").path))
        #expect(FileManager.default.fileExists(atPath: unpacked.appendingPathComponent("ppt/slides/slide2.xml").path))
        #expect(try String(contentsOf: unpacked.appendingPathComponent("ppt/slides/slide1.xml"), encoding: .utf8).contains("First slide"))
        #expect(try String(contentsOf: unpacked.appendingPathComponent("ppt/slides/slide2.xml"), encoding: .utf8).contains("Second slide"))
    }

    @Test func xmlEscapingStripsForbiddenControlCharacters() {
        let escaped = "a\u{0001}\u{000B}<&\u{10000}".xmlEscaped
        #expect(!escaped.contains("\u{0001}"))
        #expect(!escaped.contains("\u{000B}"))
        #expect(escaped.contains("&lt;&amp;"))
        #expect(escaped.contains("\u{10000}"))
    }

    @Test func enginesNeverOverwriteOriginals() throws {
        let area = try TempArea()
        let source = area.file("original.pdf")
        try makeTextPDF(source, pageText: ["do not overwrite"], table: false)
        let before = try Data(contentsOf: source)
        let locked = area.file("locked original.pdf")
        try PDFEngine.lock(source, destination: locked, password: "pw")
        let unlocked = area.file("unlocked original.pdf")
        try PDFEngine.unlock(locked, destination: unlocked, password: "pw")
        let numbered = area.file("numbered original.pdf")
        try PDFEngine.addPageNumbers(source, destination: numbered)
        let searchable = area.file("searchable original.pdf")
        try PDFEngine.makeSearchable(source, destination: searchable)
        #expect(try Data(contentsOf: source) == before)
    }

    @Test func officeConversionOCRsScannedWordOutput() throws {
        let area = try TempArea()
        let source = area.file("scan convert.pdf")
        try makeScanPDF(source, text: "SCANNED WORD OCR", rotateAndCrop: false)
        let docx = area.file("scan convert.docx")
        try PDFOfficeEngine.convertToWord(source, destination: docx)
        let unpacked = area.folder("scan-docx-unzipped")
        try unzip(docx, into: unpacked)
        try assertAllXMLParses(in: unpacked)
        let documentXML = try String(contentsOf: unpacked.appendingPathComponent("word/document.xml"), encoding: .utf8)
        #expect(documentXML.contains("SCANNED WORD"))
    }
}

private final class TempArea {
    let root: URL

    init() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("navring-pdf-tests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    deinit { try? FileManager.default.removeItem(at: root) }

    func file(_ name: String) -> URL { root.appendingPathComponent(name) }

    func folder(_ name: String) -> URL {
        let url = root.appendingPathComponent(name, isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }
}

private func makeTextPDF(_ url: URL, pageText: [String], table: Bool, includePicture: Bool = false, rotateAndCrop: Bool = false) throws {
    var box = CGRect(x: 0, y: 0, width: 612, height: 792)
    guard let context = CGContext(url as CFURL, mediaBox: &box, nil) else { throw ToolError("Could not create fixture") }
    for (pageIndex, text) in pageText.enumerated() {
        context.beginPDFPage(nil)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
        NSColor.white.setFill()
        NSRect(x: 0, y: 0, width: 612, height: 792).fill()
        NSAttributedString(string: text, attributes: [
            .font: NSFont(name: "Helvetica-Bold", size: 22) ?? NSFont.boldSystemFont(ofSize: 22),
            .foregroundColor: NSColor(calibratedRed: 0.1, green: 0.25, blue: 0.75, alpha: 1),
        ]).draw(at: CGPoint(x: 54, y: 720 - CGFloat(pageIndex * 25)))
        NSAttributedString(string: "Body copy for \(text)", attributes: [
            .font: NSFont.systemFont(ofSize: 12),
            .foregroundColor: NSColor.black,
        ]).draw(at: CGPoint(x: 54, y: 680 - CGFloat(pageIndex * 25)))
        if table {
            let rows = [["Name", "Qty", "Price"], ["Apples", "4", "2.50"], ["Pears", "7", "3.10"]]
            for (row, values) in rows.enumerated() {
                for (column, value) in values.enumerated() {
                    NSAttributedString(string: value, attributes: [.font: NSFont.systemFont(ofSize: 11)]).draw(at: CGPoint(x: 55 + column * 130, y: 620 - row * 35))
                }
            }
        }
        NSGraphicsContext.restoreGraphicsState()
        if includePicture, let image = makeTestImage(width: 320, height: 180, label: nil) {
            context.draw(image, in: CGRect(x: 55, y: 120, width: 430, height: 242))
        }
        context.endPDFPage()
    }
    context.closePDF()
    if rotateAndCrop { try rotateAndCropPDF(at: url) }
}

private func makeImagePDF(_ url: URL, text: String, pixelsWide: Int, pixelsHigh: Int) throws {
    var box = CGRect(x: 0, y: 0, width: 612, height: 792)
    guard let context = CGContext(url as CFURL, mediaBox: &box, nil) else { throw ToolError("Could not create fixture") }
    context.beginPDFPage(nil)
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
    NSColor.white.setFill(); NSRect(x: 0, y: 0, width: 612, height: 792).fill()
    NSAttributedString(string: text, attributes: [.font: NSFont.systemFont(ofSize: 18)]).draw(at: CGPoint(x: 40, y: 740))
    NSGraphicsContext.restoreGraphicsState()
    if let image = makeNoiseImage(width: pixelsWide, height: pixelsHigh) {
        context.draw(image, in: CGRect(x: 30, y: 30, width: 552, height: 650))
    }
    context.endPDFPage()
    context.closePDF()
}

private func makeScanPDF(_ url: URL, text: String, rotateAndCrop: Bool) throws {
    var box = CGRect(x: 0, y: 0, width: 612, height: 792)
    guard let context = CGContext(url as CFURL, mediaBox: &box, nil), let scan = makeTestImage(width: 1100, height: 1450, label: text) else {
        throw ToolError("Could not create fixture")
    }
    context.beginPDFPage(nil)
    context.draw(scan, in: CGRect(x: 0, y: 0, width: 612, height: 792))
    context.endPDFPage()
    context.closePDF()
    if rotateAndCrop { try rotateAndCropPDF(at: url) }
}


private func makeFormPDF(_ url: URL) throws {
    try makeTextPDF(url, pageText: ["Application form"], table: false)
    guard let document = PDFDocument(url: url), let page = document.page(at: 0) else { throw ToolError("Could not create form fixture") }
    let field = PDFAnnotation(bounds: CGRect(x: 100, y: 500, width: 220, height: 32), forType: PDFAnnotationSubtype(rawValue: "/Widget"), withProperties: [
        PDFAnnotationKey(rawValue: "/FT"): PDFAnnotationWidgetSubtype.text,
    ])
    field.fieldName = "applicant"
    field.widgetStringValue = ""
    field.backgroundColor = NSColor.white
    field.font = NSFont.systemFont(ofSize: 14)
    page.addAnnotation(field)
    let temp = url.deletingLastPathComponent().appendingPathComponent("form-write-\(UUID().uuidString).pdf")
    guard document.write(to: temp) else { throw ToolError("Could not write form fixture") }
    _ = try FileManager.default.replaceItem(at: url, withItemAt: temp, backupItemName: nil, options: [], resultingItemURL: nil)
}

private func rotateAndCropPDF(at url: URL) throws {
    guard let document = PDFDocument(url: url), let page = document.page(at: 0) else { throw ToolError("Could not rotate fixture") }
    page.rotation = 90
    page.setBounds(CGRect(x: 36, y: 44, width: 540, height: 700), for: .cropBox)
    let temp = url.deletingLastPathComponent().appendingPathComponent("rotating-\(UUID().uuidString).pdf")
    guard document.write(to: temp) else { throw ToolError("Could not write rotated fixture") }
    _ = try FileManager.default.replaceItem(at: url, withItemAt: temp, backupItemName: nil, options: [], resultingItemURL: nil)
}

private func makeTestImage(width: Int, height: Int, label: String?) -> CGImage? {
    guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return nil }
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    NSColor.white.setFill(); NSRect(x: 0, y: 0, width: width, height: height).fill()
    NSColor(calibratedRed: 0.75, green: 0.2, blue: 0.16, alpha: 1).setFill()
    NSRect(x: width / 8, y: height / 8, width: width / 3, height: height / 4).fill()
    NSColor(calibratedRed: 0.15, green: 0.35, blue: 0.75, alpha: 1).setFill()
    NSRect(x: width / 2, y: height / 3, width: width / 3, height: height / 4).fill()
    if let label {
        NSAttributedString(string: label, attributes: [
            .font: NSFont.boldSystemFont(ofSize: 72),
            .foregroundColor: NSColor.black,
        ]).draw(at: CGPoint(x: 70, y: height / 2))
    }
    NSGraphicsContext.restoreGraphicsState()
    return rep.cgImage
}

private func makeNoiseImage(width: Int, height: Int) -> CGImage? {
    var bytes = Data(count: width * height * 3)
    var seed: UInt64 = 123456789
    bytes.withUnsafeMutableBytes { buffer in
        guard let base = buffer.baseAddress else { return }
        for index in 0..<buffer.count {
            seed = seed &* 6364136223846793005 &+ 1442695040888963407
            base.storeBytes(of: UInt8((seed >> 32) & 0xff), toByteOffset: index, as: UInt8.self)
        }
    }
    guard let provider = CGDataProvider(data: bytes as CFData) else { return nil }
    return CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 24, bytesPerRow: width * 3,
                   space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.none.rawValue),
                   provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
}

private func fileSize(_ url: URL) throws -> Int {
    try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
}


private func changedPixelBounds(_ first: CGImage, _ second: CGImage, threshold: Int) -> CGRect? {
    guard first.width == second.width, first.height == second.height else { return nil }
    let firstRep = NSBitmapImageRep(cgImage: first)
    let secondRep = NSBitmapImageRep(cgImage: second)
    guard let firstData = firstRep.bitmapData, let secondData = secondRep.bitmapData else { return nil }
    let bytesPerPixel = max(1, firstRep.bitsPerPixel / 8)
    guard bytesPerPixel == max(1, secondRep.bitsPerPixel / 8), bytesPerPixel >= 3 else { return nil }
    var minX = first.width, minY = first.height, maxX = -1, maxY = -1
    for y in 0..<first.height {
        for x in 0..<first.width {
            let offset = y * firstRep.bytesPerRow + x * bytesPerPixel
            guard offset + 2 < firstRep.bytesPerRow * firstRep.pixelsHigh else { continue }
            let difference = abs(Int(firstData[offset]) - Int(secondData[offset])) +
                abs(Int(firstData[offset + 1]) - Int(secondData[offset + 1])) +
                abs(Int(firstData[offset + 2]) - Int(secondData[offset + 2]))
            if difference > threshold {
                minX = min(minX, x); minY = min(minY, y)
                maxX = max(maxX, x); maxY = max(maxY, y)
            }
        }
    }
    guard maxX >= minX, maxY >= minY else { return nil }
    return CGRect(x: minX, y: minY, width: maxX - minX + 1, height: maxY - minY + 1)
}

private func meanPixelDifference(_ first: CGImage, _ second: CGImage) -> Double {
    guard first.width == second.width, first.height == second.height,
          let firstData = first.dataProvider?.data as? Data, let secondData = second.dataProvider?.data as? Data,
          !firstData.isEmpty, firstData.count == secondData.count else { return 255 }
    let stride = max(1, firstData.count / 20_000)
    var total = 0.0
    var count = 0.0
    var index = 0
    while index < firstData.count {
        total += abs(Double(firstData[index]) - Double(secondData[index]))
        count += 1
        index += stride
    }
    return total / max(1, count)
}

private func unzip(_ zip: URL, into folder: URL) throws {
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    try runProcess(executable: "/usr/bin/ditto", arguments: ["-x", "-k", zip.path, folder.path])
}

private func runProcess(executable: String, arguments: [String]) throws {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: executable)
    process.arguments = arguments
    try process.run()
    process.waitUntilExit()
    guard process.terminationStatus == 0 else { throw ToolError("\(executable) failed") }
}

private func assertAllXMLParses(in folder: URL) throws {
    let enumerator = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: nil)
    var count = 0
    while let url = enumerator?.nextObject() as? URL {
        guard ["xml", "rels"].contains(url.pathExtension.lowercased()) else { continue }
        _ = try XMLDocument(data: Data(contentsOf: url))
        count += 1
    }
    #expect(count > 0)
}


private func pdfText(_ document: PDFDocument?) -> String {
    document.flatMap { $0.string } ?? ""
}

private func pdfText(_ page: PDFPage?) -> String {
    page.flatMap { $0.string } ?? ""
}
