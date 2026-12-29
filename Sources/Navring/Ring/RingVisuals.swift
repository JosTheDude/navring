import AppKit
import SwiftUI

struct RingVisualSlice: Identifiable {
    let id: String
    let title: String
    let symbol: String
    var image: NSImage?
    var hasChildren = false
    var isOn = false
}

struct RingVisualState {
    var slices: [RingVisualSlice]
    var highlightedID: String?
    var centreTitle: String
    var pageIndex = 0
    var pageCount = 1
    var levelTitle: String?
    /// The pointer is on the middle of a second level, which goes back.
    var backHighlighted = false
}

enum RingWedgeGeometry {
    /// Converts clockwise-from-twelve slice centres to the angle convention used by `Path.addArc`.
    static func angles(index: Int, count: Int, gapDegrees: CGFloat) -> (start: CGFloat, end: CGFloat) {
        let sector = 360 / CGFloat(max(count, 1))
        let start = -90 + sector * (CGFloat(index) - 0.5) + gapDegrees / 2
        let end = -90 + sector * (CGFloat(index) + 0.5) - gapDegrees / 2
        return (start, end)
    }
}

struct RingWedgeShape: Shape {
    var index: Int
    var count: Int
    var innerRadius: CGFloat
    var outerRadius: CGFloat
    var gapDegrees: CGFloat = 2.5

    func path(in rect: CGRect) -> Path {
        guard count > 0 else { return Path() }
        let centre = CGPoint(x: rect.midX, y: rect.midY)
        let angles = RingWedgeGeometry.angles(index: index, count: count, gapDegrees: gapDegrees)
        let start = angles.start
        let end = angles.end
        var path = Path()
        path.addArc(center: centre, radius: outerRadius, startAngle: .degrees(start), endAngle: .degrees(end), clockwise: false)
        path.addArc(center: centre, radius: innerRadius, startAngle: .degrees(end), endAngle: .degrees(start), clockwise: true)
        path.closeSubpath()
        return path
    }
}

struct LiquidRimShape: Shape {
    var highlightAngle: CGFloat?
    var innerRadius: CGFloat
    var outerRadius: CGFloat
    var swell: CGFloat

    func path(in rect: CGRect) -> Path {
        let centre = CGPoint(x: rect.midX, y: rect.midY)
        let steps = 180
        var outer: [CGPoint] = []
        var inner: [CGPoint] = []
        let sigma = 0.52
        for step in 0...steps {
            let angle = CGFloat(step) / CGFloat(steps) * 2 * .pi
            var radius = outerRadius
            if let highlightAngle {
                let delta = atan2(sin(angle - highlightAngle), cos(angle - highlightAngle))
                let influence = exp(-(delta * delta) / (2 * sigma * sigma))
                radius += swell * influence
            }
            outer.append(CGPoint(x: centre.x + sin(angle) * radius, y: centre.y - cos(angle) * radius))
            inner.append(CGPoint(x: centre.x + sin(angle) * innerRadius, y: centre.y - cos(angle) * innerRadius))
        }
        // Two closed loops in opposite directions, so the outline has no seam at the top.
        var path = Path()
        path.addLines(outer)
        path.closeSubpath()
        path.addLines(inner.reversed())
        path.closeSubpath()
        return path
    }
}

struct LiquidSectorShape: Shape {
    var index: Int
    var count: Int
    var innerRadius: CGFloat
    var outerRadius: CGFloat
    var swell: CGFloat
    var gapDegrees: CGFloat = 1

    func path(in rect: CGRect) -> Path {
        guard count > 0 else { return Path() }
        let centre = CGPoint(x: rect.midX, y: rect.midY)
        let sector = 2 * .pi / CGFloat(count)
        let centreAngle = sector * CGFloat(index)
        let gap = gapDegrees * .pi / 180
        let start = centreAngle - sector / 2 + gap / 2
        let end = centreAngle + sector / 2 - gap / 2
        let steps = 36
        let sigma = 0.52
        var outer: [CGPoint] = []
        var inner: [CGPoint] = []
        for step in 0...steps {
            let angle = start + (end - start) * CGFloat(step) / CGFloat(steps)
            let delta = atan2(sin(angle - centreAngle), cos(angle - centreAngle))
            let influence = exp(-(delta * delta) / (2 * sigma * sigma))
            let radius = outerRadius + swell * influence
            outer.append(CGPoint(x: centre.x + sin(angle) * radius, y: centre.y - cos(angle) * radius))
            inner.append(CGPoint(x: centre.x + sin(angle) * innerRadius, y: centre.y - cos(angle) * innerRadius))
        }
        var path = Path()
        path.move(to: outer[0])
        for point in outer.dropFirst() { path.addLine(to: point) }
        for point in inner.reversed() { path.addLine(to: point) }
        path.closeSubpath()
        return path
    }
}

