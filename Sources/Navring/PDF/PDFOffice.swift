import AppKit
import PDFKit

private struct OfficeImage {
    var name: String
    var data: Data
    var widthEMU: Int
    var heightEMU: Int
    var frame: CGRect
}

private struct OfficePage {
    var size: CGSize
    var lines: [PDFTextLine]
    var words: [PDFWord]
    var ocrLines: [OCRTextLine]
    var images: [OfficeImage]
    var scanImage: OfficeImage?
}

enum PDFOfficeEngine {
    private static let emuPerPoint = 12_700

    static func convertToWord(_ source: URL, destination: URL, password: String? = nil, progress: (Double) -> Void = { _ in }) throws {
        let writer = try ZipArchiveWriter(destination: destination)
        var relationships: [String] = [relationship(id: 1, type: "styles", target: "styles.xml")]
        var imageID = 2
        var body = ""
        var pictureNumber = 1

        let pageSize = try forEachOfficePage(source: source, password: password, includeImages: true, progress: progress) { page, pageIndex, _ in
            if pageIndex > 0 { body += "<w:p><w:r><w:br w:type=\"page\"/></w:r></w:p>" }

            if let scan = page.scanImage {
                try writer.add(ZipEntry(path: "word/media/\(scan.name)", data: scan.data))
                relationships.append(imageRelationship(id: imageID, name: scan.name))
                body += wordPicture(id: pictureNumber, relationshipID: imageID, image: scan)
                imageID += 1
                pictureNumber += 1
                for line in page.ocrLines {
                    body += wordParagraph(text: line.text, fontName: "Helvetica", size: 11, colorHex: "000000")
                }
            } else {
                for paragraph in joinedParagraphs(page.lines) {
                    body += wordParagraph(runs: paragraph)
                }
            }

            for image in page.images {
                try writer.add(ZipEntry(path: "word/media/\(image.name)", data: image.data))
                relationships.append(imageRelationship(id: imageID, name: image.name))
                body += wordPicture(id: pictureNumber, relationshipID: imageID, image: image)
                imageID += 1
                pictureNumber += 1
            }
        }

        let widthTwips = whole(pageSize.width * 20)
        let heightTwips = whole(pageSize.height * 20)
        let documentXML = """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships" xmlns:wp="http://schemas.openxmlformats.org/drawingml/2006/wordprocessingDrawing" xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main" xmlns:pic="http://schemas.openxmlformats.org/drawingml/2006/picture"><w:body>\(body)<w:sectPr><w:pgSz w:w="\(widthTwips)" w:h="\(heightTwips)"/><w:pgMar w:top="720" w:right="720" w:bottom="720" w:left="720" w:header="360" w:footer="360" w:gutter="0"/></w:sectPr></w:body></w:document>
        """
        let documentRels = """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">\(relationships.joined())</Relationships>
        """
        try writer.add(ZipEntry(path: "[Content_Types].xml", data: xmlData(contentTypes(overrides: [
            ("/word/document.xml", "application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml"),
            ("/word/styles.xml", "application/vnd.openxmlformats-officedocument.wordprocessingml.styles+xml"),
        ]))))
        try writer.add(ZipEntry(path: "_rels/.rels", data: xmlData(rootRelationship(target: "word/document.xml"))))
        try writer.add(ZipEntry(path: "word/document.xml", data: xmlData(documentXML)))
        try writer.add(ZipEntry(path: "word/_rels/document.xml.rels", data: xmlData(documentRels)))
        try writer.add(ZipEntry(path: "word/styles.xml", data: xmlData(wordStylesXML())))
        try throwOfficeCancelled()
        try writer.finish()
    }

