import AppKit
import PDFKit
import SwiftUI
import Testing
@testable import Navring

/// Presses, drags and lets go in a window that is never shown.
@MainActor private func drag(_ view: NSView, in window: NSWindow, from start: CGPoint, to end: CGPoint, shift: Bool = false) throws {
    func event(_ type: NSEvent.EventType, _ point: CGPoint) throws -> NSEvent {
        try #require(NSEvent.mouseEvent(with: type, location: point, modifierFlags: shift ? .shift : [], timestamp: 0, windowNumber: window.windowNumber,
                                        context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
    }
    view.mouseDown(with: try event(.leftMouseDown, start))
    view.mouseDragged(with: try event(.leftMouseDragged, end))
    view.mouseUp(with: try event(.leftMouseUp, end))
}

@MainActor private func hiddenWindow(_ view: NSView, width: CGFloat = 424, height: CGFloat = 424) -> NSWindow {
    let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: width, height: height), styleMask: [.borderless], backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    window.contentView = view
    view.layoutSubtreeIfNeeded()
    return window
}

/// Set NAVRING_PICTURES to a folder to look at the editors.
@MainActor private func keepPicture(of view: NSView, named name: String) throws {
    guard let folder = ProcessInfo.processInfo.environment["NAVRING_PICTURES"] else { return }
    let rep = try #require(view.bitmapImageRepForCachingDisplay(in: view.bounds))
    view.cacheDisplay(in: view.bounds, to: rep)
    try rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: folder).appendingPathComponent(name + ".png"))
}

private func picture() throws -> CGImage {
    let context = try ImageEngine.bitmapContext(width: 400, height: 400, colorSpace: nil)
    context.setFillColor(CGColor(srgbRed: 0.7, green: 0.75, blue: 0.8, alpha: 1))
    context.fill(CGRect(x: 0, y: 0, width: 400, height: 400))
    return try #require(context.makeImage())
}

struct BoxHandleTests {
    private let box = CGRect(x: 100, y: 100, width: 200, height: 100), limits = CGRect(x: 0, y: 0, width: 400, height: 400)

