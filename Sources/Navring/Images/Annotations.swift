import AppKit
import CoreText
import SwiftUI

enum AnnotationKind: String, CaseIterable, Identifiable, Sendable {
    case select, arrow, line, box, circle, freehand, text, highlight, step, redact
    var id: String { rawValue }
    var title: String {
        switch self {
        case .select: "Select"
        case .arrow: "Arrow"
        case .line: "Line"
        case .box: "Box"
        case .circle: "Circle"
        case .freehand: "Freehand"
        case .text: "Text"
        case .highlight: "Highlight"
        case .step: "Step"
        case .redact: "Redact"
        }
    }
    var symbol: String {
        switch self {
        case .select: "cursorarrow"
        case .arrow: "arrow.up.right"
        case .line: "line.diagonal"
        case .box: "rectangle"
        case .circle: "circle"
        case .freehand: "scribble"
        case .text: "textformat"
        case .highlight: "highlighter"
        case .step: "1.circle"
        case .redact: "eye.slash"
        }
    }
}

struct Annotation: Identifiable, Equatable, Sendable {
    var id = UUID()
    var kind: AnnotationKind
    /// Unit coordinates, origin at the image's top left.
    var start: CGPoint
    var end: CGPoint
    var points: [CGPoint] = []
    var text: String = ""
    var step: Int = 1
    var colorHex: String
    var width: Double

    var bounds: CGRect {
        if kind == .freehand, !points.isEmpty {
            let xs = points.map(\.x), ys = points.map(\.y)
            guard let minX = xs.min(), let maxX = xs.max(), let minY = ys.min(), let maxY = ys.max() else { return .null }
            return CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
        }
        if kind == .step {
            let radius = max(width * 4 / 1000, 0.025)
            return CGRect(x: start.x - radius, y: start.y - radius, width: radius * 2, height: radius * 2)
        }
        if kind == .text {
            return CGRect(x: start.x, y: start.y, width: max(0.04, Double(text.count) * width * 0.0025), height: max(0.04, width * 0.008))
        }
        return CGRect(x: min(start.x, end.x), y: min(start.y, end.y), width: abs(end.x - start.x), height: abs(end.y - start.y))
    }

    func moved(by delta: CGPoint) -> Annotation {
        var copy = self
        copy.start.x += delta.x; copy.start.y += delta.y
        copy.end.x += delta.x; copy.end.y += delta.y
        copy.points = points.map { CGPoint(x: $0.x + delta.x, y: $0.y + delta.y) }
        return copy
    }
}

@MainActor final class AnnotationDocument: ObservableObject {
    @Published private(set) var annotations: [Annotation]
    @Published var selectedID: UUID?
    @Published var canUndo = false
    @Published var canRedo = false
    private var undoStack: [[Annotation]] = []
    private var redoStack: [[Annotation]] = []
    private var interactionSnapshot: [Annotation]?

    init(annotations: [Annotation] = []) {
        self.annotations = annotations
    }

    func beginInteraction() {
        if interactionSnapshot == nil { interactionSnapshot = annotations }
    }

    func endInteraction() {
        guard let snapshot = interactionSnapshot else { return }
        interactionSnapshot = nil
        if snapshot != annotations { pushUndo(snapshot) }
    }

    func insert(_ annotation: Annotation) {
        annotations.append(annotation)
        selectedID = annotation.id
    }

    func make(_ kind: AnnotationKind, at point: CGPoint, colorHex: String, width: Double, text: String = "") -> Annotation {
        var annotation = Annotation(kind: kind, start: point, end: point, text: text, colorHex: colorHex, width: width)
        if kind == .step {
            annotation.step = (annotations.filter { $0.kind == .step }.map(\.step).max() ?? 0) + 1
        }
        return annotation
    }

    func update(_ annotation: Annotation) {
        guard let index = annotations.firstIndex(where: { $0.id == annotation.id }) else { return }
        annotations[index] = annotation
    }

    func deleteSelected() {
        guard let selectedID, annotations.contains(where: { $0.id == selectedID }) else { return }
        pushUndo(annotations)
        annotations.removeAll { $0.id == selectedID }
        self.selectedID = nil
    }

    func dropIfEmpty(_ id: UUID) {
        guard let annotation = annotations.first(where: { $0.id == id }), annotation.bounds.size == .zero else { return }
        annotations.removeAll { $0.id == id }
        selectedID = nil
    }

    func hitTest(_ point: CGPoint) -> Annotation? {
        for annotation in annotations.reversed() {
            let margin = max(0.012, annotation.width / 500)
            if annotation.bounds.insetBy(dx: -margin, dy: -margin).contains(point) { return annotation }
        }
        return nil
    }

    func undo() {
        guard let previous = undoStack.popLast() else { return }
        redoStack.append(annotations)
        annotations = previous
        selectedID = nil
        refresh()
    }

    func redo() {
        guard let next = redoStack.popLast() else { return }
        undoStack.append(annotations)
        annotations = next
        selectedID = nil
        refresh()
    }

    private func pushUndo(_ snapshot: [Annotation]) {
        undoStack.append(snapshot)
        redoStack.removeAll()
        refresh()
    }

    private func refresh() {
        canUndo = !undoStack.isEmpty
        canRedo = !redoStack.isEmpty
    }
}

func annotationCGColor(_ hex: String, alpha: CGFloat = 1) -> CGColor {
    var digits = hex.hasPrefix("#") ? String(hex.dropFirst()) : hex
    if digits.count != 6 { digits = "FF3B30" }
    let value = UInt32(digits, radix: 16) ?? 0xFF3B30
    return CGColor(srgbRed: CGFloat(value >> 16 & 255) / 255,
                   green: CGFloat(value >> 8 & 255) / 255,
                   blue: CGFloat(value & 255) / 255,
                   alpha: alpha)
}

