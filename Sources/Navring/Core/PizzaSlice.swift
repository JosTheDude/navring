import SwiftUI

/// SF Symbols has no pizza. Fill all of it with the even-odd rule, which cuts out the pepperoni.
struct PizzaSlice: Shape {
    enum Part { case crust, cheese, pepperoni }
    var parts: [Part] = [.crust, .cheese, .pepperoni]

    func path(in r: CGRect) -> Path {
        func at(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: r.minX + x * r.width, y: r.minY + y * r.height) }
        var p = Path()
        if parts.contains(.crust) {
            var arc = Path()
            arc.move(to: at(0.11, 0.2))
            arc.addQuadCurve(to: at(0.89, 0.2), control: at(0.5, 0.02))
            p.addPath(arc.strokedPath(StrokeStyle(lineWidth: r.width * 0.21, lineCap: .round)))
        }
        if parts.contains(.cheese) {
            p.move(to: at(0.1, 0.38))
            p.addQuadCurve(to: at(0.9, 0.38), control: at(0.5, 0.2))
            p.addLine(to: at(0.57, 0.95))
            p.addQuadCurve(to: at(0.43, 0.95), control: at(0.5, 1.05))
            p.closeSubpath()
        }
        if parts.contains(.pepperoni) {
            for (x, y, d) in [(0.37, 0.46, 0.2), (0.62, 0.55, 0.2), (0.48, 0.75, 0.14)] {
                let c = at(x, y), d = d * r.width
                p.addEllipse(in: CGRect(x: c.x - d / 2, y: c.y - d / 2, width: d, height: d))
            }
        }
        return p
    }

    /// For menus. Takes the text's colour.
    static func templateImage(size: CGSize) -> NSImage {
        let image = NSImage(size: size, flipped: true) { rect in
            guard let context = NSGraphicsContext.current?.cgContext else { return false }
            context.addPath(PizzaSlice().path(in: rect).cgPath)
            context.fillPath(using: .evenOdd)
            return true
        }
        image.isTemplate = true
        return image
    }
}
