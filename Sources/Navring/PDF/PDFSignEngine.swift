import AppKit
import PDFKit

enum PDFSignEngine {
    /// `opened` is what the person saw while signing. The file itself may have changed since.
    static func sign(_ source: URL, destination: URL, placements: [SignPlacement], ink: SignatureInk, password: String? = nil, formValues: [PDFFormFieldValue] = [], opened: PDFInput? = nil) throws {
        guard !placements.isEmpty || !formValues.isEmpty else { throw ToolError("Place a signature, text, date or tick first") }
        let input = try opened ?? PDFInput(source)
        let document = try input.document(password: password)
        apply(formValues, to: document)
        for placement in placements {
            if Task.isCancelled { throw CancellationError() }
            guard placement.pageIndex >= 0, placement.pageIndex < document.pageCount,
                  let page = document.page(at: placement.pageIndex), placement.rect.width > 1, placement.rect.height > 1 else { continue }
            switch placement.kind {
            case .signature:
                let placedInk = placement.ink ?? ink
                guard !placedInk.isEmpty else { throw ToolError("Draw a signature first") }
                page.addAnnotation(inkAnnotation(ink: placedInk, in: placement.rect, on: page))
            case .text, .date:
                let text = placement.text.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !text.isEmpty else { continue }
                page.addAnnotation(textAnnotation(text, in: placement.rect, on: page))
            case .tick:
                page.addAnnotation(textAnnotation("✓", in: placement.rect, on: page))
            }
        }
        var options: [PDFDocumentWriteOption: Any] = [.burnInAnnotationsOption: true]
        if let protection = try PDFEngine.protectionOptions(for: [input], password: password) {
            options.merge(protection) { _, new in new }
        }
        if Task.isCancelled { throw CancellationError() }
        try PDFEngine.write(document, to: destination, options: options)
    }

    static func formValues(in document: PDFDocument, pages: Range<Int>? = nil) -> [PDFFormFieldValue] {
        (pages ?? 0..<document.pageCount).flatMap { pageIndex in
            guard let page = document.page(at: pageIndex) else { return [PDFFormFieldValue]() }
            return page.annotations.enumerated().compactMap { annotationIndex, annotation in
                guard annotation.type == "Widget" else { return nil }
                return PDFFormFieldValue(
                    pageIndex: pageIndex,
                    annotationIndex: annotationIndex,
                    fieldType: annotation.widgetFieldType.rawValue,
                    stringValue: annotation.widgetStringValue,
                    buttonState: annotation.buttonWidgetState.rawValue,
                    buttonStateString: annotation.buttonWidgetStateString
                )
            }
        }
    }

    private static func apply(_ values: [PDFFormFieldValue], to document: PDFDocument) {
        for value in values {
            guard let page = document.page(at: value.pageIndex), page.annotations.indices.contains(value.annotationIndex) else { continue }
            let annotation = page.annotations[value.annotationIndex]
            guard annotation.type == "Widget" else { continue }
            switch PDFAnnotationWidgetSubtype(rawValue: value.fieldType) {
            case .text, .choice:
                annotation.widgetStringValue = value.stringValue
            case .button:
                annotation.buttonWidgetStateString = value.buttonStateString
                if let state = PDFWidgetCellState(rawValue: value.buttonState) {
                    annotation.buttonWidgetState = state
                }
            default:
                annotation.widgetStringValue = value.stringValue
            }
        }
    }

    static func inkAnnotation(ink: SignatureInk, in rect: CGRect, on page: PDFPage) -> PDFAnnotation {
        // Strokes are laid out as the page is seen, then turned back into page space: a rotated page would show them sideways
        let shown = PDFGeometry.displayRect(rect, on: page), toPage = page.transform(for: .cropBox).inverted()
        func scaled(_ point: CGPoint) -> CGPoint {
            let p = CGPoint(x: shown.minX + point.x * shown.width, y: shown.minY + point.y * shown.height).applying(toPage)
            return CGPoint(x: p.x - rect.minX, y: p.y - rect.minY)
        }
        let paths = ink.strokes.compactMap { stroke -> NSBezierPath? in
            guard let first = stroke.points.first, stroke.points.count > 1 else { return nil }
            let path = NSBezierPath()
            path.move(to: scaled(first))
            for point in stroke.points.dropFirst() { path.line(to: scaled(point)) }
            path.lineCapStyle = .round
            path.lineJoinStyle = .round
            return path
        }
        let border = PDFBorder()
        border.style = .solid
        border.lineWidth = max(0.8, (ink.strokes.map(\.width).max() ?? 0.012) * shown.width)
        let annotation = PDFAnnotation(bounds: rect, forType: PDFAnnotationSubtype(rawValue: "/Ink"), withProperties: [
            "/InkList": paths,
            "/C": NSColor.black,
        ])
        annotation.border = border
        annotation.color = NSColor.black
        return annotation
    }

