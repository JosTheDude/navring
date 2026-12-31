import AppKit
import SwiftUI

final class RingPassthroughHostingView: NSHostingView<RingOverlayView> {
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}

final class RingContainerView: NSView {
    var onMove: @MainActor (CGPoint) -> Void = { _ in }
    var onDown: @MainActor (CGPoint) -> Void = { _ in }
    var onUp: @MainActor (CGPoint) -> Void = { _ in }
    var onKey: @MainActor (NSEvent) -> Bool = { _ in false }
    var onDragMove: @MainActor (CGPoint, NSDraggingInfo) -> NSDragOperation = { _, _ in [] }
    var onDrop: @MainActor (NSDraggingInfo) -> Bool = { _ in false }
    var onDragEnd: @MainActor () -> Void = {}

    /// How big the ring is drawn. Every point handed on is one in the full-size ring.
    var scale: CGFloat = 1

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        var types: [NSPasteboard.PasteboardType] = [.fileURL, .URL, .string]
        types.append(contentsOf: DropResolution.imagePasteboardTypes.map(\.type))
        types.append(contentsOf: NSFilePromiseReceiver.readableDraggedTypes.map { NSPasteboard.PasteboardType($0) })
        registerForDraggedTypes(types)
    }

    required init?(coder: NSCoder) { nil }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        for area in trackingAreas { removeTrackingArea(area) }
        addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseMoved, .activeAlways, .inVisibleRect], owner: self, userInfo: nil))
    }

    func ringPoint(_ inWindow: CGPoint) -> CGPoint {
        RingOverlayView.ringPoint(convert(inWindow, from: nil), scale: scale)
    }

    private func point(for event: NSEvent) -> CGPoint { ringPoint(event.locationInWindow) }

    override func mouseMoved(with event: NSEvent) {
        onMove(point(for: event))
    }

    override func mouseDragged(with event: NSEvent) {
        onMove(point(for: event))
    }

    override func mouseDown(with event: NSEvent) {
        onDown(point(for: event))
    }

    override func mouseUp(with event: NSEvent) {
        onUp(point(for: event))
    }

    override func keyDown(with event: NSEvent) {
        if !onKey(event) { super.keyDown(with: event) }
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        onDragMove(ringPoint(sender.draggingLocation), sender)
    }

    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        onDragMove(ringPoint(sender.draggingLocation), sender)
    }

    override func draggingExited(_ sender: NSDraggingInfo?) {
        onMove(CGPoint(x: -1000, y: -1000))
    }

    override func prepareForDragOperation(_ sender: NSDraggingInfo) -> Bool { true }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        sender.animatesToDestination = false
        return onDrop(sender)
    }

    override func draggingEnded(_ sender: NSDraggingInfo) {
        onDragEnd()
    }

    override func wantsPeriodicDraggingUpdates() -> Bool { true }
}

final class RingPanel: NSPanel {
    /// How long the ring stays to show which slice was chosen.
    static let chosenDuration: TimeInterval = 0.36

    let container: RingContainerView
    private let hosting: RingPassthroughHostingView

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    init(initialView: RingOverlayView) {
        let margin = RingOverlayView.margin
        let side = RingOverlayView.diameter + margin * 2
        let frame = NSRect(x: 0, y: 0, width: side, height: side)
        container = RingContainerView(frame: frame)
        // Points in the container stay the ring's own, which start inside the margin.
        container.setBoundsOrigin(NSPoint(x: -margin, y: -margin))
        container.scale = RingOverlayView.scale(isSmall: initialView.isSmall)
        hosting = RingPassthroughHostingView(rootView: initialView)
        hosting.sizingOptions = []
        hosting.frame = container.bounds
        hosting.autoresizingMask = [.width, .height]
        container.addSubview(hosting)
        super.init(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        contentView = container
        level = .statusBar
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        hidesOnDeactivate = false
        acceptsMouseMovedEvents = true
        ignoresMouseEvents = false
        worksWhenModal = true
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        initialFirstResponder = container
    }

    func update(view: RingOverlayView) {
        hosting.rootView = view
    }

    /// A drag ring never takes the keyboard: the drag belongs to another app.
    func show(centredAt centre: CGPoint, takesKeyboard: Bool) {
        let origin = CGPoint(x: centre.x - frame.width / 2, y: centre.y - frame.height / 2)
        setFrameOrigin(origin)
        orderFrontRegardless()
        if takesKeyboard { takeKeyboard() }
    }

    func takeKeyboard() {
        makeKey()
        makeFirstResponder(container)
    }

    func dismiss(animated: Bool, chosen: Bool, completion: @escaping () -> Void) {
        ignoresMouseEvents = true
        guard animated, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else {
            orderOut(nil)
            completion()
            return
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + (chosen ? Self.chosenDuration : 0.2)) {
            self.orderOut(nil)
            completion()
        }
    }
}