enum AnnotationRenderer {
    static func render(_ image: CGImage, annotations: [Annotation]) throws -> CGImage {
        let width = image.width, height = image.height
        let context = try ImageEngine.bitmapContext(width: width, height: height, colorSpace: image.colorSpace)
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        for annotation in annotations { draw(annotation, in: context, imageSize: CGSize(width: width, height: height)) }
        guard let output = context.makeImage() else { throw ToolError("The annotation could not be rendered.") }
        return output
    }

    private static func point(_ normalized: CGPoint, size: CGSize) -> CGPoint {
        CGPoint(x: normalized.x * size.width, y: (1 - normalized.y) * size.height)
    }

    private static func rect(from start: CGPoint, to end: CGPoint, size: CGSize) -> CGRect {
        let a = point(start, size: size), b = point(end, size: size)
        return CGRect(x: min(a.x, b.x), y: min(a.y, b.y), width: abs(b.x - a.x), height: abs(b.y - a.y))
    }

    private static func scaledWidth(_ annotation: Annotation, size: CGSize) -> CGFloat {
        max(1, CGFloat(annotation.width) * max(1, min(size.width, size.height) / 900))
    }

    static func draw(_ annotation: Annotation, in context: CGContext, imageSize size: CGSize) {
        let color = annotationCGColor(annotation.colorHex)
        let lineWidth = scaledWidth(annotation, size: size)
        context.saveGState()
        context.setStrokeColor(color)
        context.setFillColor(color)
        context.setLineWidth(lineWidth)
        context.setLineCap(.round)
        context.setLineJoin(.round)

        switch annotation.kind {
        case .select:
            break
        case .line, .arrow:
            let a = point(annotation.start, size: size), b = point(annotation.end, size: size)
            // An arrow's line stops inside the head, or its round end sticks out past the tip
            let length = hypot(b.x - a.x, b.y - a.y)
            let reach = annotation.kind == .arrow && length > 0 ? max(0, 1 - lineWidth * 3 / length) : 1
            context.beginPath(); context.move(to: a)
            context.addLine(to: CGPoint(x: a.x + (b.x - a.x) * reach, y: a.y + (b.y - a.y) * reach)); context.strokePath()
            if annotation.kind == .arrow { drawArrowhead(from: a, to: b, width: lineWidth, color: color, in: context) }
        case .box:
            context.stroke(rect(from: annotation.start, to: annotation.end, size: size), width: lineWidth)
        case .circle:
            context.strokeEllipse(in: rect(from: annotation.start, to: annotation.end, size: size))
        case .highlight:
            context.setFillColor(annotationCGColor(annotation.colorHex, alpha: 0.32))
            context.fill(rect(from: annotation.start, to: annotation.end, size: size))
        case .redact:
            context.setFillColor(CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 1))
            // Whole pixels, so no half-covered row survives at the edge
            context.fill(rect(from: annotation.start, to: annotation.end, size: size).integral)
        case .freehand:
            guard annotation.points.count > 1 else { break }
            context.beginPath()
            context.move(to: point(annotation.points[0], size: size))
            for freehandPoint in annotation.points.dropFirst() { context.addLine(to: point(freehandPoint, size: size)) }
            context.strokePath()
        case .step:
            let center = point(annotation.start, size: size)
            let radius = max(lineWidth * 2.5, min(size.width, size.height) * 0.025)
            context.fillEllipse(in: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2))
            drawText(String(annotation.step), at: center, size: radius * 1.15, color: CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1), centered: true, in: context)
        case .text:
            let fontSize = max(14, lineWidth * 4)
            var anchor = point(annotation.start, size: size)
            anchor.y -= fontSize
            drawText(annotation.text, at: anchor, size: fontSize, color: color, centered: false, in: context)
        }
        context.restoreGState()
    }

    private static func drawArrowhead(from a: CGPoint, to b: CGPoint, width: CGFloat, color: CGColor, in context: CGContext) {
        let angle = atan2(b.y - a.y, b.x - a.x)
        let length = max(width * 4, 14)
        let spread = CGFloat.pi / 7
        let p1 = CGPoint(x: b.x - cos(angle - spread) * length, y: b.y - sin(angle - spread) * length)
        let p2 = CGPoint(x: b.x - cos(angle + spread) * length, y: b.y - sin(angle + spread) * length)
        context.saveGState()
        context.setFillColor(color)
        context.beginPath()
        context.move(to: b); context.addLine(to: p1); context.addLine(to: p2); context.closePath()
        context.fillPath()
        context.restoreGState()
    }

    private static func drawText(_ text: String, at position: CGPoint, size: CGFloat, color: CGColor, centered: Bool, in context: CGContext) {
        guard !text.isEmpty, let font = CTFontCreateWithName("Helvetica-Bold" as CFString, size, nil) as CTFont? else { return }
        let attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color]
        let attributed = NSAttributedString(string: text, attributes: attributes)
        let line = CTLineCreateWithAttributedString(attributed)
        var origin = position
        if centered {
            let bounds = CTLineGetBoundsWithOptions(line, .useOpticalBounds)
            origin.x -= bounds.width / 2
            origin.y -= CTFontGetCapHeight(font) / 2
        }
        context.saveGState()
        context.textPosition = origin
        CTLineDraw(line, context)
        context.restoreGState()
    }
}
