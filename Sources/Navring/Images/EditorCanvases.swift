import AppKit
import SwiftUI

private func aspectFitRect(image: CGImage, in bounds: CGRect, inset: CGFloat = 12) -> CGRect {
    let available = bounds.insetBy(dx: inset, dy: inset)
    guard available.width > 1, available.height > 1, image.width > 0, image.height > 0 else { return .zero }
    let scale = min(available.width / CGFloat(image.width), available.height / CGFloat(image.height))
    let size = CGSize(width: CGFloat(image.width) * scale, height: CGFloat(image.height) * scale)
    return CGRect(x: available.midX - size.width / 2, y: available.midY - size.height / 2, width: size.width, height: size.height)
}

/// Scaling a photo down costs more than a frame allows, so the canvases keep the result between mouse moves.
@MainActor private final class CanvasPicture {
    private var drawn: (image: CGImage, rect: CGRect, picture: NSImage)?

    func draw(_ image: CGImage, in rect: CGRect) {
        // Whole points, so the kept picture lands on the screen's own pixels and stays as sharp
        let frame = rect.integral
        guard !frame.isEmpty else { return }
        if drawn?.image !== image || drawn?.rect != rect {
            // AppKit makes the bitmap at the screen's scale, and again when that scale changes
            let picture = NSImage(size: frame.size, flipped: true) { _ in
                NSImage(cgImage: image, size: NSSize(width: image.width, height: image.height))
                    .draw(in: rect.offsetBy(dx: -frame.minX, dy: -frame.minY))
                return true
            }
            picture.cacheMode = .always
            drawn = (image, rect, picture)
        }
        drawn?.picture.draw(in: frame)
    }
}

private func viewPoint(_ normalized: CGPoint, in rect: CGRect) -> CGPoint {
    CGPoint(x: rect.minX + normalized.x * rect.width, y: rect.minY + normalized.y * rect.height)
}

private func normalizedPoint(_ point: CGPoint, in rect: CGRect) -> CGPoint? {
    guard rect.width > 0, rect.height > 0 else { return nil }
    return CGPoint(x: min(max((point.x - rect.minX) / rect.width, 0), 1),
                   y: min(max((point.y - rect.minY) / rect.height, 0), 1))
}

enum CropCorner: Sendable {
    case topLeft, topRight, bottomLeft, bottomRight
}

enum CropGeometry {
    static func clampedInside(_ rect: CGRect) -> CGRect {
        let width = min(max(rect.width, 0), 1)
        let height = min(max(rect.height, 0), 1)
        guard width > 0, height > 0 else { return CGRect(x: 0, y: 0, width: width, height: height) }
        return CGRect(x: min(max(rect.minX, 0), 1 - width),
                      y: min(max(rect.minY, 0), 1 - height),
                      width: width, height: height)
    }

    static func applyingAspect(_ ratio: CGFloat?, centeredOn rect: CGRect, imageAspect: CGFloat) -> CGRect {
        guard let ratio, ratio.isFinite, ratio > 0, imageAspect.isFinite, imageAspect > 0 else { return clampedInside(rect) }
        var width = min(max(rect.width, 0.005), 1)
        var height = width * imageAspect / ratio
        if height > 1 {
            height = 1
            width = height * ratio / imageAspect
        }
        if width > 1 {
            width = 1
            height = width * imageAspect / ratio
        }
        return clampedInside(CGRect(x: rect.midX - width / 2, y: rect.midY - height / 2, width: width, height: height))
    }

    static func resized(startRect: CGRect, corner: CropCorner, to point: CGPoint, aspectRatio: CGFloat?, imageAspect: CGFloat) -> CGRect {
        let anchor: CGPoint
        switch corner {
        case .topLeft: anchor = CGPoint(x: startRect.maxX, y: startRect.maxY)
        case .topRight: anchor = CGPoint(x: startRect.minX, y: startRect.maxY)
        case .bottomLeft: anchor = CGPoint(x: startRect.maxX, y: startRect.minY)
        case .bottomRight: anchor = startRect.origin
        }
        let signX: CGFloat = point.x >= anchor.x ? 1 : -1
        let signY: CGFloat = point.y >= anchor.y ? 1 : -1
        var width = abs(point.x - anchor.x)
        var height = abs(point.y - anchor.y)
        if let aspectRatio, aspectRatio.isFinite, aspectRatio > 0, imageAspect.isFinite, imageAspect > 0 {
            let horizontalNeed = width * imageAspect / aspectRatio
            var wantedHeight = max(height, horizontalNeed)
            let availableWidth = signX > 0 ? 1 - anchor.x : anchor.x
            let availableHeight = signY > 0 ? 1 - anchor.y : anchor.y
            let heightAllowedByWidth = availableWidth * imageAspect / aspectRatio
            wantedHeight = min(wantedHeight, availableHeight, heightAllowedByWidth)
            height = wantedHeight
            width = height * aspectRatio / imageAspect
        }
        let x = signX > 0 ? anchor.x : anchor.x - width
        let y = signY > 0 ? anchor.y : anchor.y - height
        return clampedInside(CGRect(x: x, y: y, width: width, height: height))
    }

