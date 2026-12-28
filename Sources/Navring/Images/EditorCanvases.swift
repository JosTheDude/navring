import AppKit
import SwiftUI

private func aspectFitRect(image: CGImage, in bounds: CGRect, inset: CGFloat = 12) -> CGRect {
    let available = bounds.insetBy(dx: inset, dy: inset)
    guard available.width > 1, available.height > 1, image.width > 0, image.height > 0 else { return .zero }
    let scale = min(available.width / CGFloat(image.width), available.height / CGFloat(image.height))
    let size = CGSize(width: CGFloat(image.width) * scale, height: CGFloat(image.height) * scale)
    return CGRect(x: available.midX - size.width / 2, y: available.midY - size.height / 2, width: size.width, height: size.height)
}

private func viewPoint(_ normalized: CGPoint, in rect: CGRect) -> CGPoint {
    CGPoint(x: rect.minX + normalized.x * rect.width, y: rect.minY + normalized.y * rect.height)
}

private func normalizedPoint(_ point: CGPoint, in rect: CGRect) -> CGPoint? {
    guard rect.width > 0, rect.height > 0 else { return nil }
    return CGPoint(x: min(max((point.x - rect.minX) / rect.width, 0), 1),
                   y: min(max((point.y - rect.minY) / rect.height, 0), 1))
}

final class AnnotationCanvas: NSView {
    var image: CGImage { didSet { needsDisplay = true } }
    var document: AnnotationDocument
    var tool: AnnotationKind = .arrow
    var colorHex = "#FF3B30"
    var lineWidth = 5.0
    var textToPlace = "Text"
    private var activeID: UUID?
    private var moving = false
    private var lastPoint = CGPoint.zero

    init(image: CGImage, document: AnnotationDocument) {
        self.image = image
        self.document = document
        super.init(frame: .zero)
        wantsLayer = true
    }

