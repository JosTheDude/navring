import SwiftUI

enum RingStyle: String, CaseIterable, Codable { case ring, solar, glass, liquid, mono }
enum RingMaterial: String, CaseIterable, Codable {
    case clear, frosted, solid

    var fill: AnyShapeStyle {
        switch self {
        case .clear: AnyShapeStyle(.ultraThinMaterial)
        case .frosted: AnyShapeStyle(.regularMaterial)
        case .solid: AnyShapeStyle(Color(white: 0.085, opacity: 0.98))
        }
    }

    /// Black laid over the fill, so white text stays readable on a bright desktop.
    var darkening: Double {
        switch self {
        case .clear: 0.08
        case .frosted: 0.26
        case .solid: 0
        }
    }
}

/// How the ring looks. Stored in user defaults; the accent is "#RRGGBB".
@MainActor final class Look: ObservableObject {
    static let shared = Look()
    static let accents: [(name: String, hex: String)] = [
        ("White", "#F5F5F7"), ("Champagne", "#E9D3A8"), ("Amber", "#FFB340"), ("Ice", "#A9DDF7"),
    ]
    @AppStorage("look.style") var style = RingStyle.ring
    @AppStorage("look.material") var material = RingMaterial.frosted
    @AppStorage("look.accent") var accentHex = "#F5F5F7"
    var accent: Color { Color(hex: accentHex) ?? .white }
}

extension Color {
    init?(hex: String) {
        let digits = hex.hasPrefix("#") ? String(hex.dropFirst()) : hex
        guard digits.count == 6, let n = UInt32(digits, radix: 16) else { return nil }
        self.init(.sRGB, red: Double(n >> 16 & 255) / 255, green: Double(n >> 8 & 255) / 255, blue: Double(n & 255) / 255)
    }
    /// Black or white, whichever reads better on this colour.
    var readableText: Color {
        guard let c = NSColor(self).usingColorSpace(.sRGB) else { return .white }
        return 0.299 * c.redComponent + 0.587 * c.greenComponent + 0.114 * c.blueComponent > 0.55 ? .black.opacity(0.85) : .white
    }
}