    static func convertToExcel(_ source: URL, destination: URL, password: String? = nil, progress: (Double) -> Void = { _ in }) throws {
        let writer = try ZipArchiveWriter(destination: destination)
        var sheets = ""
        var workbookRels = ""
        var overrides: [(String, String)] = [
            ("/xl/workbook.xml", "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"),
            ("/xl/styles.xml", "application/vnd.openxmlformats-officedocument.spreadsheetml.styles+xml"),
        ]
        var pageCount = 0

        _ = try forEachOfficePage(source: source, password: password, includeImages: false, progress: progress) { page, index, _ in
            let number = index + 1
            pageCount = number
            sheets += "<sheet name=\"Page \(number)\" sheetId=\"\(number)\" r:id=\"rId\(number)\"/>"
            workbookRels += relationship(id: number, type: "worksheet", target: "worksheets/sheet\(number).xml")
            overrides.append(("/xl/worksheets/sheet\(number).xml", "application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"))
            try writer.add(ZipEntry(path: "xl/worksheets/sheet\(number).xml", data: xmlData(worksheetXML(for: page))))
        }

        let workbook = """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships"><sheets>\(sheets)</sheets></workbook>
        """
        workbookRels += relationship(id: pageCount + 1, type: "styles", target: "styles.xml")
        let rels = """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">\(workbookRels)</Relationships>
        """
        try writer.add(ZipEntry(path: "[Content_Types].xml", data: xmlData(contentTypes(overrides: overrides))))
        try writer.add(ZipEntry(path: "_rels/.rels", data: xmlData(rootRelationship(target: "xl/workbook.xml"))))
        try writer.add(ZipEntry(path: "xl/workbook.xml", data: xmlData(workbook)))
        try writer.add(ZipEntry(path: "xl/_rels/workbook.xml.rels", data: xmlData(rels)))
        try writer.add(ZipEntry(path: "xl/styles.xml", data: xmlData(excelStylesXML())))
        try throwOfficeCancelled()
        try writer.finish()
    }

    static func convertToPowerPoint(_ source: URL, destination: URL, password: String? = nil, progress: (Double) -> Void = { _ in }) throws {
        let writer = try ZipArchiveWriter(destination: destination)
        var slideIDs = ""
        var presentationRels = relationship(id: 1, type: "slideMaster", target: "slideMasters/slideMaster1.xml")
        var overrides: [(String, String)] = [
            ("/ppt/presentation.xml", "application/vnd.openxmlformats-officedocument.presentationml.presentation.main+xml"),
            ("/ppt/slideMasters/slideMaster1.xml", "application/vnd.openxmlformats-officedocument.presentationml.slideMaster+xml"),
            ("/ppt/slideLayouts/slideLayout1.xml", "application/vnd.openxmlformats-officedocument.presentationml.slideLayout+xml"),
            ("/ppt/theme/theme1.xml", "application/vnd.openxmlformats-officedocument.theme+xml"),
        ]

        let pageSize = try forEachOfficePage(source: source, password: password, includeImages: true, progress: progress) { page, index, _ in
            let slideNumber = index + 1
            let relationshipNumber = slideNumber + 1
            slideIDs += "<p:sldId id=\"\(255 + slideNumber)\" r:id=\"rId\(relationshipNumber)\"/>"
            presentationRels += relationship(id: relationshipNumber, type: "slide", target: "slides/slide\(slideNumber).xml")
            overrides.append(("/ppt/slides/slide\(slideNumber).xml", "application/vnd.openxmlformats-officedocument.presentationml.slide+xml"))
            let slide = powerPointSlideXML(for: page)
            try writer.add(ZipEntry(path: "ppt/slides/slide\(slideNumber).xml", data: xmlData(slide.xml)))
            try writer.add(ZipEntry(path: "ppt/slides/_rels/slide\(slideNumber).xml.rels", data: xmlData(slide.relationships)))
            for image in slide.images {
                try writer.add(ZipEntry(path: "ppt/media/\(image.name)", data: image.data))
            }
        }
        let slideWidth = whole(pageSize.width * CGFloat(emuPerPoint))
        let slideHeight = whole(pageSize.height * CGFloat(emuPerPoint))

        let presentation = """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <p:presentation xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships" xmlns:p="http://schemas.openxmlformats.org/presentationml/2006/main"><p:sldMasterIdLst><p:sldMasterId id="2147483648" r:id="rId1"/></p:sldMasterIdLst><p:sldIdLst>\(slideIDs)</p:sldIdLst><p:sldSz cx="\(slideWidth)" cy="\(slideHeight)" type="custom"/><p:notesSz cx="6858000" cy="9144000"/></p:presentation>
        """
        let presRels = """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">\(presentationRels)</Relationships>
        """
        try writer.add(ZipEntry(path: "[Content_Types].xml", data: xmlData(contentTypes(overrides: overrides))))
        try writer.add(ZipEntry(path: "_rels/.rels", data: xmlData(rootRelationship(target: "ppt/presentation.xml"))))
        try writer.add(ZipEntry(path: "ppt/presentation.xml", data: xmlData(presentation)))
        try writer.add(ZipEntry(path: "ppt/_rels/presentation.xml.rels", data: xmlData(presRels)))
        try writer.add(ZipEntry(path: "ppt/slideMasters/slideMaster1.xml", data: xmlData(slideMasterXML())))
        try writer.add(ZipEntry(path: "ppt/slideMasters/_rels/slideMaster1.xml.rels", data: xmlData("""
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">\(relationship(id: 1, type: "slideLayout", target: "../slideLayouts/slideLayout1.xml"))\(relationship(id: 2, type: "theme", target: "../theme/theme1.xml"))</Relationships>
        """)))
        try writer.add(ZipEntry(path: "ppt/slideLayouts/slideLayout1.xml", data: xmlData(slideLayoutXML())))
        try writer.add(ZipEntry(path: "ppt/slideLayouts/_rels/slideLayout1.xml.rels", data: xmlData("""
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">\(relationship(id: 1, type: "slideMaster", target: "../slideMasters/slideMaster1.xml"))</Relationships>
        """)))
        try writer.add(ZipEntry(path: "ppt/theme/theme1.xml", data: xmlData(themeXML())))
        try throwOfficeCancelled()
        try writer.finish()
    }