    @Test func everyEdgeAndCornerCanBeGrabbed() {
        for handle in BoxHandle.allCases { #expect(BoxHandle.hit(handle.point(on: box), on: box) == handle) }
        #expect(BoxHandle.hit(CGPoint(x: 230, y: 106), on: box) == .top)
        #expect(BoxHandle.hit(CGPoint(x: 200, y: 150), on: box) == nil)
        #expect(BoxHandle.hit(CGPoint(x: 200, y: 80), on: box) == nil)
        // A line of text in a big screenshot can still be moved by its middle
        let small = CGRect(x: 0, y: 0, width: 30, height: 6)
        #expect(BoxHandle.hit(CGPoint(x: 15, y: 3), on: small) == nil)
        #expect(BoxHandle.hit(CGPoint(x: 15, y: -5), on: small) == .top)
    }

    @Test func theOppositeSideStaysPut() {
        for handle in BoxHandle.allCases {
            for delta in [CGPoint(x: 30, y: 20), CGPoint(x: -30, y: -20), CGPoint(x: 900, y: 900), CGPoint(x: -900, y: -900)] {
                let sized = handle.resized(box, by: delta, in: limits)
                let opposite = CGPoint(x: box.minX + box.maxX - handle.point(on: box).x, y: box.minY + box.maxY - handle.point(on: box).y)
                #expect(limits.contains(sized) && sized.width >= 8 && sized.height >= 8, "\(handle) \(delta) \(sized)")
                if opposite.x != box.midX { #expect(opposite.x == box.minX ? sized.minX == box.minX : sized.maxX == box.maxX) }
                else { #expect(sized.minX == box.minX && sized.width == box.width) }
                if opposite.y != box.midY { #expect(opposite.y == box.minY ? sized.minY == box.minY : sized.maxY == box.maxY) }
                else { #expect(sized.minY == box.minY && sized.height == box.height) }

                let shaped = handle.resized(box, by: delta, in: limits, aspect: 2)
                #expect(abs(shaped.width / shaped.height - 2) < 0.001, "\(handle) \(delta) \(shaped)")
                #expect(limits.insetBy(dx: -0.001, dy: -0.001).contains(shaped), "\(handle) \(delta) \(shaped)")
            }
        }
    }

    @Test func aThinBoxIsNotThickenedByItsOtherSide() {
        let thin = CGRect(x: 100, y: 100, width: 200, height: 3)
        #expect(BoxHandle.right.resized(thin, by: CGPoint(x: 40, y: 50), in: limits) == CGRect(x: 100, y: 100, width: 240, height: 3))
    }
}

/// A 400 by 400 picture sits 12 points in from each side of these canvases. Window points count from the bottom.
struct EditorHandleTests {
    @MainActor @Test func aSharedAreaCanBeResizedByItsEdgesAndCorners() throws {
        let area = RedactionRegion(rect: CGRect(x: 0.25, y: 0.25, width: 0.5, height: 0.25), kind: .email, text: "")
        let other = RedactionRegion(rect: CGRect(x: 0.1, y: 0.8, width: 0.3, height: 0.05), kind: .phone, text: "")
        var regions = [area, other]
        let canvas = RedactionCanvas(image: try picture(), regions: regions, selectedID: nil,
                                     onChange: { regions = $0 }, onSelectionChange: { _ in })
        let window = hiddenWindow(canvas)
        func at(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: 12 + x * 400, y: 424 - 12 - y * 400) }
        // Not selected before: the first drag already resizes
        try drag(canvas, in: window, from: at(0.75, 0.375), to: at(0.85, 0.6))
        #expect(canvas.selectedID == area.id && regions.count == 2)
        #expect(abs(regions[0].rect.width - 0.6) < 0.001 && abs(regions[0].rect.height - 0.25) < 0.001, "\(regions[0].rect)")
        try drag(canvas, in: window, from: at(0.25, 0.25), to: at(0.15, 0.1))
        #expect(abs(regions[0].rect.minX - 0.15) < 0.001 && abs(regions[0].rect.minY - 0.1) < 0.001)
        #expect(abs(regions[0].rect.maxX - 0.85) < 0.001 && abs(regions[0].rect.maxY - 0.5) < 0.001)
        // The middle still moves it
        let size = regions[0].rect.size
        try drag(canvas, in: window, from: at(0.5, 0.3), to: at(0.55, 0.35))
        #expect(abs(regions[0].rect.width - size.width) < 0.001 && abs(regions[0].rect.minX - 0.2) < 0.001)
        #expect(regions[1] == other)
        try keepPicture(of: canvas, named: "share")
    }

    @MainActor @Test func aDrawnShapeCanBeReshaped() throws {
        let document = AnnotationDocument(annotations: [
            Annotation(kind: .arrow, start: CGPoint(x: 0.1, y: 0.1), end: CGPoint(x: 0.4, y: 0.2), colorHex: "#FF0000", width: 6),
            Annotation(kind: .freehand, start: CGPoint(x: 0.5, y: 0.5), end: CGPoint(x: 0.7, y: 0.6),
                       points: [CGPoint(x: 0.5, y: 0.5), CGPoint(x: 0.6, y: 0.6), CGPoint(x: 0.7, y: 0.5)], colorHex: "#FF0000", width: 6),
            Annotation(kind: .text, start: CGPoint(x: 0.1, y: 0.7), end: CGPoint(x: 0.1, y: 0.7), text: "Hello", colorHex: "#FF0000", width: 6)
        ])
        let canvas = AnnotationCanvas(image: try picture(), document: document)
        canvas.tool = .select
        let window = hiddenWindow(canvas)
        func at(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: 12 + x * 400, y: 424 - 12 - y * 400) }

        document.selectedID = document.annotations[0].id
        try drag(canvas, in: window, from: at(0.4, 0.2), to: at(0.6, 0.3))
        #expect(abs(document.annotations[0].end.x - 0.6) < 0.001 && document.annotations[0].start == CGPoint(x: 0.1, y: 0.1))
        document.undo()
        #expect(document.annotations[0].end == CGPoint(x: 0.4, y: 0.2))

        document.selectedID = document.annotations[1].id
        try drag(canvas, in: window, from: at(0.7, 0.6), to: at(0.9, 0.7))
        #expect(document.annotations[1].points.count == 3)
        #expect(abs(document.annotations[1].bounds.maxX - 0.9) < 0.001 && abs(document.annotations[1].bounds.minX - 0.5) < 0.001)

        let size = CGSize(width: 400, height: 400)
        document.selectedID = document.annotations[2].id
        let before = AnnotationRenderer.bounds(of: document.annotations[2], imageSize: size)
        try drag(canvas, in: window, from: at(before.maxX, before.maxY), to: at(before.minX + before.width * 2, before.minY + before.height * 2))
        let after = AnnotationRenderer.bounds(of: document.annotations[2], imageSize: size)
        #expect(abs(after.width / before.width - 2) < 0.05 && after.origin == before.origin, "\(before) \(after)")
        try keepPicture(of: canvas, named: "annotate")
    }

    @MainActor @Test func aCropCanBeResizedByAnEdge() throws {
        let document = CropDocument()
        document.cropRect = CGRect(x: 0.2, y: 0.2, width: 0.4, height: 0.4)
        let canvas = CropCanvas(image: try picture(), document: document)
        let window = hiddenWindow(canvas)
        func at(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: 12 + x * 400, y: 424 - 12 - y * 400) }
        try drag(canvas, in: window, from: at(0.4, 0.6), to: at(0.4, 0.8))
        #expect(abs(document.cropRect.height - 0.6) < 0.001 && abs(document.cropRect.width - 0.4) < 0.001, "\(document.cropRect)")
        canvas.aspectRatio = 1
        document.cropRect = CGRect(x: 0.2, y: 0.2, width: 0.4, height: 0.4)
        try drag(canvas, in: window, from: at(0.6, 0.6), to: at(0.8, 0.65))
        #expect(abs(document.cropRect.width - document.cropRect.height) < 0.001 && abs(document.cropRect.width - 0.6) < 0.001, "\(document.cropRect)")
        try keepPicture(of: canvas, named: "crop")
    }

    @MainActor @Test func aSignatureCanBeResizedByItsCorner() throws {
        let pages = PDFDocument()
        pages.insert(PDFPage(), at: 0)
        let editor = PDFPlacementEditorView(frame: CGRect(x: 0, y: 0, width: 600, height: 700))
        let window = hiddenWindow(editor, width: 600, height: 700)
        editor.document = pages
        editor.layoutSubtreeIfNeeded()
        editor.addElement(kind: .signature, ink: PDFSnapshotFixture.sampleInk, text: "")
        let item = try #require(editor.subviews.compactMap { $0 as? PDFOverlayItemView }.first)
        let start = item.frame, placed = try #require(editor.placements().first).rect
        #expect(item.isSelected)
        // Just outside the frame, where half of the dot is
        #expect(editor.hitTest(CGPoint(x: start.maxX + 4, y: start.minY - 4)) === item)
        try drag(item, in: window, from: CGPoint(x: start.maxX, y: start.minY), to: CGPoint(x: start.maxX + 60, y: start.minY - 5))
        #expect(abs(item.frame.width - start.width - 60) < 1 && abs(item.frame.maxY - start.maxY) < 1 && abs(item.frame.minX - start.minX) < 1, "\(start) \(item.frame)")
        #expect(abs(item.frame.width / item.frame.height - start.width / start.height) < 0.01)
        let now = try #require(editor.placements().first).rect
        #expect(abs(now.width / placed.width - item.frame.width / start.width) < 0.02, "\(placed) \(now)")
        try keepPicture(of: editor, named: "sign")
    }

    /// SwiftUI takes no drags in a window that is never shown, so this covers what a drag does and not the gesture.
    @MainActor @Test func aVideoCropCanBeResizedFromAnyCorner() {
        let frame = CGRect(x: 36, y: 200, width: 640, height: 360), box = CGRect(x: 196, y: 290, width: 320, height: 180)
        let larger = MediaCropView.dragged(box, handle: .topLeft, by: CGSize(width: -64, height: -36), in: frame, aspect: nil)
        #expect(abs(larger.minX - 0.15) < 0.001 && abs(larger.minY - 0.15) < 0.001 && abs(larger.maxX - 0.75) < 0.001 && abs(larger.maxY - 0.75) < 0.001, "\(larger)")
        let moved = MediaCropView.dragged(box, handle: nil, by: CGSize(width: 9000, height: 0), in: frame, aspect: nil)
        #expect(abs(moved.maxX - 1) < 0.001 && abs(moved.width - 0.5) < 0.001 && abs(moved.minY - 0.25) < 0.001, "\(moved)")
    }
}