struct RingRadialSeparatorShape: Shape {
    var angle: CGFloat
    var innerRadius: CGFloat
    var outerRadius: CGFloat

    func path(in rect: CGRect) -> Path {
        let centre = CGPoint(x: rect.midX, y: rect.midY)
        var path = Path()
        path.move(to: CGPoint(x: centre.x + sin(angle) * innerRadius, y: centre.y - cos(angle) * innerRadius))
        path.addLine(to: CGPoint(x: centre.x + sin(angle) * outerRadius, y: centre.y - cos(angle) * outerRadius))
        return path
    }
}

struct RingOverlayView: View {
    static let diameter: CGFloat = 440
    static let centre = CGPoint(x: diameter / 2, y: diameter / 2)
    static let hitOuterRadius: CGFloat = 205
    /// The round middle as drawn. The liquid style leaves a wide empty band around it.
    static let centreRadius: CGFloat = 61

    static func hitInnerRadius(for style: RingStyle) -> CGFloat {
        style == .liquid ? 118 : 63
    }

    let state: RingVisualState
    let style: RingStyle
    let material: RingMaterial
    let accent: Color
    let showsLabels: Bool
    let presented: Bool

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// Changes when a second level or another page takes the ring over.
    private var level: String { "\(state.levelTitle ?? "").\(state.pageIndex)" }

    private var highlightIndex: Int? {
        state.slices.firstIndex { $0.id == state.highlightedID }
    }

    private var highlightAngle: CGFloat? {
        guard let highlightIndex, !state.slices.isEmpty else { return nil }
        return CGFloat(highlightIndex) / CGFloat(state.slices.count) * 2 * .pi
    }

    private var fillStyle: AnyShapeStyle {
        switch material {
        case .clear: AnyShapeStyle(.ultraThinMaterial)
        case .frosted: AnyShapeStyle(.regularMaterial)
        case .solid: AnyShapeStyle(Color(white: 0.085, opacity: 0.98))
        }
    }

    private var darkeningOpacity: Double {
        switch material {
        case .clear: 0.08
        case .frosted: 0.26
        case .solid: 0
        }
    }

    var body: some View {
        ZStack {
            Group {
                switch style {
                case .ring: classicRing
                case .solar: solarRing
                case .glass: glassRing
                case .liquid: liquidRing
                case .mono: monoRing
                }
            }
            .id(level)
            .transition(reduceMotion ? .opacity : .asymmetric(
                insertion: .opacity.combined(with: .scale(scale: 0.86)),
                removal: .opacity.animation(.easeOut(duration: 0.1))
            ))
            centreContent
            pageIndicator
        }
        .frame(width: Self.diameter, height: Self.diameter)
        .allowsHitTesting(false)
        .scaleEffect(presented ? 1 : 0.82)
        .opacity(presented ? 1 : 0)
        .blur(radius: presented || reduceMotion ? 0 : 8)
        .animation(reduceMotion ? nil : .spring(response: 0.32, dampingFraction: 0.76), value: presented)
        .animation(reduceMotion ? nil : .spring(response: 0.3, dampingFraction: 0.8), value: level)
        .animation(reduceMotion ? nil : .spring(response: 0.22, dampingFraction: 0.82), value: state.highlightedID)
    }

    private var classicRing: some View {
        ZStack {
            ForEach(Array(state.slices.enumerated()), id: \.element.id) { index, slice in
                wedgeView(index: index, slice: slice)
            }
            sliceContent(radius: 132, width: showsLabels ? 72 : 48, iconSize: 22)
        }
    }

    private func wedgeView(index: Int, slice: RingVisualSlice) -> some View {
        let shape = RingWedgeShape(index: index, count: state.slices.count, innerRadius: 72, outerRadius: 190)
        let highlighted = slice.id == state.highlightedID
        return ZStack {
            shape.fill(fillStyle)
            shape.fill(.black.opacity(darkeningOpacity))
            if highlighted {
                shape.fill(accent.opacity(material == .solid ? 0.24 : 0.30))
            }
            shape.stroke(highlighted ? accent.opacity(0.9) : .white.opacity(0.12), lineWidth: highlighted ? 1.2 : 0.55)
        }
        .compositingGroup()
        .shadow(color: .black.opacity(0.20), radius: 18, y: 10)
    }

