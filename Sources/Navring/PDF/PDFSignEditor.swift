import AppKit
import PDFKit
import SwiftUI

@MainActor final class SignEditorController: ObservableObject {
    fileprivate weak var editor: PDFPlacementEditorView?
    @Published var canDeleteSelection = false
    @Published var canGoToPreviousPage = false
    @Published var canGoToNextPage = false
    @Published var pageLabel = "Page 1 of 1"

    func add(_ kind: SignElementKind, ink: SignatureInk, text: String = "") {
        editor?.addElement(kind: kind, ink: ink, text: text)
    }

    func deleteSelection() {
        editor?.deleteSelected()
    }

    func resizeSelection(factor: CGFloat) {
        editor?.resizeSelected(factor: factor)
    }

    func placements() -> [SignPlacement] {
        editor?.placements() ?? []
    }

    func movePage(by delta: Int) {
        editor?.movePage(by: delta)
    }

    /// A form field takes its new text when it loses the keyboard.
    func finishTyping() {
        editor?.window?.makeFirstResponder(nil)
    }
}

/// PDFKit keeps choosing a cursor for the text below. Over an item, the item chooses.
private final class PagesView: PDFView {
    var isCovered: (CGPoint) -> Bool = { _ in false }

    override func setCursorFor(_ area: PDFAreaOfInterest) {
        if let window, isCovered(window.mouseLocationOutsideOfEventStream) { return }
        super.setCursorFor(area)
    }
}

