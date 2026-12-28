import AppKit
import PDFKit

enum PDFSignEngine {
    static func sign(_ source: URL, destination: URL, placements: [SignPlacement], ink: SignatureInk, password: String? = nil, liveDocument: PDFDocument? = nil) throws {
        guard !placements.isEmpty || liveDocument != nil else { throw ToolError("Place a signature, text, date or tick first") }
        if liveDocument?.isLocked == true, liveDocument?.unlock(withPassword: password ?? "") != true {
            throw ToolError("That password did not unlock \(source.lastPathComponent)")
        }
        let document = if let liveDocument { liveDocument } else { try PDFOpen.document(at: source, password: password) }
        for placement in placements {
            guard placement.pageIndex >= 0, placement.pageIndex < document.pageCount,
                  let page = document.page(at: placement.pageIndex), placement.rect.width > 1, placement.rect.height > 1 else { continue }
            switch placement.kind {
            case .signature:
                guard !ink.isEmpty else { throw ToolError("Draw a signature first") }
                page.addAnnotation(inkAnnotation(ink: ink, in: placement.rect, on: page))
            case .text, .date:
                let text = placement.text.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !text.isEmpty else { continue }
                page.addAnnotation(textAnnotation(text, in: placement.rect, on: page))
            case .tick:
                page.addAnnotation(textAnnotation("✓", in: placement.rect, on: page))
            }
        }
        try PDFEngine.write(document, to: destination, options: [.burnInAnnotationsOption: true])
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
