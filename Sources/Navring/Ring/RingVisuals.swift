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
    /// How far the highlighted slice is pulled out: 1 chooses it.
    var pull: CGFloat = 0
    /// Set while the ring closes because this slice was chosen.
    var chosenID: String?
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
    /// How far the middle of the outer edge bulges out.
    var bulge: CGFloat = 0

    var animatableData: CGFloat {
        get { bulge }
        set { bulge = newValue }
    }

    func path(in rect: CGRect) -> Path {
        guard count > 0 else { return Path() }
        let centre = CGPoint(x: rect.midX, y: rect.midY)
        let angles = RingWedgeGeometry.angles(index: index, count: count, gapDegrees: gapDegrees)
        let start = angles.start
        let end = angles.end
        var path = Path()
        let steps = max(24, Int(end - start))
        path.addLines((0...steps).map { step in
            let part = CGFloat(step) / CGFloat(steps)
            let angle = (start + (end - start) * part) * .pi / 180
            let radius = outerRadius + bulge * sin(part * .pi)
            return CGPoint(x: centre.x + cos(angle) * radius, y: centre.y + sin(angle) * radius)
        })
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

    var animatableData: CGFloat {
        get { swell }
        set { swell = newValue }
    }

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

    var animatableData: CGFloat {
        get { swell }
        set { swell = newValue }
    }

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

/// Moves a slice outwards and stretches it the same way, like jelly.
private struct JellyStretch: ViewModifier {
    let index: Int
    let count: Int
    let amount: CGFloat
    var deforms = true

    func body(content: Content) -> some View {
        let angle = CGFloat(index) / CGFloat(max(count, 1)) * 2 * .pi
        let across = sin(angle) * sin(angle), along = cos(angle) * cos(angle)
        content
            .scaleEffect(
                x: deforms ? 1 + amount * (0.26 * across - 0.12 * along) : 1 + amount * 0.12,
                y: deforms ? 1 + amount * (0.26 * along - 0.12 * across) : 1 + amount * 0.12
            )
            .offset(x: sin(angle) * 20 * amount, y: -cos(angle) * 20 * amount)
    }
}

struct RingOverlayView: View {
    static let diameter: CGFloat = 440
    static let centre = CGPoint(x: diameter / 2, y: diameter / 2)
    static let hitOuterRadius: CGFloat = 205
    /// The round middle as drawn. The liquid style leaves a wide empty band around it.
    static let centreRadius: CGFloat = 61

    /// Room around the ring for a slice that is pulled out.
    static let margin: CGFloat = 80

    static func scale(isSmall: Bool) -> CGFloat { isSmall ? 0.68 : 1 }

    /// A place in the view as a place in the full-size ring, which is what every radius here is for.
    static func ringPoint(_ point: CGPoint, scale: CGFloat) -> CGPoint {
        CGPoint(x: centre.x + (point.x - centre.x) / scale, y: centre.y + (point.y - centre.y) / scale)
    }

    static func hitInnerRadius(for style: RingStyle) -> CGFloat {
        style == .liquid ? 118 : 63
    }

    let state: RingVisualState
    let style: RingStyle
    let material: RingMaterial
    let accent: Color
    let showsLabels: Bool
    let presented: Bool
    var isSmall = false

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// Icons and the text in the middle shrink less than the ring, so they stay easy to read.
    private var glyphs: CGFloat { isSmall ? 1.2 : 1 }

    /// Changes when a second level or another page takes the ring over.
    private var level: String { "\(state.levelTitle ?? "").\(state.pageIndex)" }

    private var highlightIndex: Int? {
        state.slices.firstIndex { $0.id == state.highlightedID }
    }

    private var highlightAngle: CGFloat? {
        guard let highlightIndex, !state.slices.isEmpty else { return nil }
        return CGFloat(highlightIndex) / CGFloat(state.slices.count) * 2 * .pi
    }

    private func stretch(_ slice: RingVisualSlice) -> CGFloat {
        if state.chosenID == slice.id { return 1 }
        return slice.id == state.highlightedID ? state.pull : 0
    }

    /// The other slices give way to the chosen one.
    private func presence(_ slice: RingVisualSlice) -> Double {
        state.chosenID == nil || state.chosenID == slice.id ? 1 : 0
    }

    private func jelly(_ index: Int, _ slice: RingVisualSlice, deforms: Bool = true) -> JellyStretch {
        JellyStretch(index: index, count: state.slices.count, amount: reduceMotion ? 0 : stretch(slice), deforms: deforms)
    }

    /// The accent fills a slice as it is pulled out.
    private func accentFill(_ slice: RingVisualSlice, resting: Double) -> Color {
        guard slice.id == state.highlightedID || slice.id == state.chosenID else { return accent.opacity(0) }
        return accent.opacity(resting + (0.92 - resting) * stretch(slice))
    }

    private func sliceText(_ slice: RingVisualSlice, resting: Color) -> Color {
        stretch(slice) > 0.6 ? accent.readableText : resting
    }

    private var fillStyle: AnyShapeStyle { material.fill }
    private var darkeningOpacity: Double { material.darkening }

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
        .scaleEffect(Self.scale(isSmall: isSmall))
        .allowsHitTesting(false)
        .animation(reduceMotion ? nil : .spring(response: 0.26, dampingFraction: 0.5), value: state.chosenID)
        .animation(reduceMotion ? nil : .spring(response: 0.2, dampingFraction: 0.62), value: state.pull)
        .scaleEffect(presented || state.chosenID != nil ? 1 : 0.82)
        .opacity(presented ? 1 : 0)
        .blur(radius: presented || state.chosenID != nil || reduceMotion ? 0 : 8)
        .animation(closing, value: presented)
        .animation(reduceMotion ? nil : .spring(response: 0.3, dampingFraction: 0.8), value: level)
        .animation(reduceMotion ? nil : .spring(response: 0.22, dampingFraction: 0.82), value: state.highlightedID)
    }

    /// A chosen slice shows for a moment before it fades.
    private var closing: Animation? {
        if reduceMotion { return nil }
        return state.chosenID == nil
            ? .spring(response: 0.32, dampingFraction: 0.76)
            : .easeIn(duration: 0.14).delay(RingPanel.chosenDuration - 0.16)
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
        let shape = RingWedgeShape(index: index, count: state.slices.count, innerRadius: 72, outerRadius: 190, bulge: reduceMotion ? 0 : 34 * stretch(slice))
        let highlighted = slice.id == state.highlightedID
        return ZStack {
            shape.fill(fillStyle)
            shape.fill(.black.opacity(darkeningOpacity))
            shape.fill(accentFill(slice, resting: material == .solid ? 0.24 : 0.30))
            shape.stroke(highlighted ? accent.opacity(0.9) : .white.opacity(0.12), lineWidth: highlighted ? 1.2 : 0.55)
        }
        .compositingGroup()
        .shadow(color: .black.opacity(0.20), radius: 18, y: 10)
        .opacity(presence(slice))
    }

    private var solarRing: some View {
        ZStack {
            Circle()
                .strokeBorder(fillStyle, lineWidth: 16)
                .overlay(Circle().strokeBorder(.black.opacity(darkeningOpacity), lineWidth: 16))
                .overlay(Circle().strokeBorder(.white.opacity(0.10), lineWidth: 0.6))
                .frame(width: 268, height: 268)
                .shadow(color: .black.opacity(0.22), radius: 20, y: 10)
                .opacity(state.chosenID == nil ? 1 : 0)
            Circle()
                .stroke(accent.opacity(state.chosenID == nil ? 0.22 : 0), lineWidth: 1)
                .frame(width: 270, height: 270)
            ForEach(Array(state.slices.enumerated()), id: \.element.id) { index, slice in
                let highlighted = slice.id == state.highlightedID
                let size = min(62, max(48, 390 / CGFloat(max(state.slices.count, 1))))
                Circle()
                    .fill(fillStyle)
                    .overlay(Circle().fill(.black.opacity(darkeningOpacity)))
                    .overlay(Circle().strokeBorder(highlighted ? accent : .white.opacity(0.13), lineWidth: highlighted ? 1.4 : 0.6))
                    .overlay(Circle().fill(accentFill(slice, resting: 0.25)))
                    .frame(width: size, height: size)
                    .shadow(color: highlighted ? accent.opacity(0.42) : .black.opacity(0.24), radius: highlighted ? 14 : 9, y: highlighted ? 0 : 5)
                    .scaleEffect(highlighted ? 1.10 : 1)
                    .modifier(jelly(index, slice))
                    .opacity(presence(slice))
                    .position(RingGeometry.position(index: index, count: state.slices.count, centre: Self.centre, radius: 134))
            }
            splitSliceContent(iconRadius: 134, labelRadius: 187, width: 64, iconSize: 20)
        }
    }

    private var glassRing: some View {
        ZStack {
            Circle()
                .strokeBorder(.white.opacity(state.chosenID == nil ? 0.07 : 0), lineWidth: 1)
                .frame(width: 300, height: 300)
            ForEach(Array(state.slices.enumerated()), id: \.element.id) { index, slice in
                let highlighted = slice.id == state.highlightedID
                let chord = 2 * 138 * sin(.pi / CGFloat(max(state.slices.count, 1)))
                let tileWidth = min(78, max(56, chord - 12))
                RoundedRectangle(cornerRadius: 17, style: .continuous)
                    .fill(fillStyle)
                    .overlay(RoundedRectangle(cornerRadius: 17, style: .continuous).fill(.black.opacity(darkeningOpacity)))
                    .overlay(RoundedRectangle(cornerRadius: 17, style: .continuous).strokeBorder(highlighted ? accent : .white.opacity(0.14), lineWidth: highlighted ? 1.5 : 0.6))
                    .overlay(RoundedRectangle(cornerRadius: 17, style: .continuous).fill(accentFill(slice, resting: 0.22)))
                    .frame(width: tileWidth, height: 58)
                    .shadow(color: highlighted ? accent.opacity(0.34) : .black.opacity(0.24), radius: highlighted ? 15 : 10, y: highlighted ? 0 : 6)
                    .scaleEffect(highlighted ? 1.08 : 1)
                    .modifier(jelly(index, slice))
                    .opacity(presence(slice))
                    .position(RingGeometry.position(index: index, count: state.slices.count, centre: Self.centre, radius: 138))
            }
            let chord = 2 * 138 * sin(.pi / CGFloat(max(state.slices.count, 1)))
            let tileWidth = min(78, max(56, chord - 12))
            sliceContent(radius: 138, width: showsLabels ? tileWidth - 8 : 46, iconSize: 19)
        }
    }

    private var liquidRing: some View {
        let swell = 18 + 34 * (reduceMotion ? 0 : highlightIndex.map { stretch(state.slices[$0]) } ?? 0)
        let rim = LiquidRimShape(highlightAngle: highlightAngle, innerRadius: 118, outerRadius: 184, swell: swell)
        return ZStack {
            rim
                .fill(fillStyle)
                .overlay(rim.fill(.black.opacity(darkeningOpacity)))
                .overlay(rim.stroke(.white.opacity(0.14), lineWidth: 0.7))
                .shadow(color: .black.opacity(0.26), radius: 16, y: 8)
                .opacity(state.chosenID == nil ? 1 : 0)
            if let highlightIndex {
                let sector = LiquidSectorShape(index: highlightIndex, count: state.slices.count, innerRadius: 118, outerRadius: 184, swell: swell)
                sector.fill(accentFill(state.slices[highlightIndex], resting: 0.22))
                sector.stroke(accent.opacity(0.30), lineWidth: 0.8)
            }
            ForEach(Array(state.slices.enumerated()), id: \.element.id) { index, slice in
                let angle = CGFloat(index) / CGFloat(max(state.slices.count, 1)) * 2 * .pi
                let boundary = angle + .pi / CGFloat(max(state.slices.count, 1))
                RingRadialSeparatorShape(angle: boundary, innerRadius: 123, outerRadius: 179)
                    .stroke(.white.opacity(state.chosenID == nil ? 0.09 : 0), lineWidth: 0.55)
            }
            sliceContent(radius: 151, width: showsLabels ? 60 : 46, iconSize: 20)
        }
    }

    private var monoRing: some View {
        ZStack {
            Circle()
                .stroke(.white.opacity(material == .solid ? 0.08 : 0.045), lineWidth: material == .solid ? 1.2 : 0.8)
                .frame(width: 278, height: 278)
                .opacity(state.chosenID == nil ? 1 : 0)
            ForEach(Array(state.slices.enumerated()), id: \.element.id) { index, slice in
                if slice.id == state.highlightedID {
                    Circle()
                        .stroke(accent.opacity(0.78), lineWidth: 1.4)
                        .background(Circle().fill(accentFill(slice, resting: 0)))
                        .frame(width: 48, height: 48)
                        .shadow(color: accent.opacity(0.52), radius: 10)
                        .modifier(jelly(index, slice))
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
                    .modifier(jelly(index, slice, deforms: false))
                    .opacity(presence(slice))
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
                        .modifier(jelly(index, slice, deforms: false))
                        .opacity(presence(slice))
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
                        .foregroundStyle(sliceText(slice, resting: .white.opacity(highlighted ? 1 : 0.78)))
                        .multilineTextAlignment(.center)
                        .lineLimit(2)
                        .minimumScaleFactor(0.76)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(width: width)
            .modifier(jelly(index, slice, deforms: false))
            .opacity(presence(slice))
            .position(RingGeometry.position(index: index, count: state.slices.count, centre: Self.centre, radius: radius))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(slice.title)
            .accessibilityHint(slice.hasChildren ? "Opens a second level" : "Drop or click to run")
        }
    }

    private func icon(for slice: RingVisualSlice, size: CGFloat, highlighted: Bool, monochrome: Bool) -> some View {
        let size = size * glyphs
        return ZStack(alignment: .bottomTrailing) {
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
            .foregroundStyle(sliceText(slice, resting: highlighted ? accent : .white.opacity(monochrome ? 0.92 : 0.86)))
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
                        .font(.system(size: 13 * glyphs, weight: .semibold))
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
                                    .font(.system(size: 9 * glyphs, weight: .medium))
                                    .foregroundStyle(accent.opacity(0.95))
                                    .textCase(.uppercase)
                                    .tracking(0.5)
                                    .lineLimit(1)
                            }
                            Text(state.centreTitle)
                                .font(.system(size: 14 * glyphs, weight: .semibold))
                                .foregroundStyle(.white.opacity(0.94))
                                .multilineTextAlignment(.center)
                                .lineLimit(state.levelTitle == nil ? 3 : 2)
                                .minimumScaleFactor(0.72)
                                .fixedSize(horizontal: false, vertical: true)
                                .padding(.horizontal, isSmall ? 9 : 15)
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
            .font(.system(size: 10.5 * glyphs, weight: .semibold))
            .foregroundStyle(.white.opacity(state.backHighlighted ? 1 : 0.72))
    }

    @ViewBuilder private var pageIndicator: some View {
        if state.pageCount > 1 {
            HStack(spacing: 11) {
                Image(systemName: "chevron.left")
                Text("\(state.pageIndex + 1) of \(state.pageCount)")
                    .font(.system(size: 10 * glyphs, weight: .semibold).monospacedDigit())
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