    private static func forEachOfficePage(source: URL, password: String?, includeImages: Bool, progress: (Double) -> Void,
                                          body: (OfficePage, Int, Int) throws -> Void) throws -> CGSize {
        let document = try PDFOpen.document(at: source, password: password)
        try PDFEngine.requireCopyingAllowed(document, source: source)
        guard document.pageCount > 0 else { throw ToolError("That PDF has no pages") }
        var firstSize: CGSize?
        for index in 0..<document.pageCount {
            try throwOfficeCancelled()
            try autoreleasepool {
                guard let page = document.page(at: index) else { return }
                let officePage = makeOfficePage(page: page, index: index, includeImages: includeImages)
                if firstSize == nil { firstSize = officePage.size }
                try body(officePage, index, document.pageCount)
                progress(Double(index + 1) / Double(document.pageCount))
            }
        }
        guard let firstSize else { throw ToolError("That PDF has no pages") }
        return firstSize
    }

    private static func makeOfficePage(page: PDFPage, index: Int, includeImages: Bool) -> OfficePage {
        let size = PDFGeometry.displaySize(for: page)
        let lines = PDFTextExtraction.lines(on: page)
        var images: [OfficeImage] = []
        var imageNumber = 1
        let visiblePage = CGRect(origin: .zero, size: size)
        if includeImages, !lines.isEmpty {
            // The rendered page, not the stored picture: that can hold parts the page never shows
            var rendered: CGImage?
            for embedded in PDFImageExtractor.images(on: page, pageIndex: index) {
                let displayFrame = PDFGeometry.displayRect(embedded.frame, on: page)
                let visibleFrame = displayFrame.intersection(visiblePage)
                guard visibleFrame.width > 0.5, visibleFrame.height > 0.5 else { continue }
                if rendered == nil { rendered = PDFRenderer.cgImage(of: page, dpi: 160) }
                guard let cropped = rendered.flatMap({ PDFRenderer.crop($0, of: page, to: visibleFrame) }),
                      let data = NSBitmapImageRep(cgImage: cropped).representation(using: .png, properties: [:]) else { continue }
                let width = max(1, whole(visibleFrame.width * CGFloat(emuPerPoint)))
                let height = max(1, whole(visibleFrame.height * CGFloat(emuPerPoint)))
                images.append(OfficeImage(name: "image\(index + 1)-\(imageNumber).png", data: data, widthEMU: width, heightEMU: height, frame: visibleFrame))
                imageNumber += 1
            }
        }
        var scanImage: OfficeImage?
        var ocr: [OCRTextLine] = []
        if lines.isEmpty {
            images = [] // the whole-page scan below already shows them
            ocr = PDFTextExtraction.ocrLines(on: page)
            if let rendered = PDFRenderer.image(of: page, dpi: 160), let data = rendered.jpegData(compression: 0.82) {
                scanImage = OfficeImage(name: "scan\(index + 1).jpeg", data: data,
                                        widthEMU: whole(size.width * CGFloat(emuPerPoint)),
                                        heightEMU: whole(size.height * CGFloat(emuPerPoint)),
                                        frame: CGRect(origin: .zero, size: size))
            }
        }
        return OfficePage(size: size, lines: lines, words: PDFTextExtraction.words(on: page), ocrLines: ocr, images: images, scanImage: scanImage)
    }