    static func moved(_ rect: CGRect, by delta: CGPoint) -> CGRect {
        clampedInside(rect.offsetBy(dx: delta.x, dy: delta.y))
    }

    static func keyboardResized(_ rect: CGRect, horizontalDelta: CGFloat, verticalDelta: CGFloat,
                                aspectRatio: CGFloat?, imageAspect: CGFloat) -> CGRect {
        var width = max(0.005, rect.width + horizontalDelta)
        var height = max(0.005, rect.height + verticalDelta)
        if let aspectRatio, aspectRatio.isFinite, aspectRatio > 0, imageAspect.isFinite, imageAspect > 0 {
            if horizontalDelta != 0 {
                height = width * imageAspect / aspectRatio
            } else {
                width = height * aspectRatio / imageAspect
            }
            // Keeps the ratio when the crop would outgrow the picture
            return applyingAspect(aspectRatio, centeredOn: CGRect(x: rect.minX, y: rect.minY, width: width, height: height), imageAspect: imageAspect)
        }
        return clampedInside(CGRect(x: rect.minX, y: rect.minY, width: width, height: height))
    }

    static func aspectRatio(of rect: CGRect, imageAspect: CGFloat) -> CGFloat? {
        guard rect.height > 0, imageAspect > 0 else { return nil }
        return rect.width * imageAspect / rect.height
    }
}

private func arrowDelta(for event: NSEvent) -> CGPoint? {
    let amount: CGFloat = event.modifierFlags.contains(.shift) ? 0.05 : 0.01
    switch event.keyCode {
    case 123: return CGPoint(x: -amount, y: 0)
    case 124: return CGPoint(x: amount, y: 0)
    case 125: return CGPoint(x: 0, y: amount)
    case 126: return CGPoint(x: 0, y: -amount)
    default: return nil
    }
}

private func drawFocusRingIfNeeded(_ view: NSView) {
    guard (view.window?.firstResponder as? NSView) == view else { return }
    NSColor.controlAccentColor.setStroke()
    let path = NSBezierPath(roundedRect: view.bounds.insetBy(dx: 2, dy: 2), xRadius: 6, yRadius: 6)
    path.lineWidth = 2
    path.stroke()
}

private func configureCanvasAccessibility(_ view: NSView, label: String) {
    view.setAccessibilityElement(true)
    view.setAccessibilityRole(.group)
    view.setAccessibilityLabel(label)
    view.setAccessibilityHelp("Arrow keys move the selection. Option+arrow keys resize it. Shift makes bigger steps. The [ and ] keys change the selection. Delete removes it.")
}