    required init?(coder: NSCoder) { nil }

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }

    private var imageRect: CGRect { aspectFitRect(image: image, in: bounds) }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        NSColor(white: 0.12, alpha: 1).setFill()
        dirtyRect.fill()
        let rect = imageRect
        guard rect.width > 1 else { return }
        NSImage(cgImage: image, size: NSSize(width: image.width, height: image.height)).draw(in: rect)
        for annotation in document.annotations { draw(annotation, in: rect) }
        if let selected = document.annotations.first(where: { $0.id == document.selectedID }) {
            let box = viewRect(for: selected.bounds, in: rect).insetBy(dx: -4, dy: -4)
            NSColor.controlAccentColor.setStroke()
            let path = NSBezierPath(rect: box)
            path.lineWidth = 1.5
            path.setLineDash([4, 3], count: 2, phase: 0)
            path.stroke()
        }
    }

    private func viewRect(for normalized: CGRect, in rect: CGRect) -> CGRect {
        let origin = viewPoint(normalized.origin, in: rect)
        return CGRect(x: origin.x, y: origin.y, width: normalized.width * rect.width, height: normalized.height * rect.height)
    }

    private func draw(_ annotation: Annotation, in rect: CGRect) {
        let color = NSColor(cgColor: annotationCGColor(annotation.colorHex)) ?? .red
        let width = max(1, CGFloat(annotation.width) * rect.width / 900)
        switch annotation.kind {
        case .select: break
        case .line, .arrow:
            let a = viewPoint(annotation.start, in: rect), b = viewPoint(annotation.end, in: rect)
            color.setStroke()
            let path = NSBezierPath(); path.lineWidth = width; path.lineCapStyle = .round
            path.move(to: a); path.line(to: b); path.stroke()
            if annotation.kind == .arrow {
                let angle = atan2(b.y - a.y, b.x - a.x)
                let length = max(width * 4, 12)
                let spread = CGFloat.pi / 7
                let head = NSBezierPath()
                head.move(to: b)
                head.line(to: CGPoint(x: b.x - cos(angle - spread) * length, y: b.y - sin(angle - spread) * length))
                head.line(to: CGPoint(x: b.x - cos(angle + spread) * length, y: b.y - sin(angle + spread) * length))
                head.close()
                color.setFill(); head.fill()
            }
        case .box:
            color.setStroke()
            let path = NSBezierPath(rect: viewRect(for: annotation.bounds, in: rect)); path.lineWidth = width; path.stroke()
        case .circle:
            color.setStroke()
            let path = NSBezierPath(ovalIn: viewRect(for: annotation.bounds, in: rect)); path.lineWidth = width; path.stroke()
        case .highlight:
            color.withAlphaComponent(0.32).setFill()
            viewRect(for: annotation.bounds, in: rect).fill()
        case .redact:
            NSColor.black.setFill()
            viewRect(for: annotation.bounds, in: rect).fill()
        case .freehand:
            guard annotation.points.count > 1 else { break }
            color.setStroke()
            let path = NSBezierPath(); path.lineWidth = width; path.lineCapStyle = .round; path.lineJoinStyle = .round
            path.move(to: viewPoint(annotation.points[0], in: rect))
            for point in annotation.points.dropFirst() { path.line(to: viewPoint(point, in: rect)) }
            path.stroke()
        case .step:
            let center = viewPoint(annotation.start, in: rect)
            let radius = max(width * 2.5, rect.width * 0.025)
            color.setFill()
            NSBezierPath(ovalIn: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2)).fill()
            let text = String(annotation.step) as NSString
            let font = NSFont.boldSystemFont(ofSize: radius * 1.1)
            let attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: NSColor.white]
            let size = text.size(withAttributes: attributes)
            text.draw(at: CGPoint(x: center.x - size.width / 2, y: center.y - size.height / 2), withAttributes: attributes)
        case .text:
            let fontSize = max(14, width * 4)
            let attributes: [NSAttributedString.Key: Any] = [.font: NSFont.boldSystemFont(ofSize: fontSize), .foregroundColor: color]
            (annotation.text as NSString).draw(at: viewPoint(annotation.start, in: rect), withAttributes: attributes)
        }
    }

    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        let local = convert(event.locationInWindow, from: nil)
        guard let point = normalizedPoint(local, in: imageRect) else { return }
        document.beginInteraction()
        lastPoint = point
        moving = false
        switch tool {
        case .select:
            if let hit = document.hitTest(point) {
                document.selectedID = hit.id
                activeID = hit.id
                moving = true
            } else {
                document.selectedID = nil
                activeID = nil
                document.endInteraction()
            }
        case .freehand:
            var annotation = document.make(.freehand, at: point, colorHex: colorHex, width: lineWidth)
            annotation.points = [point]
            document.insert(annotation)
            activeID = annotation.id
        case .text, .step:
            let annotation = document.make(tool, at: point, colorHex: colorHex, width: lineWidth, text: textToPlace)
            document.insert(annotation)
            activeID = nil
            document.endInteraction()
        default:
            let annotation = document.make(tool, at: point, colorHex: colorHex, width: lineWidth)
            document.insert(annotation)
            activeID = annotation.id
        }
        needsDisplay = true
    }

    override func mouseDragged(with event: NSEvent) {
        let local = convert(event.locationInWindow, from: nil)
        guard let point = normalizedPoint(local, in: imageRect), let activeID,
              var annotation = document.annotations.first(where: { $0.id == activeID }) else { return }
        if moving {
            let delta = CGPoint(x: point.x - lastPoint.x, y: point.y - lastPoint.y)
            annotation = annotation.moved(by: delta)
        } else {
            switch annotation.kind {
            case .freehand: annotation.points.append(point)
            case .step, .text: annotation.start = point
            default: annotation.end = point
            }
        }
        document.update(annotation)
        lastPoint = point
        needsDisplay = true
    }

    override func mouseUp(with event: NSEvent) {
        document.endInteraction()
        activeID = nil
        moving = false
        needsDisplay = true
    }

    override func keyDown(with event: NSEvent) {
        if event.keyCode == 51 || event.keyCode == 117 {
            document.deleteSelected()
            needsDisplay = true
        } else {
            super.keyDown(with: event)
        }
    }
}