    private var solarRing: some View {
        ZStack {
            Circle()
                .strokeBorder(fillStyle, lineWidth: 16)
                .overlay(Circle().strokeBorder(.black.opacity(darkeningOpacity), lineWidth: 16))
                .overlay(Circle().strokeBorder(.white.opacity(0.10), lineWidth: 0.6))
                .frame(width: 268, height: 268)
                .shadow(color: .black.opacity(0.22), radius: 20, y: 10)
            Circle()
                .stroke(accent.opacity(0.22), lineWidth: 1)
                .frame(width: 270, height: 270)
            ForEach(Array(state.slices.enumerated()), id: \.element.id) { index, slice in
                let highlighted = slice.id == state.highlightedID
                let size = min(62, max(48, 390 / CGFloat(max(state.slices.count, 1))))
                Circle()
                    .fill(fillStyle)
                    .overlay(Circle().fill(.black.opacity(darkeningOpacity)))
                    .overlay(Circle().strokeBorder(highlighted ? accent : .white.opacity(0.13), lineWidth: highlighted ? 1.4 : 0.6))
                    .overlay {
                        if highlighted { Circle().fill(accent.opacity(0.25)) }
                    }
                    .frame(width: size, height: size)
                    .shadow(color: highlighted ? accent.opacity(0.42) : .black.opacity(0.24), radius: highlighted ? 14 : 9, y: highlighted ? 0 : 5)
                    .scaleEffect(highlighted ? 1.10 : 1)
                    .position(RingGeometry.position(index: index, count: state.slices.count, centre: Self.centre, radius: 134))
            }
            splitSliceContent(iconRadius: 134, labelRadius: 187, width: 64, iconSize: 20)
        }
    }

    private var glassRing: some View {
        ZStack {
            Circle()
                .strokeBorder(.white.opacity(0.07), lineWidth: 1)
                .frame(width: 300, height: 300)
            ForEach(Array(state.slices.enumerated()), id: \.element.id) { index, slice in
                let highlighted = slice.id == state.highlightedID
                let chord = 2 * 138 * sin(.pi / CGFloat(max(state.slices.count, 1)))
                let tileWidth = min(78, max(56, chord - 12))
                RoundedRectangle(cornerRadius: 17, style: .continuous)
                    .fill(fillStyle)
                    .overlay(RoundedRectangle(cornerRadius: 17, style: .continuous).fill(.black.opacity(darkeningOpacity)))
                    .overlay(RoundedRectangle(cornerRadius: 17, style: .continuous).strokeBorder(highlighted ? accent : .white.opacity(0.14), lineWidth: highlighted ? 1.5 : 0.6))
                    .overlay {
                        if highlighted {
                            RoundedRectangle(cornerRadius: 17, style: .continuous).fill(accent.opacity(0.22))
                        }
                    }
                    .frame(width: tileWidth, height: 58)
                    .shadow(color: highlighted ? accent.opacity(0.34) : .black.opacity(0.24), radius: highlighted ? 15 : 10, y: highlighted ? 0 : 6)
                    .scaleEffect(highlighted ? 1.08 : 1)
                    .position(RingGeometry.position(index: index, count: state.slices.count, centre: Self.centre, radius: 138))
            }
            let chord = 2 * 138 * sin(.pi / CGFloat(max(state.slices.count, 1)))
            let tileWidth = min(78, max(56, chord - 12))
            sliceContent(radius: 138, width: showsLabels ? tileWidth - 8 : 46, iconSize: 19)
        }
    }

    private var liquidRing: some View {
        ZStack {
            LiquidRimShape(highlightAngle: highlightAngle, innerRadius: 118, outerRadius: 184, swell: 18)
                .fill(fillStyle)
                .overlay(LiquidRimShape(highlightAngle: highlightAngle, innerRadius: 118, outerRadius: 184, swell: 18).fill(.black.opacity(darkeningOpacity)))
                .overlay(LiquidRimShape(highlightAngle: highlightAngle, innerRadius: 118, outerRadius: 184, swell: 18).stroke(.white.opacity(0.14), lineWidth: 0.7))
                .shadow(color: .black.opacity(0.26), radius: 16, y: 8)
            if let highlightIndex {
                LiquidSectorShape(index: highlightIndex, count: state.slices.count, innerRadius: 118, outerRadius: 184, swell: 18)
                    .fill(accent.opacity(0.22))
                LiquidSectorShape(index: highlightIndex, count: state.slices.count, innerRadius: 118, outerRadius: 184, swell: 18)
                    .stroke(accent.opacity(0.30), lineWidth: 0.8)
            }
            ForEach(Array(state.slices.enumerated()), id: \.element.id) { index, slice in
                let angle = CGFloat(index) / CGFloat(max(state.slices.count, 1)) * 2 * .pi
                let boundary = angle + .pi / CGFloat(max(state.slices.count, 1))
                RingRadialSeparatorShape(angle: boundary, innerRadius: 123, outerRadius: 179)
                    .stroke(.white.opacity(0.09), lineWidth: 0.55)
            }
            sliceContent(radius: 151, width: showsLabels ? 60 : 46, iconSize: 20)
        }
    }

