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
}

final class PDFPlacementEditorView: NSView {
    private let pdfView = PDFView()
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
        NotificationCenter.default.addObserver(self, selector: #selector(pageChanged), name: .PDFViewPageChanged, object: pdfView)
    }

    required init?(coder: NSCoder) { nil }

    deinit { NotificationCenter.default.removeObserver(self) }

    var document: PDFDocument? {
        get { pdfView.document }
        set {
            pdfView.document = newValue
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
    }

    func addElement(kind: SignElementKind, ink: SignatureInk, text: String) {
        guard let page = pdfView.currentPage ?? pdfView.document?.page(at: 0) else { return }
        let size: CGSize
        switch kind {
        case .signature: size = CGSize(width: 170, height: 70)
        case .text, .date: size = CGSize(width: 150, height: 34)
        case .tick: size = CGSize(width: 38, height: 38)
        }
        let center = CGPoint(x: bounds.midX - size.width / 2, y: bounds.midY - size.height / 2)
        let frame = CGRect(origin: center, size: size)
        let overlay = PDFOverlayItemView(frame: frame, kind: kind, page: page, ink: ink, text: text)
        overlay.onSelect = { [weak self] item in self?.select(item) }
        addSubview(overlay)
        overlays.append(overlay)
        select(overlay)
        updateOverlayVisibility()
    }

    func deleteSelected() {
        guard let selected else { return }
        selected.removeFromSuperview()
        overlays.removeAll { $0 === selected }
        self.selected = nil
        onSelectionChanged?(false)
    }

    func resizeSelected(factor: CGFloat) {
        guard let selected else { return }
        let old = selected.frame
        let width = max(24, old.width * factor)
        let height = max(20, old.height * factor)
        selected.frame = CGRect(x: old.midX - width / 2, y: old.midY - height / 2, width: width, height: height)
        selected.needsDisplay = true
    }

    func placements() -> [SignPlacement] {
        guard let document = pdfView.document else { return [] }
        return overlays.compactMap { overlay in
            let lowerLeft = pdfView.convert(CGPoint(x: overlay.frame.minX, y: overlay.frame.minY), to: overlay.page)
            let upperRight = pdfView.convert(CGPoint(x: overlay.frame.maxX, y: overlay.frame.maxY), to: overlay.page)
            let rect = CGRect(x: min(lowerLeft.x, upperRight.x), y: min(lowerLeft.y, upperRight.y),
                              width: abs(upperRight.x - lowerLeft.x), height: abs(upperRight.y - lowerLeft.y))
            guard rect.width > 1, rect.height > 1 else { return nil }
            let index = document.index(for: overlay.page)
            return SignPlacement(kind: overlay.kind, pageIndex: index, rect: rect, text: overlay.text)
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
    }
}

final class PDFOverlayItemView: NSView {
    let kind: SignElementKind
    let page: PDFPage
    let ink: SignatureInk
    let text: String
    var isSelected = false { didSet { needsDisplay = true } }
    var onSelect: (PDFOverlayItemView) -> Void = { _ in }
    private var dragOffset = CGPoint.zero

    init(frame frameRect: NSRect, kind: SignElementKind, page: PDFPage, ink: SignatureInk, text: String) {
        self.kind = kind
        self.page = page
        self.ink = ink
        self.text = text
        super.init(frame: frameRect)
        setAccessibilityElement(true)
        setAccessibilityRole(.button)
        setAccessibilityLabel(kind == .signature ? "Placed signature" : kind == .tick ? "Placed tick" : "Placed text")
        setAccessibilityHelp("Use arrow keys to move it; use the toolbar buttons to resize or delete it")
        wantsLayer = true
        layer?.masksToBounds = false
    }

    required init?(coder: NSCoder) { nil }

    override func draw(_ dirtyRect: NSRect) {
        switch kind {
        case .signature:
            PDFSignEngine.image(of: ink, size: bounds.size).draw(in: bounds)
        case .text, .date, .tick:
            let content = kind == .tick ? "✓" : text
            let size: CGFloat = kind == .tick ? 28 : 14
            let attributes: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: size, weight: kind == .tick ? .semibold : .regular),
                .foregroundColor: NSColor.black,
            ]
            let attributed = NSAttributedString(string: content, attributes: attributes)
            let fitted = attributed.boundingRect(with: CGSize(width: bounds.width - 6, height: bounds.height - 4), options: [.usesLineFragmentOrigin])
            attributed.draw(with: CGRect(x: (bounds.width - fitted.width) / 2, y: (bounds.height - fitted.height) / 2, width: fitted.width, height: fitted.height), options: [.usesLineFragmentOrigin])
        }
        if isSelected {
            NSColor.controlAccentColor.setStroke()
            let path = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: 4, yRadius: 4)
            path.lineWidth = 1.5
            path.stroke()
        }
    }

    override func mouseDown(with event: NSEvent) {
        onSelect(self)
        window?.makeFirstResponder(self)
        let point = convert(event.locationInWindow, from: nil)
        dragOffset = point
    }

    override func mouseDragged(with event: NSEvent) {
        guard let superview else { return }
        let point = superview.convert(event.locationInWindow, from: nil)
        var origin = CGPoint(x: point.x - dragOffset.x, y: point.y - dragOffset.y)
        origin.x = min(max(0, origin.x), max(0, superview.bounds.width - frame.width))
        origin.y = min(max(0, origin.y), max(0, superview.bounds.height - frame.height))
        frame.origin = origin
    }

    override var acceptsFirstResponder: Bool { true }

    override func keyDown(with event: NSEvent) {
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
        guard let superview else { return }
        frame.origin = CGPoint(
            x: min(max(0, frame.minX + delta.x), max(0, superview.bounds.width - frame.width)),
            y: min(max(0, frame.minY + delta.y), max(0, superview.bounds.height - frame.height))
        )
    }
}

struct PDFPlacementEditor: NSViewRepresentable {
    var document: PDFDocument
    @ObservedObject var controller: SignEditorController

    func makeNSView(context: Context) -> PDFPlacementEditorView {
        let view = PDFPlacementEditorView(frame: .zero)
        view.document = document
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