    private static func joinedParagraphs(_ lines: [PDFTextLine]) -> [[PDFTextRun]] {
        var paragraphs: [[PDFTextRun]] = []
        var current: [PDFTextRun] = []
        var previous: PDFTextLine?
        for line in lines {
            let startsNew: Bool
            if let previous {
                let gap = previous.bounds.minY - line.bounds.maxY
                startsNew = gap > max(6, line.bounds.height * 0.7) || abs(line.bounds.minX - previous.bounds.minX) > 28
            } else {
                startsNew = true
            }
            if startsNew, !current.isEmpty {
                paragraphs.append(current)
                current = []
            }
            if !current.isEmpty, let last = current.last {
                current[current.count - 1] = PDFTextRun(text: last.text + " ", fontName: last.fontName, fontSize: last.fontSize, colorHex: last.colorHex)
            }
            current.append(contentsOf: line.runs)
            previous = line
        }
        if !current.isEmpty { paragraphs.append(current) }
        return paragraphs
    }

    private static func wordParagraph(runs: [PDFTextRun]) -> String {
        "<w:p>" + runs.map { run in
            let size = whole(run.fontSize * 2)
            return "<w:r><w:rPr><w:rFonts w:ascii=\"\(run.fontName.xmlEscaped)\" w:hAnsi=\"\(run.fontName.xmlEscaped)\"/><w:color w:val=\"\(run.colorHex)\"/><w:sz w:val=\"\(size)\"/></w:rPr><w:t xml:space=\"preserve\">\(run.text.xmlEscaped)</w:t></w:r>"
        }.joined() + "</w:p>"
    }

    private static func wordParagraph(text: String, fontName: String, size: CGFloat, colorHex: String) -> String {
        wordParagraph(runs: [PDFTextRun(text: text, fontName: fontName, fontSize: size, colorHex: colorHex)])
    }

    private static func wordPicture(id: Int, relationshipID: Int, image: OfficeImage) -> String {
        """
        <w:p><w:r><w:drawing><wp:inline distT="0" distB="0" distL="0" distR="0"><wp:extent cx="\(image.widthEMU)" cy="\(image.heightEMU)"/><wp:docPr id="\(id)" name="Picture \(id)"/><wp:cNvGraphicFramePr><a:graphicFrameLocks noChangeAspect="1"/></wp:cNvGraphicFramePr><a:graphic><a:graphicData uri="http://schemas.openxmlformats.org/drawingml/2006/picture"><pic:pic><pic:nvPicPr><pic:cNvPr id="\(id)" name="\(image.name.xmlEscaped)"/><pic:cNvPicPr/></pic:nvPicPr><pic:blipFill><a:blip r:embed="rId\(relationshipID)"/><a:stretch><a:fillRect/></a:stretch></pic:blipFill><pic:spPr><a:xfrm><a:off x="0" y="0"/><a:ext cx="\(image.widthEMU)" cy="\(image.heightEMU)"/></a:xfrm><a:prstGeom prst="rect"><a:avLst/></a:prstGeom></pic:spPr></pic:pic></a:graphicData></a:graphic></wp:inline></w:drawing></w:r></w:p>
        """
    }