final class PDFPlacementEditorView: NSView {
    private let pdfView = PagesView()
    private var overlays: [PDFOverlayItemView] = []
    private weak var selected: PDFOverlayItemView?
    var onSelectionChanged: ((Bool) -> Void)?
    var onPageStateChanged: ((Int, Int) -> Void)?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        pdfView.frame = bounds
        pdfView.autoresizingMask = [.width, .height]
        pdfView.displayMode = .singlePage
        pdfView.autoScales = true
        pdfView.displaysPageBreaks = true
        pdfView.backgroundColor = NSColor(white: 0.18, alpha: 1)
        addSubview(pdfView)
        pdfView.isCovered = { [weak self] point in
            self?.overlays.contains { !$0.isHidden && $0.reach.contains($0.convert(point, from: nil)) } ?? false
        }
        NotificationCenter.default.addObserver(self, selector: #selector(pageChanged), name: .PDFViewPageChanged, object: pdfView)
        NotificationCenter.default.addObserver(self, selector: #selector(followPage), name: .PDFViewScaleChanged, object: pdfView)
    }

    required init?(coder: NSCoder) { nil }

    deinit { NotificationCenter.default.removeObserver(self) }

    var document: PDFDocument? {
        get { pdfView.document }
        set {
            pdfView.document = newValue
            if let clip = pdfView.documentView?.enclosingScrollView?.contentView {
                clip.postsBoundsChangedNotifications = true
                NotificationCenter.default.addObserver(self, selector: #selector(followPage), name: NSView.boundsDidChangeNotification, object: clip)
            }
            updateOverlayVisibility()
            updatePageState()
            fitPageToView()
        }
    }

    override func layout() {
        super.layout()
        fitPageToView()
    }

    private func fitPageToView() {
        guard let page = pdfView.currentPage ?? pdfView.document?.page(at: 0), pdfView.bounds.width > 4, pdfView.bounds.height > 4 else { return }
        let pageSize = PDFGeometry.displaySize(for: page)
        guard pageSize.width > 0, pageSize.height > 0 else { return }
        pdfView.autoScales = false
        pdfView.scaleFactor = min((pdfView.bounds.width - 18) / pageSize.width, (pdfView.bounds.height - 18) / pageSize.height)
        pdfView.layoutDocumentView()
        followPage()
    }

    /// Items belong to a spot on the page, so they stay there when the window or zoom changes.
    @objc private func followPage() {
        for overlay in overlays where overlay.page == pdfView.currentPage {
            overlay.frame = convert(pdfView.convert(overlay.pageRect, from: overlay.page), from: pdfView)
        }
    }

    private func pageRect(of overlay: PDFOverlayItemView) -> CGRect {
        pdfView.convert(convert(overlay.frame, to: pdfView), to: overlay.page)
    }

    func addElement(kind: SignElementKind, ink: SignatureInk, text: String) {
        guard let page = pdfView.currentPage ?? pdfView.document?.page(at: 0) else { return }
        // In page points, so an item is the same size whatever the zoom
        var size: CGSize
        switch kind {
        case .signature: size = CGSize(width: 170, height: 70)
        case .text, .date:
            let font = NSFont.systemFont(ofSize: PDFSignEngine.fontSize(boxHeight: 18))
            size = CGSize(width: (text as NSString).size(withAttributes: [.font: font]).width + 14, height: 18)
        case .tick: size = CGSize(width: 30, height: 30)
        }
        size = CGSize(width: size.width * pdfView.scaleFactor, height: size.height * pdfView.scaleFactor)
        let frame = CGRect(x: bounds.midX - size.width / 2, y: bounds.midY - size.height / 2, width: size.width, height: size.height)
        let overlay = PDFOverlayItemView(frame: frame, kind: kind, page: page, ink: ink, text: text)
        overlay.onMove = { [weak self] item in if let self { item.pageRect = self.pageRect(of: item) } }
        overlay.pageFrame = { [weak self, weak overlay] in
            guard let self, let overlay else { return .zero }
            return self.convert(self.pdfView.convert(overlay.page.bounds(for: .cropBox), from: overlay.page), from: self.pdfView)
        }
        overlay.place(frame)
        overlay.pageRect = pageRect(of: overlay)
        overlay.onSelect = { [weak self] item in self?.select(item) }
        overlay.onDelete = { [weak self] item in self?.delete(item) }
        overlay.onCycle = { [weak self] item, backwards in self?.cycleSelection(from: item, backwards: backwards) }
        addSubview(overlay)
        overlays.append(overlay)
        select(overlay)
        window?.makeFirstResponder(overlay)
        updateOverlayVisibility()
    }

    func deleteSelected() {
        guard let selected else { return }
        delete(selected)
    }

    private func delete(_ item: PDFOverlayItemView) {
        item.removeFromSuperview()
        overlays.removeAll { $0 === item }
        if selected === item { deselect() }
    }

    private func deselect() {
        selected?.isSelected = false
        selected = nil
        onSelectionChanged?(false)
    }

    private func cycleSelection(from item: PDFOverlayItemView, backwards: Bool) {
        let visible = overlays.filter { $0.page == pdfView.currentPage && !$0.isHidden }
        guard !visible.isEmpty else { return }
        let current = visible.firstIndex { $0 === item } ?? 0
        let next = backwards ? (current - 1 + visible.count) % visible.count : (current + 1) % visible.count
        select(visible[next])
        window?.makeFirstResponder(visible[next])
    }

    func resizeSelected(factor: CGFloat) {
        guard let selected else { return }
        let old = selected.frame
        let width = old.width * factor, height = old.height * factor
        guard min(width, height) >= 8 else { return }
        selected.place(CGRect(x: old.midX - width / 2, y: old.midY - height / 2, width: width, height: height))
        selected.pageRect = pageRect(of: selected)
        selected.updateAccessibilityValue()
        selected.needsDisplay = true
    }

    func placements() -> [SignPlacement] {
        guard let document = pdfView.document else { return [] }
        return overlays.compactMap { overlay in
            guard overlay.pageRect.width > 1, overlay.pageRect.height > 1 else { return nil }
            let index = document.index(for: overlay.page)
            return SignPlacement(kind: overlay.kind, pageIndex: index, rect: overlay.pageRect, text: overlay.text, ink: overlay.ink)
        }
    }

    private func select(_ item: PDFOverlayItemView) {
        selected?.isSelected = false
        selected = item
        item.isSelected = true
        onSelectionChanged?(true)
    }

    func movePage(by delta: Int) {
        guard let document = pdfView.document, let current = pdfView.currentPage else { return }
        let target = document.index(for: current) + delta
        guard target >= 0, target < document.pageCount, let page = document.page(at: target) else { return }
        pdfView.go(to: page)
        updatePageState()
    }

    @objc private func pageChanged() {
        updateOverlayVisibility()
        updatePageState()
        fitPageToView()
    }

    private func updatePageState() {
        guard let document = pdfView.document, let current = pdfView.currentPage else {
            onPageStateChanged?(0, 0)
            return
        }
        onPageStateChanged?(document.index(for: current) + 1, document.pageCount)
    }

    private func updateOverlayVisibility() {
        let current = pdfView.currentPage
        for overlay in overlays { overlay.isHidden = current != nil && overlay.page != current }
        // Smaller, Larger and Delete must not reach an item on a page that is out of sight
        if let selected, selected.isHidden {
            if window?.firstResponder === selected { window?.makeFirstResponder(pdfView) }
            deselect()
        }
    }
}

final class PDFOverlayItemView: NSView {
    let kind: SignElementKind
    let page: PDFPage
    let ink: SignatureInk
    let text: String
    var isSelected = false { didSet { needsDisplay = true; dots.isHidden = !isSelected } }
    /// Where the item sits on its page, in page space.
    var pageRect = CGRect.zero
    /// The page as it lies in the editor. Items stay on it: anything beside the page would vanish from the saved copy.
    var pageFrame: () -> CGRect = { .zero }
    var onSelect: (PDFOverlayItemView) -> Void = { _ in }
    var onMove: (PDFOverlayItemView) -> Void = { _ in }
    var onDelete: (PDFOverlayItemView) -> Void = { _ in }
    var onCycle: (PDFOverlayItemView, Bool) -> Void = { _, _ in }
    private var dragOffset = CGPoint.zero
    private let dots = CornerDots()
    private var resizing: (corner: BoxHandle, frame: CGRect, point: CGPoint)?

    /// Where the item can be taken hold of: with its corners, a little more than its frame.
    var reach: CGRect { isSelected ? bounds.insetBy(dx: -BoxHandle.reach, dy: -BoxHandle.reach) : bounds }

    init(frame frameRect: NSRect, kind: SignElementKind, page: PDFPage, ink: SignatureInk, text: String) {
        self.kind = kind
        self.page = page
        self.ink = ink
        self.text = text
        super.init(frame: frameRect)
        setAccessibilityElement(true)
        setAccessibilityRole(.button)
        setAccessibilityLabel(kind == .signature ? "Placed signature" : kind == .tick ? "Placed tick" : kind == .date ? "Placed date" : "Placed text")
        setAccessibilityHelp("Use arrow keys to move it, Option arrow keys to resize it, Delete to remove it, and [ or ] for the previous or next item")
        wantsLayer = true
        layer?.masksToBounds = false
        dots.frame = bounds.insetBy(dx: -BoxHandle.reach, dy: -BoxHandle.reach)
        dots.autoresizingMask = [.width, .height]
        dots.isHidden = true
        addSubview(dots)
        updateAccessibilityValue()
    }

    required init?(coder: NSCoder) { nil }

    override func draw(_ dirtyRect: NSRect) {
        switch kind {
        case .signature:
            PDFSignEngine.image(of: ink, size: bounds.size).draw(in: bounds)
        case .text, .date, .tick:
            let content = kind == .tick ? "✓" : text
            let size = PDFSignEngine.fontSize(boxHeight: bounds.height)
            let attributes: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: size),
                .foregroundColor: NSColor.black,
            ]
            let attributed = NSAttributedString(string: content, attributes: attributes)
            let fitted = attributed.size()
            attributed.draw(at: CGPoint(x: (bounds.width - fitted.width) / 2, y: (bounds.height - fitted.height) / 2))
        }
        if isSelected {
            NSColor.controlAccentColor.setStroke()
            let path = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: 4, yRadius: 4)
            path.lineWidth = 1.5
            path.stroke()
        }
    }

    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        // Before it is selected its corners don't show, so there a drag moves it
        resizing = corner(at: point).flatMap { corner in superview.map { (corner, frame, $0.convert(event.locationInWindow, from: nil)) } }
        onSelect(self)
        window?.makeFirstResponder(self)
        dragOffset = point
        if resizing == nil { NSCursor.closedHand.set() }
    }

    override func mouseUp(with event: NSEvent) {
        resizing = nil
        mouseMoved(with: event)
    }

    /// This view's y points up, and a handle's down.
    private func turned(_ rect: CGRect) -> CGRect { CGRect(x: rect.minX, y: -rect.maxY, width: rect.width, height: rect.height) }

    private func corner(at point: CGPoint) -> BoxHandle? {
        guard isSelected else { return nil }
        let box = turned(bounds)
        // A small item keeps its middle free, so it can still be moved
        guard let handle = BoxHandle.hit(CGPoint(x: point.x, y: -point.y), on: box), BoxHandle.corners.contains(handle) else { return nil }
        return handle
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        guard !isHidden, let superview else { return nil }
        return reach.contains(convert(point, from: superview)) ? self : nil
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: bounds.insetBy(dx: -BoxHandle.reach, dy: -BoxHandle.reach),
                                       options: [.activeInKeyWindow, .mouseMoved, .mouseEnteredAndExited, .cursorUpdate], owner: self))
    }

    override func mouseMoved(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        if let corner = corner(at: point) { corner.cursor.set() } else if reach.contains(point) { NSCursor.openHand.set() }
    }
    override func cursorUpdate(with event: NSEvent) { mouseMoved(with: event) }
    override func mouseExited(with event: NSEvent) { NSCursor.arrow.set() }

    override func mouseDragged(with event: NSEvent) {
        guard let superview else { return }
        let point = superview.convert(event.locationInWindow, from: nil)
        if let resizing {
            let start = resizing.frame, delta = CGPoint(x: point.x - resizing.point.x, y: resizing.point.y - point.y)
            // Always in its own shape: a stretched signature isn't yours
            frame = turned(resizing.corner.resized(turned(start), by: delta, in: turned(pageFrame()), aspect: start.width / max(1, start.height)))
            needsDisplay = true
            updateAccessibilityValue()
            return onMove(self)
        }
        move(to: CGPoint(x: point.x - dragOffset.x, y: point.y - dragOffset.y))
        updateAccessibilityValue()
        onMove(self)
    }

    override var acceptsFirstResponder: Bool { true }

    override func keyDown(with event: NSEvent) {
        if event.keyCode == 51 || event.keyCode == 117 {
            onDelete(self)
            return
        }
        if let bracket = event.charactersIgnoringModifiers, bracket == "[" || bracket == "]" {
            onCycle(self, bracket == "[")
            return
        }
        let step: CGFloat = event.modifierFlags.contains(.shift) ? 10 : 1
        var delta = CGPoint.zero
        switch event.keyCode {
        case 123: delta.x = -step
        case 124: delta.x = step
        case 125: delta.y = -step
        case 126: delta.y = step
        default:
            super.keyDown(with: event)
            return
        }
        if event.modifierFlags.contains(.option) {
            resize(widthBy: delta.x, heightBy: delta.y)
        } else {
            move(to: CGPoint(x: frame.minX + delta.x, y: frame.minY + delta.y))
        }
        updateAccessibilityValue()
        onMove(self)
    }

    func move(to origin: CGPoint) {
        let page = pageFrame()
        frame.origin = CGPoint(x: min(max(page.minX, origin.x), max(page.minX, page.maxX - frame.width)),
                               y: min(max(page.minY, origin.y), max(page.minY, page.maxY - frame.height)))
    }

    /// Fits the item to its page: first the size, keeping its shape, then the position.
    func place(_ rect: CGRect) {
        let page = pageFrame()
        let scale = page.isEmpty ? 1 : min(1, page.width / rect.width, page.height / rect.height)
        frame.size = CGSize(width: rect.width * scale, height: rect.height * scale)
        move(to: CGPoint(x: rect.midX - frame.width / 2, y: rect.midY - frame.height / 2))
    }

    private func resize(widthBy widthDelta: CGFloat, heightBy heightDelta: CGFloat) {
        let page = pageFrame()
        let width = min(frame.width + widthDelta, page.width)
        let height = min(frame.height + heightDelta, page.height)
        guard width >= 8, height >= 8 else { return }
        place(CGRect(x: frame.midX - width / 2, y: frame.midY - height / 2, width: width, height: height))
    }

    func updateAccessibilityValue() {
        setAccessibilityValue("x \(Int(frame.minX.rounded())), y \(Int(frame.minY.rounded())), width \(Int(frame.width.rounded())), height \(Int(frame.height.rounded()))")
    }
}

