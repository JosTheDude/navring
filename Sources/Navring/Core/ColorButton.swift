import AppKit
import SwiftUI

/// Hue, saturation and brightness from 0 to 1. Kept apart from the colour itself, because grey has no hue and black has
/// no saturation, and the handles must not jump when a drag passes through either.
struct HSB: Equatable {
    var hue = 0.0, saturation = 0.0, brightness = 1.0

    var color: NSColor { NSColor(colorSpace: .sRGB, hue: hue, saturation: saturation, brightness: brightness, alpha: 1) }
    var hex: String { HexColor.hex(from: color) ?? "#FFFFFF" }

    /// Takes over a colour chosen elsewhere, and keeps what that colour can't say.
    mutating func adopt(_ new: NSColor) {
        guard HexColor.hex(from: new) != hex, let rgb = new.usingColorSpace(.sRGB) else { return }
        if rgb.saturationComponent > 0, rgb.brightnessComponent > 0 { hue = rgb.hueComponent }
        if rgb.brightnessComponent > 0 { saturation = rgb.saturationComponent }
        brightness = rgb.brightnessComponent
    }
}

/// A swatch that opens Navring's own colour picker, in place of the system's floating Colors window.
struct ColorButton<Swatch: View>: View {
    let title: String
    @Binding var selection: Color
    @ViewBuilder let swatch: Swatch
    @State private var isOpen = false

    var body: some View {
        Button { isOpen.toggle() } label: { swatch }
            .buttonStyle(.plain)
            .help(title)
            .accessibilityLabel(title)
            .accessibilityValue(HexColor.hex(from: NSColor(selection)) ?? "")
            .popover(isPresented: $isOpen, arrowEdge: .bottom) { ColorEditor(selection: $selection) }
    }
}

/// The picker with its title in front, for the bar under a tool.
struct LabeledColorButton: View {
    let title: String
    @Binding var selection: Color
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        HStack(spacing: 8) {
            Text(title).accessibilityHidden(true)
            ColorButton(title: title, selection: $selection) {
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(selection)
                    .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(.white.opacity(0.25)))
                    .frame(width: 34, height: 20)
            }
        }
        .opacity(isEnabled ? 1 : 0.4)
    }
}

struct ColorEditor: View {
    private static let width: CGFloat = 220
    @Binding var selection: Color
    @State private var hsb = HSB()
    @State private var text = ""
    @FocusState private var typing: Bool

    init(selection: Binding<Color>) {
        _selection = selection
        var start = HSB()
        start.adopt(NSColor(selection.wrappedValue))
        _hsb = State(initialValue: start)
        _text = State(initialValue: start.hex)
    }

    var body: some View {
        VStack(spacing: 12) {
            field
            hueTrack
            HStack(spacing: 8) {
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(Color(nsColor: hsb.color))
                    .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(.white.opacity(0.2)))
                    .frame(width: 28, height: 28)
                    .accessibilityHidden(true)
                TextField("Hex colour", text: $text)
                    .textFieldStyle(.plain)
                    .font(.system(size: 13, weight: .medium).monospaced())
                    .focused($typing)
                    .padding(.horizontal, 9)
                    .frame(height: 28)
                    .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                    .onChange(of: text) { _, new in
                        if typing, let color = HexColor.color(from: new.trimmingCharacters(in: .whitespaces)) { change { $0.adopt(color) } }
                    }
                    .onSubmit { text = hsb.hex }
                Button(action: pickFromScreen) {
                    Image(systemName: "eyedropper")
                        .frame(width: 28, height: 28)
                        .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                }
                .buttonStyle(.plain)
                .help("Pick from the screen")
                .accessibilityLabel("Pick from the screen")
            }
        }
        .padding(14)
        .frame(width: Self.width + 28)
        .onChange(of: selection) { _, new in hsb.adopt(NSColor(new)) }
        .onChange(of: hsb) { _, new in
            // Typing a colour leaves the text alone. Dragging while the field has the keyboard does not.
            if !typing || HexColor.color(from: text.trimmingCharacters(in: .whitespaces)).flatMap(HexColor.hex(from:)) != new.hex { text = new.hex }
        }
        .onChange(of: typing) { _, now in if !now { text = hsb.hex } }
    }

    /// Saturation from left to right, brightness from bottom to top.
    private var field: some View {
        let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)
        let size = CGSize(width: Self.width, height: 140)
        return ZStack {
            Color(nsColor: HSB(hue: hsb.hue, saturation: 1, brightness: 1).color)
            LinearGradient(colors: [.white, .white.opacity(0)], startPoint: .leading, endPoint: .trailing)
            LinearGradient(colors: [.black.opacity(0), .black], startPoint: .top, endPoint: .bottom)
        }
        .clipShape(shape)
        .overlay(shape.strokeBorder(.white.opacity(0.12)))
        .overlay { handle(Color(nsColor: hsb.color)).position(x: hsb.saturation * size.width, y: (1 - hsb.brightness) * size.height) }
        .frame(width: size.width, height: size.height)
        .contentShape(Rectangle())
        .gesture(DragGesture(minimumDistance: 0).onChanged { drag in
            change {
                $0.saturation = Self.fraction(drag.location.x, of: size.width)
                $0.brightness = 1 - Self.fraction(drag.location.y, of: size.height)
            }
        })
        .accessibilityRepresentation {
            VStack {
                Slider(value: component(\.saturation), in: 0...1) { Text("Saturation") }
                Slider(value: component(\.brightness), in: 0...1) { Text("Brightness") }
            }
        }
    }

    private var hueTrack: some View {
        let height: CGFloat = 14
        return Capsule()
            .fill(LinearGradient(
                colors: (0...12).map { Color(nsColor: HSB(hue: Double($0) / 12, saturation: 1, brightness: 1).color) },
                startPoint: .leading, endPoint: .trailing
            ))
            .overlay(Capsule().strokeBorder(.white.opacity(0.12)))
            .overlay {
                handle(Color(nsColor: HSB(hue: hsb.hue, saturation: 1, brightness: 1).color))
                    .position(x: height / 2 + hsb.hue * (Self.width - height), y: height / 2)
            }
            .frame(width: Self.width, height: height)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { drag in
                change { $0.hue = Self.fraction(drag.location.x - height / 2, of: Self.width - height) }
            })
            .accessibilityRepresentation { Slider(value: component(\.hue), in: 0...1) { Text("Hue") } }
    }

    private func handle(_ color: Color) -> some View {
        Circle()
            .fill(color)
            .overlay(Circle().strokeBorder(.white, lineWidth: 2.5))
            .frame(width: 18, height: 18)
            .shadow(color: .black.opacity(0.4), radius: 3, y: 1)
    }

    private static func fraction(_ value: CGFloat, of length: CGFloat) -> Double { min(max(value / length, 0), 1) }

    private func component(_ path: WritableKeyPath<HSB, Double>) -> Binding<Double> {
        Binding(get: { hsb[keyPath: path] }, set: { new in change { $0[keyPath: path] = new } })
    }

    private func change(_ edit: (inout HSB) -> Void) {
        edit(&hsb)
        selection = Color(nsColor: hsb.color)
    }

    private func pickFromScreen() {
        NSColorSampler().show { color in
            guard let color else { return }
            MainActor.assumeIsolated { change { $0.adopt(color) } }
        }
    }
}