    private static func worksheetXML(for page: OfficePage) -> String {
        let words: [PDFWord]
        if page.words.isEmpty {
            words = page.ocrLines.map { PDFWord(text: $0.text, bounds: $0.bounds) }
        } else {
            words = page.words
        }
        var rows: [[PDFWord]] = []
        for word in words.sorted(by: { abs($0.bounds.maxY - $1.bounds.maxY) > 3 ? $0.bounds.maxY > $1.bounds.maxY : $0.bounds.minX < $1.bounds.minX }) {
            if let last = rows.last, let first = last.first, abs(first.bounds.maxY - word.bounds.maxY) <= 4 {
                rows[rows.count - 1].append(word)
            } else {
                rows.append([word])
            }
        }
        // Words a normal space apart belong in one cell
        let cells = rows.map { row in
            row.sorted { $0.bounds.minX < $1.bounds.minX }.reduce(into: [PDFWord]()) { cells, word in
                if let last = cells.last, word.bounds.minX - last.bounds.maxX < max(last.bounds.height, 6) * 0.6 {
                    cells[cells.count - 1] = PDFWord(text: last.text + " " + word.text, bounds: last.bounds.union(word.bounds))
                } else {
                    cells.append(word)
                }
            }
        }
        let columns = cells.joined().map(\.bounds.minX).sorted().reduce(into: [CGFloat]()) { columns, x in
            if columns.last.map({ x - $0 > 10 }) ?? true { columns.append(x) }
        }
        var rowXML = ""
        for (rowIndex, row) in cells.enumerated() {
            rowXML += "<row r=\"\(rowIndex + 1)\">"
            var used = 0
            for cell in row {
                // Excel calls the file damaged if a row repeats a column or goes backwards
                used = max(used + 1, columns.lastIndex { $0 <= cell.bounds.minX }.map { $0 + 1 } ?? 1)
                let reference = "\(columnName(used))\(rowIndex + 1)"
                if cell.text.range(of: #"^-?(0|[1-9][0-9]{0,14})(\.[0-9]{1,10})?$"#, options: .regularExpression) != nil {
                    rowXML += "<c r=\"\(reference)\"><v>\(cell.text)</v></c>"
                } else {
                    rowXML += "<c r=\"\(reference)\" t=\"inlineStr\"><is><t xml:space=\"preserve\">\(cell.text.xmlEscaped)</t></is></c>"
                }
            }
            rowXML += "</row>"
        }
        return """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main"><sheetData>\(rowXML)</sheetData></worksheet>
        """
    }

    private static func powerPointSlideXML(for page: OfficePage) -> (xml: String, relationships: String, images: [OfficeImage]) {
        var shapes = ""
        var rels = relationship(id: 1, type: "slideLayout", target: "../slideLayouts/slideLayout1.xml")
        var images: [OfficeImage] = []
        var shapeID = 2
        var imageID = 2

        func addText(_ text: String, rect: CGRect, run: PDFTextRun?) {
            let x = whole(rect.minX * CGFloat(emuPerPoint))
            let y = whole((page.size.height - rect.maxY) * CGFloat(emuPerPoint))
            let width = max(20, whole(rect.width * CGFloat(emuPerPoint)))
            let height = max(12, whole(rect.height * CGFloat(emuPerPoint) * 1.3))
            let size = whole((run?.fontSize ?? 12) * 100)
            let font = run?.fontName.xmlEscaped ?? "Helvetica"
            let color = run?.colorHex ?? "000000"
            shapes += """
            <p:sp><p:nvSpPr><p:cNvPr id="\(shapeID)" name="Text \(shapeID)"/><p:cNvSpPr txBox="1"/><p:nvPr/></p:nvSpPr><p:spPr><a:xfrm><a:off x="\(x)" y="\(y)"/><a:ext cx="\(width)" cy="\(height)"/></a:xfrm><a:prstGeom prst="rect"><a:avLst/></a:prstGeom><a:noFill/><a:ln><a:noFill/></a:ln></p:spPr><p:txBody><a:bodyPr wrap="none"/><a:lstStyle/><a:p><a:r><a:rPr lang="en-US" sz="\(size)"><a:solidFill><a:srgbClr val="\(color)"/></a:solidFill><a:latin typeface="\(font)"/></a:rPr><a:t>\(text.xmlEscaped)</a:t></a:r></a:p></p:txBody></p:sp>
            """
            shapeID += 1
        }


        func addPicture(_ image: OfficeImage) {
            let x = whole(image.frame.minX * CGFloat(emuPerPoint))
            let y = whole((page.size.height - image.frame.maxY) * CGFloat(emuPerPoint))
            shapes += """
            <p:pic><p:nvPicPr><p:cNvPr id="\(shapeID)" name="\(image.name.xmlEscaped)"/><p:cNvPicPr><a:picLocks noChangeAspect="1"/></p:cNvPicPr><p:nvPr/></p:nvPicPr><p:blipFill><a:blip r:embed="rId\(imageID)"/><a:stretch><a:fillRect/></a:stretch></p:blipFill><p:spPr><a:xfrm><a:off x="\(x)" y="\(y)"/><a:ext cx="\(image.widthEMU)" cy="\(image.heightEMU)"/></a:xfrm><a:prstGeom prst="rect"><a:avLst/></a:prstGeom></p:spPr></p:pic>
            """
            rels += relationship(id: imageID, type: "image", target: "../media/\(image.name)")
            images.append(image)
            shapeID += 1
            imageID += 1
        }
        // Later shapes sit on top: page text goes over its pictures, recognised text hides under the scan
        for image in page.images { addPicture(image) }
        for line in page.lines { addText(line.text, rect: line.bounds, run: line.runs.first) }
        for line in page.ocrLines { addText(line.text, rect: line.bounds, run: nil) }
        if let scan = page.scanImage { addPicture(scan) }

        let xml = """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <p:sld xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships" xmlns:p="http://schemas.openxmlformats.org/presentationml/2006/main"><p:cSld><p:spTree><p:nvGrpSpPr><p:cNvPr id="1" name=""/><p:cNvGrpSpPr/><p:nvPr/></p:nvGrpSpPr><p:grpSpPr><a:xfrm><a:off x="0" y="0"/><a:ext cx="0" cy="0"/><a:chOff x="0" y="0"/><a:chExt cx="0" cy="0"/></a:xfrm></p:grpSpPr>\(shapes)</p:spTree></p:cSld><p:clrMapOvr><a:masterClrMapping/></p:clrMapOvr></p:sld>
        """
        let relationshipsXML = """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">\(rels)</Relationships>
        """
        return (xml, relationshipsXML, images)
    }