/// The corners of a selected item. They stick out of it, so they are a view of their own.
private final class CornerDots: NSView {
    override func draw(_ dirtyRect: NSRect) {
        let box = bounds.insetBy(dx: BoxHandle.reach, dy: BoxHandle.reach)
        for corner in BoxHandle.corners { BoxHandle.drawDot(at: corner.point(on: box)) }
    }
}

struct PDFPlacementEditor: NSViewRepresentable {
    var document: PDFDocument
    @ObservedObject var controller: SignEditorController

    func makeNSView(context: Context) -> PDFPlacementEditorView {
        let view = PDFPlacementEditorView(frame: .zero)
        view.onSelectionChanged = { [weak controller] canDelete in
            Task { @MainActor in controller?.canDeleteSelection = canDelete }
        }
        view.onPageStateChanged = { [weak controller] page, count in
            Task { @MainActor in
                controller?.pageLabel = count > 0 ? "Page \(page) of \(count)" : "No pages"
                controller?.canGoToPreviousPage = page > 1
                controller?.canGoToNextPage = page < count
            }
        }
        view.document = document
        Task { @MainActor in controller.editor = view }
        return view
    }

    func updateNSView(_ nsView: PDFPlacementEditorView, context: Context) {
        if nsView.document != document { nsView.document = document }
    }
}

