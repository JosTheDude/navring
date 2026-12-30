import SwiftUI

/// A row that carries on underneath when the window is too narrow for it.
struct FlowRow: Layout {
    var spacing: CGFloat = 12
    var lineSpacing: CGFloat = 10

    struct Cache {}
    func makeCache(subviews: Subviews) -> Cache { Cache() }

    private func rows(_ width: CGFloat, _ subviews: Subviews) -> [(height: CGFloat, items: [(index: Int, x: CGFloat, size: CGSize)])] {
        var rows: [(height: CGFloat, items: [(index: Int, x: CGFloat, size: CGSize)])] = []
        var x: CGFloat = 0
        for (index, view) in subviews.enumerated() {
            var size = view.sizeThatFits(.unspecified)
            if size.width > width { size = view.sizeThatFits(ProposedViewSize(width: width, height: nil)) }
            if rows.isEmpty || x + size.width > width + 0.5 {
                rows.append((0, []))
                x = 0
            }
            rows[rows.count - 1].items.append((index, x, size))
            rows[rows.count - 1].height = max(rows[rows.count - 1].height, size.height)
            x += size.width + spacing
        }
        return rows
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout Cache) -> CGSize {
        let rows = rows(proposal.width ?? .infinity, subviews)
        let width = rows.compactMap { $0.items.last.map { $0.x + $0.size.width } }.max() ?? 0
        return CGSize(width: width, height: rows.map(\.height).reduce(0, +) + lineSpacing * CGFloat(max(0, rows.count - 1)))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout Cache) {
        var y = bounds.minY
        for row in rows(bounds.width, subviews) {
            for item in row.items {
                subviews[item.index].place(at: CGPoint(x: bounds.minX + item.x, y: y + row.height / 2), anchor: .leading,
                                           proposal: ProposedViewSize(item.size))
            }
            y += row.height + lineSpacing
        }
    }
}

/// A segmented picker whose highlight slides to the new choice.
struct SlidingPicker<Value: Hashable>: View {
    let title: String
    @Binding var selection: Value
    let options: [(value: Value, label: String)]
    var showsTitle = true
    @ObservedObject private var look = Look.shared
    @Namespace private var highlight
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 10) {
            if showsTitle { Text(title).fixedSize() }
            HStack(spacing: 0) {
                ForEach(options, id: \.value) { option in
                    let selected = option.value == selection
                    Button { select(option.value) } label: {
                        Text(option.label)
                            .font(.callout.weight(.medium))
                            .lineLimit(1)
                            .foregroundStyle(selected ? look.accent.readableText : .primary.opacity(0.75))
                            .padding(.horizontal, 13)
                            .frame(height: 24)
                            .background {
                                if selected {
                                    Capsule(style: .circular).fill(look.accent)
                                        .matchedGeometryEffect(id: "highlight", in: highlight)
                                }
                            }
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .focusable(false) // the arrow keys move between them
                }
            }
            .padding(2)
            .background(.primary.opacity(0.08), in: Capsule(style: .circular))
            .contentShape(.focusEffect, Capsule(style: .circular))
            .focusable(interactions: .activate)
            .onKeyPress(.leftArrow) { step(-1) }
            .onKeyPress(.rightArrow) { step(1) }
        }
        .accessibilityRepresentation {
            Picker(title, selection: $selection) {
                ForEach(options, id: \.value) { Text($0.label).tag($0.value) }
            }
        }
    }

    private func select(_ value: Value) {
        withAnimation(reduceMotion ? nil : .snappy(duration: 0.28)) { selection = value }
    }

    private func step(_ offset: Int) -> KeyPress.Result {
        guard let index = options.firstIndex(where: { $0.value == selection }), options.indices.contains(index + offset) else { return .ignored }
        select(options[index + offset].value)
        return .handled
    }
}

/// The buttons in a tool's bar. The one that finishes the job is filled with the ring's accent.
struct ToolButtonStyle: ButtonStyle {
    var primary = false

    func makeBody(configuration: Configuration) -> some View { ToolButtonBody(configuration: configuration, primary: primary) }
}

extension ButtonStyle where Self == ToolButtonStyle {
    static var tool: ToolButtonStyle { ToolButtonStyle() }
    static var toolPrimary: ToolButtonStyle { ToolButtonStyle(primary: true) }
}

private struct ToolButtonBody: View {
    let configuration: ButtonStyleConfiguration
    let primary: Bool
    @ObservedObject private var look = Look.shared
    @State private var hovering = false
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.controlSize) private var controlSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let small = controlSize == .small
        let lit = hovering && isEnabled
        configuration.label
            .font(small ? .callout : .body)
            .fontWeight(primary ? .semibold : .medium)
            .lineLimit(1)
            .foregroundStyle(primary ? look.accent.readableText : .primary)
            .padding(.horizontal, small ? 9 : 13)
            .frame(height: small ? 22 : 28)
            .background(primary ? look.accent.opacity(lit ? 1 : 0.9) : .primary.opacity(lit ? 0.17 : 0.1), in: Capsule(style: .circular))
            .contentShape(Capsule(style: .circular))
            .contentShape(.focusEffect, Capsule(style: .circular))
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.96 : 1)
            .opacity(isEnabled ? 1 : 0.4)
            .onHover { hovering = $0 }
            .animation(.easeOut(duration: 0.12), value: hovering)
            .animation(.snappy(duration: 0.18), value: configuration.isPressed)
            .animation(.easeOut(duration: 0.18), value: isEnabled)
    }
}

/// Words that change while a tool is used. Numbers roll over to the new value.
private struct ChangingText<Value: Equatable>: ViewModifier {
    let value: Value
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .contentTransition(reduceMotion ? .identity : .numericText())
            .animation(reduceMotion ? nil : .snappy(duration: 0.28), value: value)
    }
}

private struct Glide<Value: Equatable>: ViewModifier {
    let value: Value
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View { content.animation(reduceMotion ? nil : .snappy(duration: 0.28), value: value) }
}

extension View {
    func rolls<Value: Equatable>(with value: Value) -> some View { modifier(ChangingText(value: value)) }
    /// Moves everything inside to its new place when `value` changes.
    func glides<Value: Equatable>(with value: Value) -> some View { modifier(Glide(value: value)) }
    /// A line of help or a warning. It wraps instead of being cut.
    func hint(_ color: Color = .secondary) -> some View {
        font(.callout).foregroundStyle(color).fixedSize(horizontal: false, vertical: true)
    }
}

extension AnyTransition {
    /// For a row that comes and goes inside a tool.
    static var row: AnyTransition { .opacity.combined(with: .offset(y: -6)) }
}

/// Lets the arrow keys reach a handle, with an outline that shows on any accent in place of the system's blue box.
private struct HandleFocus<Outline: InsettableShape>: ViewModifier {
    let outline: Outline
    @FocusState private var focused: Bool

    func body(content: Content) -> some View {
        content
            .overlay {
                ZStack {
                    outline.strokeBorder(.white, lineWidth: 1.5)
                    outline.inset(by: 1.5).strokeBorder(.black.opacity(0.75), lineWidth: 1.5)
                }
                .opacity(focused ? 1 : 0)
            }
            .focusable()
            .focused($focused)
            .focusEffectDisabled()
    }
}

extension View {
    func handleFocus(_ outline: some InsettableShape) -> some View { modifier(HandleFocus(outline: outline)) }
}