    private var monoRing: some View {
        ZStack {
            Circle()
                .stroke(.white.opacity(material == .solid ? 0.08 : 0.045), lineWidth: material == .solid ? 1.2 : 0.8)
                .frame(width: 278, height: 278)
            ForEach(Array(state.slices.enumerated()), id: \.element.id) { index, slice in
                if slice.id == state.highlightedID {
                    Circle()
                        .stroke(accent.opacity(0.78), lineWidth: 1.4)
                        .frame(width: 48, height: 48)
                        .shadow(color: accent.opacity(0.52), radius: 10)
                        .position(RingGeometry.position(index: index, count: state.slices.count, centre: Self.centre, radius: 139))
                }
            }
            splitSliceContent(iconRadius: 139, labelRadius: 187, width: 64, iconSize: 23, monochrome: true)
        }
    }

    private func splitSliceContent(iconRadius: CGFloat, labelRadius: CGFloat, width: CGFloat, iconSize: CGFloat, monochrome: Bool = false) -> some View {
        ZStack {
            ForEach(Array(state.slices.enumerated()), id: \.element.id) { index, slice in
                let highlighted = slice.id == state.highlightedID
                icon(for: slice, size: iconSize, highlighted: highlighted, monochrome: monochrome)
                    .position(RingGeometry.position(index: index, count: state.slices.count, centre: Self.centre, radius: iconRadius))
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(slice.title)
                    .accessibilityHint(slice.hasChildren ? "Opens a second level" : "Drop or click to run")
            }
            if showsLabels {
                ForEach(Array(state.slices.enumerated()), id: \.element.id) { index, slice in
                    let highlighted = slice.id == state.highlightedID
                    Text(slice.title)
                        .font(.system(size: 9.5, weight: highlighted ? .semibold : .medium))
                        .foregroundStyle(highlighted ? Color.white : Color.white.opacity(0.78))
                        .multilineTextAlignment(.center)
                        .lineLimit(2)
                        .minimumScaleFactor(0.76)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(width: width)
                        .position(RingGeometry.position(index: index, count: state.slices.count, centre: Self.centre, radius: labelRadius))
                        .accessibilityHidden(true)
                }
            }
        }
    }