final class SignatureCaptureView: NSView {
    var ink = SignatureInk(strokes: []) { didSet { needsDisplay = true; onChange(ink) } }
    var onChange: (SignatureInk) -> Void = { _ in }
    private var current: [CGPoint] = []

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
    }

    required init?(coder: NSCoder) { nil }

    override func draw(_ dirtyRect: NSRect) {
        NSColor.white.setFill()
        bounds.fill()
        NSColor(white: 0.75, alpha: 1).setStroke()
        NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: 8, yRadius: 8).stroke()
        NSColor.black.setStroke()
        for stroke in ink.strokes { draw(stroke.points, width: stroke.width) }
        draw(current, width: 3 / max(1, bounds.width))
    }

    private func draw(_ points: [CGPoint], width: CGFloat) {
        guard let first = points.first, points.count > 1 else { return }
        let path = NSBezierPath()
        path.lineWidth = max(1, width * bounds.width)
        path.lineCapStyle = .round
        path.lineJoinStyle = .round
        path.move(to: CGPoint(x: first.x * bounds.width, y: first.y * bounds.height))
        for point in points.dropFirst() { path.line(to: CGPoint(x: point.x * bounds.width, y: point.y * bounds.height)) }
        path.stroke()
    }

    override func mouseDown(with event: NSEvent) {
        current = [normalized(event)]
        needsDisplay = true
    }

    override func mouseDragged(with event: NSEvent) {
        current.append(normalized(event))
        needsDisplay = true
    }

    override func mouseUp(with event: NSEvent) {
        current.append(normalized(event))
        if current.count > 1 {
            ink.strokes.append(SignatureStroke(points: current, width: 3 / max(1, bounds.width)))
        }
        current = []
        needsDisplay = true
    }

    func clear() {
        ink = SignatureInk(strokes: [])
        current = []
        needsDisplay = true
    }

    private func normalized(_ event: NSEvent) -> CGPoint {
        let point = convert(event.locationInWindow, from: nil)
        return CGPoint(x: min(1, max(0, point.x / max(1, bounds.width))), y: min(1, max(0, point.y / max(1, bounds.height))))
    }
}

struct SignatureCapture: NSViewRepresentable {
    @Binding var ink: SignatureInk

    func makeNSView(context: Context) -> SignatureCaptureView {
        let view = SignatureCaptureView(frame: .zero)
        view.onChange = { value in
            Task { @MainActor in ink = value }
        }
        return view
    }

    func updateNSView(_ nsView: SignatureCaptureView, context: Context) {
        if nsView.ink != ink { nsView.ink = ink }
    }
}
