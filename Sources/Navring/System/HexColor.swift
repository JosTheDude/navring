import AppKit

enum HexColor {
    static func hex(from color: NSColor) -> String? {
        guard let rgb = color.usingColorSpace(.sRGB) else { return nil }
        func byte(_ value: CGFloat) -> Int { Int((value * 255).rounded()) }
        return String(format: "#%02X%02X%02X", byte(rgb.redComponent), byte(rgb.greenComponent), byte(rgb.blueComponent))
    }

    static func color(from hex: String) -> NSColor? {
        let digits = hex.hasPrefix("#") ? String(hex.dropFirst()) : hex
        guard digits.count == 6, let number = UInt32(digits, radix: 16) else { return nil }
        return NSColor(srgbRed: CGFloat(number >> 16 & 255) / 255,
                       green: CGFloat(number >> 8 & 255) / 255,
                       blue: CGFloat(number & 255) / 255,
                       alpha: 1)
    }

    static func normalized(_ hex: String) -> String? {
        guard let color = color(from: hex) else { return nil }
        return self.hex(from: color)
    }
}