    /// Text grows with its box, in the editor and on the page alike.
    static func fontSize(boxHeight: CGFloat) -> CGFloat { boxHeight * 0.72 }

    private static func textAnnotation(_ text: String, in rect: CGRect, on page: PDFPage) -> PDFAnnotation {
        let annotation = PDFAnnotation(bounds: rect, forType: PDFAnnotationSubtype(rawValue: "/FreeText"), withProperties: [:])
        annotation.contents = text
        annotation.font = NSFont.systemFont(ofSize: fontSize(boxHeight: PDFGeometry.displayRect(rect, on: page).height))
        annotation.fontColor = NSColor.black
        annotation.color = NSColor.clear
        annotation.alignment = .center
        return annotation
    }

    /// A signature for people who cannot draw one: the outlines of a handwriting font, thin enough to read as pen strokes.
    static func typedInk(_ name: String) -> SignatureInk {
        let font = CTFontCreateWithName("SnellRoundhand" as CFString, 100, nil)
        let text = NSAttributedString(string: name.trimmingCharacters(in: .whitespacesAndNewlines), attributes: [.font: font])
        let outline = CGMutablePath()
        for run in CTLineGetGlyphRuns(CTLineCreateWithAttributedString(text)) as? [CTRun] ?? [] {
            let count = CTRunGetGlyphCount(run), all = CFRange(location: 0, length: 0)
            var glyphs = [CGGlyph](repeating: 0, count: count), positions = [CGPoint](repeating: .zero, count: count)
            CTRunGetGlyphs(run, all, &glyphs)
            CTRunGetPositions(run, all, &positions)
            // The run's own font, which is another one for letters the handwriting font lacks
            let attributes = CTRunGetAttributes(run) as? [NSAttributedString.Key: Any]
            let runFont = attributes?[.font] as? NSFont ?? font as NSFont
            for (glyph, position) in zip(glyphs, positions) {
                guard let shape = CTFontCreatePathForGlyph(runFont, glyph, nil) else { continue }
                outline.addPath(shape, transform: CGAffineTransform(translationX: position.x, y: position.y))
            }
        }
        let box = outline.boundingBoxOfPath
        guard !box.isNull, box.width > 0, box.height > 0 else { return SignatureInk(strokes: []) }
        // Placed signatures start at 170 by 70 points
        let scale = min(170 * 0.94 / box.width, 70 * 0.86 / box.height)
        func unit(_ point: CGPoint) -> CGPoint {
            CGPoint(x: 0.5 + (point.x - box.midX) * scale / 170, y: 0.5 + (point.y - box.midY) * scale / 70)
        }
        var strokes: [SignatureStroke] = [], points: [CGPoint] = []
        func finish() {
            if points.count > 1 { strokes.append(SignatureStroke(points: points, width: 0.006)) }
            points = []
        }
        outline.flattened(threshold: 0.5).applyWithBlock { element in
            switch element.pointee.type {
            case .moveToPoint: finish(); points = [unit(element.pointee.points[0])]
            case .addLineToPoint: points.append(unit(element.pointee.points[0]))
            case .closeSubpath: if let first = points.first { points.append(first) }; finish()
            default: break
            }
        }
        finish()
        return SignatureInk(strokes: strokes)
    }

    static func image(of ink: SignatureInk, size: CGSize, color: NSColor = .black) -> NSImage {
        NSImage(size: size, flipped: false) { rect in
            color.setStroke()
            for stroke in ink.strokes {
                guard let first = stroke.points.first, stroke.points.count > 1 else { continue }
                let path = NSBezierPath()
                path.lineWidth = max(1, stroke.width * rect.width)
                path.lineCapStyle = .round
                path.lineJoinStyle = .round
                path.move(to: CGPoint(x: first.x * rect.width, y: first.y * rect.height))
                for point in stroke.points.dropFirst() {
                    path.line(to: CGPoint(x: point.x * rect.width, y: point.y * rect.height))
                }
                path.stroke()
            }
            return true
        }
    }
}