struct AnnotationCanvasView: NSViewRepresentable {
    let image: CGImage
    @ObservedObject var document: AnnotationDocument
    @Binding var tool: AnnotationKind
    var colorHex: String
    var lineWidth: Double
    var textToPlace: String

    func makeNSView(context: Context) -> AnnotationCanvas {
        let view = AnnotationCanvas(image: image, document: document)
        view.tool = tool
        return view
    }

    func updateNSView(_ view: AnnotationCanvas, context: Context) {
        view.image = image
        view.tool = tool
        view.colorHex = colorHex
        view.lineWidth = lineWidth
        view.textToPlace = textToPlace
        view.needsDisplay = true
    }
}

@MainActor final class CropDocument: ObservableObject {
    @Published var cropRect = CGRect(x: 0.1, y: 0.1, width: 0.8, height: 0.8)
    @Published var rotation = 0
    @Published var flipHorizontal = false
    @Published var flipVertical = false

    func resetCrop() { cropRect = CGRect(x: 0.1, y: 0.1, width: 0.8, height: 0.8) }
}

final class CropCanvas: NSView {
    var image: CGImage { didSet { needsDisplay = true } }
    var document: CropDocument
    var aspectRatio: CGFloat?
    private enum DragMode { case none, create, move, topLeft, topRight, bottomLeft, bottomRight }
    private var mode = DragMode.none
    private var startPoint = CGPoint.zero
    private var startRect = CGRect.zero

