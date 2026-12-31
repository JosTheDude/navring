import AppKit
import SwiftUI

/// The eight places a box can be resized from. The whole edge counts, not only the dot that marks it.
/// Rects have their origin at the top left, as in a flipped view.
enum BoxHandle: CaseIterable, Sendable {
    case topLeft, top, topRight, right, bottomRight, bottom, bottomLeft, left

    static let corners: [BoxHandle] = [.topLeft, .topRight, .bottomRight, .bottomLeft]

    /// 0 at the left or top, 0.5 in the middle, 1 at the right or bottom.
    private var x: CGFloat {
        switch self {
        case .topLeft, .left, .bottomLeft: 0
        case .top, .bottom: 0.5
        case .topRight, .right, .bottomRight: 1
        }
    }
    private var y: CGFloat {
        switch self {
        case .topLeft, .top, .topRight: 0
        case .left, .right: 0.5
        case .bottomLeft, .bottom, .bottomRight: 1
        }
    }

    func point(on box: CGRect) -> CGPoint {
        CGPoint(x: box.minX + x * box.width, y: box.minY + y * box.height)
    }

    /// How far outside a box it can still be grabbed.
    static let reach: CGFloat = 8

    /// The handle under a point. The middle of even a small box is left free, so it can be moved.
    static func hit(_ point: CGPoint, on box: CGRect) -> BoxHandle? {
        guard box.insetBy(dx: -reach, dy: -reach).contains(point) else { return nil }
        func side(_ value: CGFloat, _ low: CGFloat, _ high: CGFloat, within reach: CGFloat) -> CGFloat {
            let inside = min(reach, (high - low) / 4)
            return value <= low + inside ? 0 : value >= high - inside ? 1 : 0.5
        }
        var x = side(point.x, box.minX, box.maxX, within: reach), y = side(point.y, box.minY, box.maxY, within: reach)
        // Corners reach further along the edges they end
        if x != 0.5, y == 0.5 { y = side(point.y, box.minY, box.maxY, within: reach * 2) }
        else if y != 0.5, x == 0.5 { x = side(point.x, box.minX, box.maxX, within: reach * 2) }
        return allCases.first { $0.x == x && $0.y == y }
    }

    /// The dots that are drawn. Edges too short for one can still be dragged.
    static func shown(on box: CGRect) -> [BoxHandle] {
        allCases.filter { $0.x != 0.5 && $0.y != 0.5 || ($0.x == 0.5 ? box.width : box.height) >= 44 }
    }

    /// The box after dragging this handle by `delta`. The opposite side stays where it is, and the box stays in `limits`.
    /// `aspect` is width over height, for boxes that keep their shape.
    func resized(_ box: CGRect, by delta: CGPoint, in limits: CGRect, minimum: CGFloat = 8, aspect: CGFloat? = nil) -> CGRect {
        // A box that is already smaller than the minimum may stay so
        let least = CGSize(width: min(minimum, box.width), height: min(minimum, box.height))
        let roomX = x == 0 ? box.maxX - limits.minX : limits.maxX - box.minX
        let roomY = y == 0 ? box.maxY - limits.minY : limits.maxY - box.minY
        var width = box.width, height = box.height
        if x != 0.5 { width = min(max(least.width, width + (x == 0 ? -delta.x : delta.x)), max(least.width, roomX)) }
        if y != 0.5 { height = min(max(least.height, height + (y == 0 ? -delta.y : delta.y)), max(least.height, roomY)) }
        var left = x == 0 ? box.maxX - width : box.minX, top = y == 0 ? box.maxY - height : box.minY
        if let aspect, aspect.isFinite, aspect > 0 {
            if y == 0.5 { width = min(width, limits.height * aspect) }
            else if x == 0.5 { width = min(height * aspect, limits.width) }
            else { width = min(max(width, height * aspect), roomX, roomY * aspect) }
            height = width / aspect
            // From an edge it grows evenly to both sides, as far as there is room
            left = x == 0 ? box.maxX - width : x == 1 ? box.minX : min(max(limits.minX, box.midX - width / 2), limits.maxX - width)
            top = y == 0 ? box.maxY - height : y == 1 ? box.minY : min(max(limits.minY, box.midY - height / 2), limits.maxY - height)
        }
        return CGRect(x: left, y: top, width: width, height: height)
    }

    @MainActor var cursor: NSCursor {
        if #available(macOS 15, *) {
            let position: NSCursor.FrameResizePosition = switch self {
            case .topLeft: .topLeft
            case .top: .top
            case .topRight: .topRight
            case .right: .right
            case .bottomRight: .bottomRight
            case .bottom: .bottom
            case .bottomLeft: .bottomLeft
            case .left: .left
            }
            return .frameResize(position: position, directions: .all)
        }
        // macOS 14 has no diagonal arrows to give out
        return switch self {
        case .left, .right: .resizeLeftRight
        case .top, .bottom: .resizeUpDown
        default: .crosshair
        }
    }

    static let dot: CGFloat = 10

    /// White with an outline, so it shows on any picture.
    @MainActor static func drawDot(at point: CGPoint) {
        let circle = NSBezierPath(ovalIn: CGRect(x: point.x - dot / 2, y: point.y - dot / 2, width: dot, height: dot))
        NSColor.white.setFill()
        circle.fill()
        NSColor.controlAccentColor.setStroke()
        circle.lineWidth = 2
        circle.stroke()
    }
}

extension View {
    /// Shows a cursor while the pointer is over this view.
    func hoverCursor(_ cursor: NSCursor) -> some View {
        onContinuousHover { phase in
            if case .active = phase { cursor.set() } else { NSCursor.arrow.set() }
        }
    }
}