final class AnnotationCanvas: NSView {
    var image: CGImage { didSet { needsDisplay = true } }
    private let picture = CanvasPicture()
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
        configureCanvasAccessibility(self, label: "Annotation editor")
        updateAccessibilityValue()
    }

    required init?(coder: NSCoder) { nil }

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }

    override func becomeFirstResponder() -> Bool {
        let accepted = super.becomeFirstResponder()
        needsDisplay = true
        return accepted
    }

    override func resignFirstResponder() -> Bool {
        let accepted = super.resignFirstResponder()
        needsDisplay = true
        return accepted
    }

    private var imageRect: CGRect { aspectFitRect(image: image, in: bounds) }

    func updateAccessibilityValue() {
        if let selected = document.annotations.first(where: { $0.id == document.selectedID }) {
            setAccessibilityValue("\(document.annotations.count) annotations, \(selected.kind.title) selected")
        } else {
            setAccessibilityValue("\(document.annotations.count) annotations")
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        NSColor(white: 0.12, alpha: 1).setFill()
        dirtyRect.fill()
        let rect = imageRect
        guard rect.width > 1 else { return }
        picture.draw(image, in: rect)
        for annotation in document.annotations { draw(annotation, in: rect) }
        if let selected = document.annotations.first(where: { $0.id == document.selectedID }) {
            let box = viewRect(for: selected.bounds, in: rect).insetBy(dx: -4, dy: -4)
            NSColor.controlAccentColor.setStroke()
            let path = NSBezierPath(rect: box)
            path.lineWidth = 1.5
            path.setLineDash([4, 3], count: 2, phase: 0)
            path.stroke()
        }
        drawFocusRingIfNeeded(self)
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

    private func clampedInside(_ annotation: Annotation) -> Annotation {
        let bounds = annotation.bounds
        var shift = CGPoint.zero
        if bounds.minX < 0 { shift.x = -bounds.minX }
        else if bounds.maxX > 1 { shift.x = 1 - bounds.maxX }
        if bounds.minY < 0 { shift.y = -bounds.minY }
        else if bounds.maxY > 1 { shift.y = 1 - bounds.maxY }
        return shift == .zero ? annotation : annotation.moved(by: shift)
    }

    private func resized(_ annotation: Annotation, by delta: CGPoint) -> Annotation {
        var copy = annotation
        switch annotation.kind {
        case .freehand:
            let bounds = annotation.bounds
            guard bounds.width > 0.0001, bounds.height > 0.0001 else { return annotation }
            let scaleX = max(0.01, bounds.width + delta.x) / bounds.width
            let scaleY = max(0.01, bounds.height + delta.y) / bounds.height
            func scaled(_ point: CGPoint) -> CGPoint {
                CGPoint(x: bounds.minX + (point.x - bounds.minX) * scaleX,
                        y: bounds.minY + (point.y - bounds.minY) * scaleY)
            }
            copy.start = scaled(copy.start)
            copy.end = scaled(copy.end)
            copy.points = copy.points.map(scaled)
        case .text, .step:
            let direction = delta.x != 0 ? delta.x : delta.y
            copy.width = max(2, copy.width + Double(direction) * 100)
        default:
            copy.end.x += delta.x
            copy.end.y += delta.y
        }
        return clampedInside(copy)
    }

    private func cycleSelection(forward: Bool) {
        guard !document.annotations.isEmpty else { return }
        let annotations = document.annotations
        let next: Int
        if let selectedID = document.selectedID, let index = annotations.firstIndex(where: { $0.id == selectedID }) {
            next = (index + (forward ? 1 : -1) + annotations.count) % annotations.count
        } else {
            next = forward ? 0 : annotations.count - 1
        }
        document.selectedID = annotations[next].id
        updateAccessibilityValue()
        needsDisplay = true
    }

    override func keyDown(with event: NSEvent) {
        if event.keyCode == 51 || event.keyCode == 117 {
            document.deleteSelected()
            updateAccessibilityValue()
            needsDisplay = true
            return
        }
        if let bracket = event.charactersIgnoringModifiers, bracket == "[" || bracket == "]" {
            guard !document.annotations.isEmpty else {
                super.keyDown(with: event)
                return
            }
            cycleSelection(forward: bracket == "]")
            return
        }
        guard let delta = arrowDelta(for: event),
              let selectedID = document.selectedID,
              let annotation = document.annotations.first(where: { $0.id == selectedID }) else {
            super.keyDown(with: event)
            return
        }
        document.beginInteraction()
        let updated = event.modifierFlags.contains(.option) ? resized(annotation, by: delta) : clampedInside(annotation.moved(by: delta))
        document.update(updated)
        document.endInteraction()
        updateAccessibilityValue()
        needsDisplay = true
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
        view.updateAccessibilityValue()
        view.needsDisplay = true
    }
}

@MainActor final class CropDocument: ObservableObject {
    @Published var cropRect = CGRect(x: 0.1, y: 0.1, width: 0.8, height: 0.8)
    @Published var rotation = 0
    @Published var flipHorizontal = false
    @Published var flipVertical = false

    /// What was done to the picture, to tell whether anything changed.
    var edits: [CGFloat] {
        [cropRect.minX, cropRect.minY, cropRect.width, cropRect.height, CGFloat(rotation), flipHorizontal ? 1 : 0, flipVertical ? 1 : 0]
    }

    func resetCrop() { cropRect = CGRect(x: 0.1, y: 0.1, width: 0.8, height: 0.8) }
}

final class CropCanvas: NSView {
    var image: CGImage { didSet { needsDisplay = true } }
    private let picture = CanvasPicture()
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
        configureCanvasAccessibility(self, label: "Crop editor")
        updateAccessibilityValue()
    }
    required init?(coder: NSCoder) { nil }
    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }

    override func becomeFirstResponder() -> Bool {
        let accepted = super.becomeFirstResponder()
        needsDisplay = true
        return accepted
    }

    override func resignFirstResponder() -> Bool {
        let accepted = super.resignFirstResponder()
        needsDisplay = true
        return accepted
    }

    private var imageRect: CGRect { aspectFitRect(image: image, in: bounds) }

    private var imageAspect: CGFloat { CGFloat(image.width) / CGFloat(max(1, image.height)) }

    func updateAccessibilityValue() {
        let crop = document.cropRect
        setAccessibilityValue("Crop left \(Int((crop.minX * 100).rounded())) percent, top \(Int((crop.minY * 100).rounded())) percent, width \(Int((crop.width * 100).rounded())) percent, height \(Int((crop.height * 100).rounded())) percent")
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        NSColor(white: 0.12, alpha: 1).setFill(); dirtyRect.fill()
        let rect = imageRect
        picture.draw(image, in: rect)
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
        drawFocusRingIfNeeded(self)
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
        let rect: CGRect
        switch mode {
        case .none: return
        case .create:
            rect = CropGeometry.resized(startRect: CGRect(origin: startPoint, size: .zero), corner: .bottomRight,
                                        to: normalized, aspectRatio: aspectRatio, imageAspect: imageAspect)
        case .move:
            rect = CropGeometry.moved(startRect, by: CGPoint(x: normalized.x - startPoint.x, y: normalized.y - startPoint.y))
        case .topLeft:
            rect = CropGeometry.resized(startRect: startRect, corner: .topLeft, to: normalized,
                                        aspectRatio: aspectRatio, imageAspect: imageAspect)
        case .topRight:
            rect = CropGeometry.resized(startRect: startRect, corner: .topRight, to: normalized,
                                        aspectRatio: aspectRatio, imageAspect: imageAspect)
        case .bottomLeft:
            rect = CropGeometry.resized(startRect: startRect, corner: .bottomLeft, to: normalized,
                                        aspectRatio: aspectRatio, imageAspect: imageAspect)
        case .bottomRight:
            rect = CropGeometry.resized(startRect: startRect, corner: .bottomRight, to: normalized,
                                        aspectRatio: aspectRatio, imageAspect: imageAspect)
        }
        if rect.width > 0.005, rect.height > 0.005 {
            document.cropRect = rect
            updateAccessibilityValue()
        }
        needsDisplay = true
    }

    override func mouseUp(with event: NSEvent) {
        mode = .none
        updateAccessibilityValue()
    }

    override func keyDown(with event: NSEvent) {
        guard let delta = arrowDelta(for: event) else {
            super.keyDown(with: event)
            return
        }
        if event.modifierFlags.contains(.option) {
            document.cropRect = CropGeometry.keyboardResized(document.cropRect, horizontalDelta: delta.x, verticalDelta: delta.y,
                                                             aspectRatio: aspectRatio, imageAspect: imageAspect)
        } else {
            document.cropRect = CropGeometry.moved(document.cropRect, by: delta)
        }
        updateAccessibilityValue()
        needsDisplay = true
    }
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
        view.updateAccessibilityValue()
        view.needsDisplay = true
    }
}