    private static func columnName(_ number: Int) -> String {
        var value = max(1, number)
        var result = ""
        while value > 0 {
            value -= 1
            result = String(format: "%c", 65 + value % 26) + result
            value /= 26
        }
        return result
    }

    private static func imageRelationship(id: Int, name: String) -> String {
        relationship(id: id, type: "image", target: "media/\(name.xmlEscaped)")
    }

    private static func relationship(id: Int, type: String, target: String) -> String {
        "<Relationship Id=\"rId\(id)\" Type=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships/\(type)\" Target=\"\(target)\"/>"
    }

    private static func rootRelationship(target: String) -> String {
        """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="\(target)"/></Relationships>
        """
    }

    private static func contentTypes(overrides: [(String, String)]) -> String {
        let defaults = ["<Default Extension=\"rels\" ContentType=\"application/vnd.openxmlformats-package.relationships+xml\"/>", "<Default Extension=\"xml\" ContentType=\"application/xml\"/>", "<Default Extension=\"png\" ContentType=\"image/png\"/>", "<Default Extension=\"jpeg\" ContentType=\"image/jpeg\"/>"]
        let defaultXML = Array(Set(defaults)).sorted().joined()
        let overrideXML = overrides.map { "<Override PartName=\"\($0.0)\" ContentType=\"\($0.1)\"/>" }.joined()
        return """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">\(defaultXML)\(overrideXML)</Types>
        """
    }

    /// Page boxes and font sizes come from the file, and a number too large for Int would end the app.
    private static func whole(_ value: CGFloat) -> Int { Int(max(-1e9, min(1e9, value)).rounded()) }

    private static func xmlData(_ xml: String) -> Data { Data(xml.utf8) }

    private static func wordStylesXML() -> String {
        """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <w:styles xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main"><w:style w:type="paragraph" w:default="1" w:styleId="Normal"><w:name w:val="Normal"/></w:style></w:styles>
        """
    }

    private static func excelStylesXML() -> String {
        """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <styleSheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main"><fonts count="1"><font><sz val="11"/><name val="Helvetica"/></font></fonts><fills count="1"><fill><patternFill patternType="none"/></fill></fills><borders count="1"><border/></borders><cellStyleXfs count="1"><xf numFmtId="0" fontId="0" fillId="0" borderId="0"/></cellStyleXfs><cellXfs count="1"><xf numFmtId="0" fontId="0" fillId="0" borderId="0" xfId="0"/></cellXfs></styleSheet>
        """
    }

    private static func slideLayoutXML() -> String {
        """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <p:sldLayout xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships" xmlns:p="http://schemas.openxmlformats.org/presentationml/2006/main" type="blank" preserve="1"><p:cSld name="Blank"><p:spTree><p:nvGrpSpPr><p:cNvPr id="1" name=""/><p:cNvGrpSpPr/><p:nvPr/></p:nvGrpSpPr><p:grpSpPr><a:xfrm><a:off x="0" y="0"/><a:ext cx="0" cy="0"/><a:chOff x="0" y="0"/><a:chExt cx="0" cy="0"/></a:xfrm></p:grpSpPr></p:spTree></p:cSld><p:clrMapOvr><a:masterClrMapping/></p:clrMapOvr></p:sldLayout>
        """
    }

