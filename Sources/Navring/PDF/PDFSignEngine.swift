import AppKit
import PDFKit

enum PDFSignEngine {
    static func sign(_ source: URL, destination: URL, placements: [SignPlacement], ink: SignatureInk, password: String? = nil, liveDocument: PDFDocument? = nil) throws {
        guard !placements.isEmpty else { throw ToolError("Place a signature, text, date or tick first") }
        let document = if let liveDocument { liveDocument } else { try PDFOpen.document(at: source, password: password) }
        for placement in placements {
            guard placement.pageIndex >= 0, placement.pageIndex < document.pageCount,
                  let page = document.page(at: placement.pageIndex), placement.rect.width > 1, placement.rect.height > 1 else { continue }
            switch placement.kind {
            case .signature:
                guard !ink.isEmpty else { throw ToolError("Draw a signature first") }
                page.addAnnotation(inkAnnotation(ink: ink, in: placement.rect))
            case .text, .date:
                let text = placement.text.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !text.isEmpty else { continue }
                page.addAnnotation(textAnnotation(text, in: placement.rect, size: 13))
            case .tick:
                page.addAnnotation(textAnnotation("✓", in: placement.rect, size: 24))
            }
        }
        try PDFEngine.write(document, to: destination, options: [.burnInAnnotationsOption: true])
    }

    static func inkAnnotation(ink: SignatureInk, in rect: CGRect) -> PDFAnnotation {
        let paths = ink.strokes.compactMap { stroke -> NSBezierPath? in
            guard let first = stroke.points.first, stroke.points.count > 1 else { return nil }
            let path = NSBezierPath()
            path.move(to: scaled(first, in: rect))
            for point in stroke.points.dropFirst() { path.line(to: scaled(point, in: rect)) }
            path.lineCapStyle = .round
            path.lineJoinStyle = .round
            return path
        }
        let border = PDFBorder()
        border.style = .solid
        border.lineWidth = max(0.8, (ink.strokes.map(\.width).max() ?? 0.012) * min(rect.width, 220))
        let annotation = PDFAnnotation(bounds: rect, forType: PDFAnnotationSubtype(rawValue: "/Ink"), withProperties: [
            "/InkList": paths,
            "/C": NSColor.black,
        ])
        annotation.border = border
        annotation.color = NSColor.black
        return annotation
    }

    private static func scaled(_ point: CGPoint, in rect: CGRect) -> CGPoint {
        CGPoint(x: point.x * rect.width, y: point.y * rect.height)
    }

    private static func textAnnotation(_ text: String, in rect: CGRect, size: CGFloat) -> PDFAnnotation {
        let annotation = PDFAnnotation(bounds: rect, forType: PDFAnnotationSubtype(rawValue: "/FreeText"), withProperties: [:])
        annotation.contents = text
        annotation.font = NSFont.systemFont(ofSize: size)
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