    init(image: CGImage, document: CropDocument) {
        self.image = image
        self.document = document
        super.init(frame: .zero)
    }
    required init?(coder: NSCoder) { nil }
    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    private var imageRect: CGRect { aspectFitRect(image: image, in: bounds) }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        NSColor(white: 0.12, alpha: 1).setFill(); dirtyRect.fill()
        let rect = imageRect
        NSImage(cgImage: image, size: NSSize(width: image.width, height: image.height)).draw(in: rect)
        let crop = viewRect(document.cropRect, in: rect)
        NSColor.black.withAlphaComponent(0.42).setFill()
        let top = CGRect(x: rect.minX, y: rect.minY, width: rect.width, height: max(0, crop.minY - rect.minY))
        let bottom = CGRect(x: rect.minX, y: crop.maxY, width: rect.width, height: max(0, rect.maxY - crop.maxY))
        let left = CGRect(x: rect.minX, y: crop.minY, width: max(0, crop.minX - rect.minX), height: crop.height)
        let right = CGRect(x: crop.maxX, y: crop.minY, width: max(0, rect.maxX - crop.maxX), height: crop.height)
        [top, bottom, left, right].forEach { $0.fill() }
        NSColor.white.setStroke()
        let border = NSBezierPath(rect: crop); border.lineWidth = 1.5; border.stroke()
        NSColor.controlAccentColor.setFill()
        for point in [crop.origin, CGPoint(x: crop.maxX, y: crop.minY), CGPoint(x: crop.minX, y: crop.maxY), CGPoint(x: crop.maxX, y: crop.maxY)] {
            NSBezierPath(ovalIn: CGRect(x: point.x - 5, y: point.y - 5, width: 10, height: 10)).fill()
        }
    }

    private func viewRect(_ normalized: CGRect, in rect: CGRect) -> CGRect {
        CGRect(x: rect.minX + normalized.minX * rect.width,
               y: rect.minY + normalized.minY * rect.height,
               width: normalized.width * rect.width,
               height: normalized.height * rect.height)
    }

    private func normalizedRect(_ view: CGRect, in rect: CGRect) -> CGRect {
        CGRect(x: (view.minX - rect.minX) / rect.width, y: (view.minY - rect.minY) / rect.height,
               width: view.width / rect.width, height: view.height / rect.height).integralClampedUnit
    }

    private func applyAspect(to rect: CGRect, anchoredAt anchor: CGPoint) -> CGRect {
        guard let aspectRatio, aspectRatio > 0, image.height > 0 else { return rect }
        var output = rect
        let imageRatio = CGFloat(image.width) / CGFloat(image.height)
        output.size.height = output.width * imageRatio / aspectRatio
        if anchor.x < rect.minX { output.origin.x = anchor.x - output.width }
        if anchor.y < rect.minY { output.origin.y = anchor.y - output.height }
        return output
    }

    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        let point = convert(event.locationInWindow, from: nil)
        guard let normalized = normalizedPoint(point, in: imageRect) else { return }
        startPoint = normalized
        startRect = document.cropRect
        let crop = viewRect(document.cropRect, in: imageRect)
        let handles: [(DragMode, CGPoint)] = [(.topLeft, crop.origin), (.topRight, CGPoint(x: crop.maxX, y: crop.minY)),
                                              (.bottomLeft, CGPoint(x: crop.minX, y: crop.maxY)), (.bottomRight, CGPoint(x: crop.maxX, y: crop.maxY))]
        if let handle = handles.first(where: { hypot($0.1.x - point.x, $0.1.y - point.y) < 12 }) {
            mode = handle.0
        } else if document.cropRect.contains(normalized) {
            mode = .move
        } else {
            mode = .create
            document.cropRect = CGRect(origin: normalized, size: .zero)
        }
        needsDisplay = true
    }

    override func mouseDragged(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        guard let normalized = normalizedPoint(point, in: imageRect) else { return }
        var rect = startRect
        switch mode {
        case .none: return
        case .create:
            rect = CGRect(x: min(startPoint.x, normalized.x), y: min(startPoint.y, normalized.y),
                          width: abs(normalized.x - startPoint.x), height: abs(normalized.y - startPoint.y))
            rect = applyAspect(to: rect, anchoredAt: startPoint)
        case .move:
            rect.origin.x += normalized.x - startPoint.x
            rect.origin.y += normalized.y - startPoint.y
        case .topLeft, .topRight, .bottomLeft, .bottomRight:
            let anchor: CGPoint
            switch mode {
            case .topLeft: anchor = CGPoint(x: startRect.maxX, y: startRect.maxY)
            case .topRight: anchor = CGPoint(x: startRect.minX, y: startRect.maxY)
            case .bottomLeft: anchor = CGPoint(x: startRect.maxX, y: startRect.minY)
            default: anchor = startRect.origin
            }
            rect = CGRect(x: min(anchor.x, normalized.x), y: min(anchor.y, normalized.y),
                          width: abs(normalized.x - anchor.x), height: abs(normalized.y - anchor.y))
            rect = applyAspect(to: rect, anchoredAt: anchor)
        }
        let clamped = rect.intersection(CGRect(x: 0, y: 0, width: 1, height: 1))
        if clamped.width > 0.005, clamped.height > 0.005 { document.cropRect = clamped }
        needsDisplay = true
    }

    override func mouseUp(with event: NSEvent) { mode = .none }
}

struct CropCanvasView: NSViewRepresentable {
    let image: CGImage
    @ObservedObject var document: CropDocument
    var aspectRatio: CGFloat?

    func makeNSView(context: Context) -> CropCanvas {
        let view = CropCanvas(image: image, document: document)
        view.aspectRatio = aspectRatio
        return view
    }

    func updateNSView(_ view: CropCanvas, context: Context) {
        view.image = image
        view.aspectRatio = aspectRatio
        view.needsDisplay = true
    }
}