    private func sliceContent(radius: CGFloat, width: CGFloat, iconSize: CGFloat, monochrome: Bool = false) -> some View {
        ForEach(Array(state.slices.enumerated()), id: \.element.id) { index, slice in
            let highlighted = slice.id == state.highlightedID
            VStack(spacing: showsLabels ? 3 : 0) {
                icon(for: slice, size: iconSize, highlighted: highlighted, monochrome: monochrome)
                if showsLabels {
                    Text(slice.title)
                        .font(.system(size: 9.5, weight: highlighted ? .semibold : .medium))
                        .foregroundStyle(highlighted ? Color.white : Color.white.opacity(0.78))
                        .multilineTextAlignment(.center)
                        .lineLimit(2)
                        .minimumScaleFactor(0.76)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(width: width)
            .position(RingGeometry.position(index: index, count: state.slices.count, centre: Self.centre, radius: radius))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(slice.title)
            .accessibilityHint(slice.hasChildren ? "Opens a second level" : "Drop or click to run")
        }
    }

    @ViewBuilder private func icon(for slice: RingVisualSlice, size: CGFloat, highlighted: Bool, monochrome: Bool) -> some View {
        ZStack(alignment: .bottomTrailing) {
            Group {
                if let image = slice.image {
                    Image(nsImage: image)
                        .resizable()
                        .interpolation(.high)
                        .aspectRatio(contentMode: .fit)
                        .clipShape(RoundedRectangle(cornerRadius: size * 0.22, style: .continuous))
                } else {
                    Image(systemName: slice.symbol)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .symbolRenderingMode(monochrome ? .monochrome : .hierarchical)
                        .font(.system(size: size, weight: .medium))
                }
            }
            .frame(width: size, height: size)
            .foregroundStyle(highlighted ? accent : Color.white.opacity(monochrome ? 0.92 : 0.86))
            .shadow(color: highlighted ? accent.opacity(0.35) : .black.opacity(0.25), radius: highlighted ? 5 : 2, y: 1)
            if slice.isOn {
                Circle()
                    .fill(accent)
                    .frame(width: 7, height: 7)
                    .overlay(Circle().strokeBorder(.black.opacity(0.5), lineWidth: 0.6))
                    .offset(x: 2, y: 2)
            }
        }
    }

    private var centreContent: some View {
        Group {
            if style == .mono {
                VStack(spacing: 3) {
                    Text(state.centreTitle)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.92))
                        .lineLimit(state.levelTitle == nil ? 2 : 1)
                        .multilineTextAlignment(.center)
                        .minimumScaleFactor(0.75)
                    if state.levelTitle != nil { backLabel }
                }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 9)
                    .frame(width: 122, height: 62)
                    .background(accent.opacity(state.backHighlighted ? 0.25 : 0), in: Capsule(style: .circular))
                    .background(.black.opacity(darkeningOpacity), in: Capsule(style: .circular))
                    .background(fillStyle, in: Capsule(style: .circular))
                    .overlay(Capsule(style: .circular).strokeBorder(state.backHighlighted ? accent : .white.opacity(0.12), lineWidth: state.backHighlighted ? 1.4 : 0.6))
                    .shadow(color: .black.opacity(0.20), radius: 12, y: 6)
            } else {
                Circle()
                    .fill(fillStyle)
                    .overlay(Circle().fill(.black.opacity(darkeningOpacity + 0.04)))
                    .overlay(Circle().fill(accent.opacity(state.backHighlighted ? 0.25 : 0)))
                    .overlay(Circle().strokeBorder(highlightIndex == nil && !state.backHighlighted ? .white.opacity(0.13) : accent.opacity(0.55), lineWidth: 0.8))
                    .frame(width: Self.centreRadius * 2, height: Self.centreRadius * 2)
                    .shadow(color: .black.opacity(0.24), radius: 16, y: 8)
                    .overlay {
                        VStack(spacing: 4) {
                            if let levelTitle = state.levelTitle, levelTitle != state.centreTitle {
                                Text(levelTitle)
                                    .font(.system(size: 9, weight: .medium))
                                    .foregroundStyle(accent.opacity(0.95))
                                    .textCase(.uppercase)
                                    .tracking(0.5)
                                    .lineLimit(1)
                            }
                            Text(state.centreTitle)
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(.white.opacity(0.94))
                                .multilineTextAlignment(.center)
                                .lineLimit(state.levelTitle == nil ? 3 : 2)
                                .minimumScaleFactor(0.72)
                                .fixedSize(horizontal: false, vertical: true)
                                .padding(.horizontal, 15)
                            if state.levelTitle != nil { backLabel }
                        }
                    }
            }
        }
        .position(Self.centre)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(state.levelTitle == nil ? state.centreTitle : "\(state.centreTitle). Back")
        .animation(reduceMotion ? nil : .easeOut(duration: 0.15), value: state.backHighlighted)
    }

    private var backLabel: some View {
        Label("Back", systemImage: "chevron.left")
            .labelStyle(.titleAndIcon)
            .font(.system(size: 10.5, weight: .semibold))
            .foregroundStyle(.white.opacity(state.backHighlighted ? 1 : 0.72))
    }

    @ViewBuilder private var pageIndicator: some View {
        if state.pageCount > 1 {
            HStack(spacing: 11) {
                Image(systemName: "chevron.left")
                Text("\(state.pageIndex + 1) of \(state.pageCount)")
                    .font(.system(size: 10, weight: .semibold).monospacedDigit())
                Image(systemName: "chevron.right")
            }
            .foregroundStyle(.white.opacity(0.72))
            .padding(.horizontal, 13)
            .padding(.vertical, 7)
            .background(.black.opacity(0.34), in: Capsule())
            .overlay(Capsule().strokeBorder(.white.opacity(0.12), lineWidth: 0.5))
            .position(x: Self.centre.x, y: Self.diameter - 29)
            .accessibilityElement(children: .combine)
            .accessibilityLabel("Page \(state.pageIndex + 1) of \(state.pageCount)")
        }
    }
}