    private static func slideMasterXML() -> String {
        """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <p:sldMaster xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships" xmlns:p="http://schemas.openxmlformats.org/presentationml/2006/main"><p:cSld><p:spTree><p:nvGrpSpPr><p:cNvPr id="1" name=""/><p:cNvGrpSpPr/><p:nvPr/></p:nvGrpSpPr><p:grpSpPr><a:xfrm><a:off x="0" y="0"/><a:ext cx="0" cy="0"/><a:chOff x="0" y="0"/><a:chExt cx="0" cy="0"/></a:xfrm></p:grpSpPr></p:spTree></p:cSld><p:clrMap bg1="lt1" tx1="dk1" bg2="lt2" tx2="dk2" accent1="accent1" accent2="accent2" accent3="accent3" accent4="accent4" accent5="accent5" accent6="accent6" hlink="hlink" folHlink="folHlink"/><p:sldLayoutIdLst><p:sldLayoutId id="2147483649" r:id="rId1"/></p:sldLayoutIdLst><p:txStyles><p:titleStyle><a:lvl1pPr algn="ctr"><a:defRPr sz="4400"/></a:lvl1pPr></p:titleStyle><p:bodyStyle><a:lvl1pPr><a:defRPr sz="1800"/></a:lvl1pPr></p:bodyStyle><p:otherStyle><a:lvl1pPr><a:defRPr sz="1800"/></a:lvl1pPr></p:otherStyle></p:txStyles></p:sldMaster>
        """
    }

    private static func themeXML() -> String {
        """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <a:theme xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main" name="Navring"><a:themeElements><a:clrScheme name="Navring"><a:dk1><a:srgbClr val="000000"/></a:dk1><a:lt1><a:srgbClr val="FFFFFF"/></a:lt1><a:dk2><a:srgbClr val="1F1F1F"/></a:dk2><a:lt2><a:srgbClr val="F5F5F5"/></a:lt2><a:accent1><a:srgbClr val="4F81BD"/></a:accent1><a:accent2><a:srgbClr val="C0504D"/></a:accent2><a:accent3><a:srgbClr val="9BBB59"/></a:accent3><a:accent4><a:srgbClr val="8064A2"/></a:accent4><a:accent5><a:srgbClr val="4BACC6"/></a:accent5><a:accent6><a:srgbClr val="F79646"/></a:accent6><a:hlink><a:srgbClr val="0000FF"/></a:hlink><a:folHlink><a:srgbClr val="800080"/></a:folHlink></a:clrScheme><a:fontScheme name="Navring"><a:majorFont><a:latin typeface="Helvetica"/><a:ea typeface=""/><a:cs typeface=""/></a:majorFont><a:minorFont><a:latin typeface="Helvetica"/><a:ea typeface=""/><a:cs typeface=""/></a:minorFont></a:fontScheme><a:fmtScheme name="Navring"><a:fillStyleLst><a:solidFill><a:schemeClr val="phClr"/></a:solidFill><a:solidFill><a:schemeClr val="phClr"/></a:solidFill><a:solidFill><a:schemeClr val="phClr"/></a:solidFill></a:fillStyleLst><a:lnStyleLst><a:ln w="6350"><a:solidFill><a:schemeClr val="phClr"/></a:solidFill></a:ln><a:ln w="6350"><a:solidFill><a:schemeClr val="phClr"/></a:solidFill></a:ln><a:ln w="6350"><a:solidFill><a:schemeClr val="phClr"/></a:solidFill></a:ln></a:lnStyleLst><a:effectStyleLst><a:effectStyle><a:effectLst/></a:effectStyle><a:effectStyle><a:effectLst/></a:effectStyle><a:effectStyle><a:effectLst/></a:effectStyle></a:effectStyleLst><a:bgFillStyleLst><a:solidFill><a:schemeClr val="phClr"/></a:solidFill><a:solidFill><a:schemeClr val="phClr"/></a:solidFill><a:solidFill><a:schemeClr val="phClr"/></a:solidFill></a:bgFillStyleLst></a:fmtScheme></a:themeElements></a:theme>
        """
    }

    private static func throwOfficeCancelled() throws {
        if Task.isCancelled { throw CancellationError() }
    }
}
