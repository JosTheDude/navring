import SwiftUI

enum RingStyle: String, CaseIterable, Codable { case ring, solar, glass, liquid, mono }
enum RingMaterial: String, CaseIterable, Codable { case clear, frosted, solid }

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
}