final class RedactionCanvas: NSView {
    var image: CGImage { didSet { needsDisplay = true } }
    var regions: [RedactionRegion]
    var defaultStyle: RedactionStyle = .solid
    var onChange: ([RedactionRegion]) -> Void
    private var activeID: UUID?
    private var startPoint = CGPoint.zero
    private var startRect = CGRect.zero
    private var moving = false

    init(image: CGImage, regions: [RedactionRegion], onChange: @escaping ([RedactionRegion]) -> Void) {
        self.image = image
        self.regions = regions
        self.onChange = onChange
        super.init(frame: .zero)
    }
    required init?(coder: NSCoder) { nil }
    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    private var imageRect: CGRect { aspectFitRect(image: image, in: bounds) }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        NSColor(white: 0.12, alpha: 1).setFill(); dirtyRect.fill()
        let rect = imageRect
        NSImage(cgImage: image, size: NSSize(width: image.width, height: image.height)).draw(in: rect)
        for region in regions where region.enabled {
            let box = CGRect(x: rect.minX + region.rect.minX * rect.width,
                             y: rect.minY + region.rect.minY * rect.height,
                             width: region.rect.width * rect.width,
                             height: region.rect.height * rect.height)
            switch region.style {
            case .solid: NSColor.black.withAlphaComponent(0.88).setFill()
            case .pixelate: NSColor.systemPurple.withAlphaComponent(0.55).setFill()
            case .blur: NSColor.systemBlue.withAlphaComponent(0.45).setFill()
            }
            box.fill()
            NSColor.white.setStroke()
            let path = NSBezierPath(rect: box); path.lineWidth = 1; path.stroke()
        }
    }

    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        let point = convert(event.locationInWindow, from: nil)
        guard let normalized = normalizedPoint(point, in: imageRect) else { return }
        startPoint = normalized
        if let hit = regions.last(where: { $0.rect.insetBy(dx: -0.008, dy: -0.008).contains(normalized) }) {
            activeID = hit.id
            startRect = hit.rect
            moving = true
        } else {
            let region = RedactionRegion(rect: CGRect(origin: normalized, size: .zero), kind: .manual, text: "Manual", style: defaultStyle)
            regions.append(region)
            activeID = region.id
            startRect = region.rect
            moving = false
            onChange(regions)
        }
    }

    override func mouseDragged(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        guard let normalized = normalizedPoint(point, in: imageRect), let activeID,
              let index = regions.firstIndex(where: { $0.id == activeID }) else { return }
        if moving {
            var rect = startRect
            rect.origin.x += normalized.x - startPoint.x
            rect.origin.y += normalized.y - startPoint.y
            regions[index].rect = rect.intersection(CGRect(x: 0, y: 0, width: 1, height: 1))
        } else {
            regions[index].rect = CGRect(x: min(startPoint.x, normalized.x), y: min(startPoint.y, normalized.y),
                                         width: abs(normalized.x - startPoint.x), height: abs(normalized.y - startPoint.y)).integralClampedUnit
        }
        onChange(regions)
        needsDisplay = true
    }

    override func mouseUp(with event: NSEvent) {
        if let activeID, let index = regions.firstIndex(where: { $0.id == activeID }), regions[index].rect.width < 0.005 {
            regions.remove(at: index)
            onChange(regions)
        }
        activeID = nil
        moving = false
    }
}

struct RedactionCanvasView: NSViewRepresentable {
    let image: CGImage
    @Binding var regions: [RedactionRegion]
    var defaultStyle: RedactionStyle

    func makeNSView(context: Context) -> RedactionCanvas {
        RedactionCanvas(image: image, regions: regions) { updated in
            DispatchQueue.main.async { self.regions = updated }
        }
    }

    func updateNSView(_ view: RedactionCanvas, context: Context) {
        view.image = image
        view.regions = regions
        view.defaultStyle = defaultStyle
        view.needsDisplay = true
    }
}