final class RedactionCanvas: NSView {
    var image: CGImage { didSet { needsDisplay = true } }
    private let picture = CanvasPicture()
    var regions: [RedactionRegion]
    var selectedID: UUID?
    var defaultStyle: RedactionStyle = .solid
    var onChange: ([RedactionRegion]) -> Void
    var onSelectionChange: (UUID?) -> Void
    private var activeID: UUID?
    private var startPoint = CGPoint.zero
    private var startRect = CGRect.zero
    private var moving = false

    init(image: CGImage, regions: [RedactionRegion], selectedID: UUID?, onChange: @escaping ([RedactionRegion]) -> Void,
         onSelectionChange: @escaping (UUID?) -> Void) {
        self.image = image
        self.regions = regions
        self.selectedID = selectedID
        self.onChange = onChange
        self.onSelectionChange = onSelectionChange
        super.init(frame: .zero)
        configureCanvasAccessibility(self, label: "Redaction editor")
        updateAccessibilityValue()
    }
    required init?(coder: NSCoder) { nil }
    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }

    override func becomeFirstResponder() -> Bool {
        let accepted = super.becomeFirstResponder()
        needsDisplay = true
        return accepted
    }

    override func resignFirstResponder() -> Bool {
        let accepted = super.resignFirstResponder()
        needsDisplay = true
        return accepted
    }

    private var imageRect: CGRect { aspectFitRect(image: image, in: bounds) }

    func updateAccessibilityValue() {
        if let selected = regions.first(where: { $0.id == selectedID }) {
            setAccessibilityValue("\(regions.count) areas, \(selected.kind.title) selected")
        } else {
            setAccessibilityValue("\(regions.count) areas")
        }
    }

    private func select(_ id: UUID?) {
        selectedID = id
        onSelectionChange(id)
        updateAccessibilityValue()
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        NSColor(white: 0.12, alpha: 1).setFill(); dirtyRect.fill()
        let rect = imageRect
        picture.draw(image, in: rect)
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
            if region.id == selectedID {
                NSColor.controlAccentColor.setStroke()
                let selectedPath = NSBezierPath(rect: box.insetBy(dx: -2, dy: -2))
                selectedPath.lineWidth = 2
                selectedPath.stroke()
            }
        }
        drawFocusRingIfNeeded(self)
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
            select(hit.id)
        } else {
            let region = RedactionRegion(rect: CGRect(origin: normalized, size: .zero), kind: .manual, text: "Manual", style: defaultStyle)
            regions.append(region)
            activeID = region.id
            startRect = region.rect
            moving = false
            select(region.id)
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
            regions[index].rect = CropGeometry.clampedInside(rect)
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
            select(nil)
            onChange(regions)
        }
        activeID = nil
        moving = false
    }

    private func updateSelectedRect(_ update: (CGRect) -> CGRect) {
        guard let selectedID, let index = regions.firstIndex(where: { $0.id == selectedID }) else { return }
        regions[index].rect = update(regions[index].rect)
        onChange(regions)
        updateAccessibilityValue()
        needsDisplay = true
    }

    private func cycleSelection(forward: Bool) {
        guard !regions.isEmpty else { return }
        let next: Int
        if let selectedID, let index = regions.firstIndex(where: { $0.id == selectedID }) {
            next = (index + (forward ? 1 : -1) + regions.count) % regions.count
        } else {
            next = forward ? 0 : regions.count - 1
        }
        select(regions[next].id)
    }

    override func keyDown(with event: NSEvent) {
        if event.keyCode == 51 || event.keyCode == 117 {
            guard let selectedID, let index = regions.firstIndex(where: { $0.id == selectedID }) else { return }
            regions.remove(at: index)
            select(nil)
            onChange(regions)
            return
        }
        if let bracket = event.charactersIgnoringModifiers, bracket == "[" || bracket == "]" {
            guard !regions.isEmpty else {
                super.keyDown(with: event)
                return
            }
            cycleSelection(forward: bracket == "]")
            return
        }
        guard let delta = arrowDelta(for: event), selectedID != nil else {
            super.keyDown(with: event)
            return
        }
        if event.modifierFlags.contains(.option) {
            updateSelectedRect { rect in
                var output = rect
                output.size.width = max(0.005, rect.width + delta.x)
                output.size.height = max(0.005, rect.height + delta.y)
                output.size.width = min(output.width, max(0.005, 1 - output.minX))
                output.size.height = min(output.height, max(0.005, 1 - output.minY))
                return output
            }
        } else {
            updateSelectedRect { rect in CropGeometry.clampedInside(rect.offsetBy(dx: delta.x, dy: delta.y)) }
        }
    }
}

struct RedactionCanvasView: NSViewRepresentable {
    let image: CGImage
    @Binding var regions: [RedactionRegion]
    @Binding var selectedID: UUID?
    var defaultStyle: RedactionStyle

    func makeNSView(context: Context) -> RedactionCanvas {
        RedactionCanvas(image: image, regions: regions, selectedID: selectedID, onChange: { updated in
            DispatchQueue.main.async { self.regions = updated }
        }, onSelectionChange: { selected in
            DispatchQueue.main.async { self.selectedID = selected }
        })
    }

    func updateNSView(_ view: RedactionCanvas, context: Context) {
        view.image = image
        view.regions = regions
        view.selectedID = selectedID
        view.defaultStyle = defaultStyle
        view.updateAccessibilityValue()
        view.needsDisplay = true
    }
}
