import Foundation

enum RingHit: Equatable {
    case outside
    case centre
    case slice(Int)
}

/// Whether the pointer was brought to a slice, or the slice only appeared under it: when a level opens, or when a ring
/// near the screen edge is moved inwards.
struct RingAim {
    var point = CGPoint.zero
    /// Zero until the slices change for the first time.
    var changedAt: TimeInterval = 0

    func isTooSoon(now: TimeInterval) -> Bool { now - changedAt < 0.3 }

    func isDeliberate(at pointer: CGPoint, now: TimeInterval) -> Bool {
        !isTooSoon(now: now) && hypot(pointer.x - point.x, pointer.y - point.y) >= 8
    }
}

/// Pulling the pointer outwards from a slice stretches it, and far enough chooses it.
enum RingPull: String, CaseIterable {
    case off, short, long

    /// Inside the slice, so that the stretch is felt before the pointer leaves it.
    static let start: CGFloat = 185
    /// Leaving a slice sooner than this is moving away from the ring, not pulling.
    static let dwell: TimeInterval = 0.12

    /// The distance from the middle that chooses the slice. A ring at the screen edge leaves room for the short one only.
    var end: CGFloat { self == .long ? 262 : 222 }

    /// How far a drag, which only chooses when it is dropped, can be pulled before it leaves the slice.
    var reach: CGFloat { end + 30 }

    func progress(at point: CGPoint, centre: CGPoint) -> CGFloat {
        guard self != .off else { return 0 }
        return min(1, max(0, (hypot(point.x - centre.x, point.y - centre.y) - Self.start) / (end - Self.start)))
    }
}

/// Pure radial geometry. Angles are clockwise from twelve o'clock in a flipped (y-down) view.
enum RingGeometry {
    static let maximumPerPage = 10

    static func angle(at point: CGPoint, centre: CGPoint) -> CGFloat {
        let dx = point.x - centre.x
        let dy = point.y - centre.y
        let radians = atan2(dx, -dy)
        let positive = radians < 0 ? radians + 2 * .pi : radians
        return positive
    }

    static func position(index: Int, count: Int, centre: CGPoint, radius: CGFloat) -> CGPoint {
        guard count > 0 else { return centre }
        let angle = CGFloat(index) / CGFloat(count) * 2 * .pi
        return CGPoint(x: centre.x + sin(angle) * radius, y: centre.y - cos(angle) * radius)
    }

    /// Hit-tests equal sectors in an annulus. The neutral middle is deliberately separate so a drop there can cancel.
    static func hit(at point: CGPoint,
                    centre: CGPoint,
                    count: Int,
                    innerRadius: CGFloat,
                    outerRadius: CGFloat) -> RingHit {
        let distance = hypot(point.x - centre.x, point.y - centre.y)
        if distance <= innerRadius { return .centre }
        guard distance <= outerRadius, count > 0 else { return .outside }
        let sector = 2 * .pi / CGFloat(count)
        let rotated = angle(at: point, centre: centre) + sector / 2
        let wrapped = rotated.truncatingRemainder(dividingBy: 2 * .pi)
        return .slice(Int(wrapped / sector) % count)
    }

    /// Clamp a ring centre to the visible frame of the display under the pointer, or the nearest display.
    /// Frames use normal AppKit global coordinates and may have negative origins.
    static func clampedCentre(_ desired: CGPoint,
                              size: CGSize,
                              screens: [CGRect],
                              margin: CGFloat = 12) -> CGPoint {
        guard !screens.isEmpty else { return desired }
        let screen = screens.first(where: { $0.insetBy(dx: -1, dy: -1).contains(desired) })
            ?? screens.min(by: { distance(from: desired, to: $0) < distance(from: desired, to: $1) })
            ?? screens[0]
        let halfWidth = size.width / 2
        let halfHeight = size.height / 2
        let lowX = screen.minX + margin + halfWidth
        let highX = screen.maxX - margin - halfWidth
        let lowY = screen.minY + margin + halfHeight
        let highY = screen.maxY - margin - halfHeight
        let x = lowX > highX ? screen.midX : min(max(desired.x, lowX), highX)
        let y = lowY > highY ? screen.midY : min(max(desired.y, lowY), highY)
        return CGPoint(x: x, y: y)
    }

    private static func distance(from point: CGPoint, to rect: CGRect) -> CGFloat {
        let dx = point.x < rect.minX ? rect.minX - point.x : max(0, point.x - rect.maxX)
        let dy = point.y < rect.minY ? rect.minY - point.y : max(0, point.y - rect.maxY)
        return hypot(dx, dy)
    }
}
