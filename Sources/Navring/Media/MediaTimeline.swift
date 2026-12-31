import Accelerate
import AVFoundation
import AVKit
import AppKit
import SwiftUI

private struct TimelineSendableBox<T>: @unchecked Sendable {
    let value: T
    init(_ value: T) { self.value = value }
}

enum TimelineKind {
    case filmstrip, waveform
}

@MainActor final class MediaTimelineModel: ObservableObject {
    @Published var duration: Double
    @Published var start: Double
    @Published var end: Double
    @Published var cuts: [Double]
    @Published var playhead: Double
    @Published var thumbnails: [NSImage]
    @Published var waveform: [CGFloat]
    /// One frame sharp enough to crop on.
    @Published var poster: NSImage?
    @Published var displaySize: CGSize
    @Published var isPlaying = false
    /// Nothing can be exported before the file was read: until then the numbers here are placeholders.
    @Published private(set) var isReady: Bool
    @Published private(set) var problem: String?

    let url: URL?
    let kind: TimelineKind
    private var player: AVPlayer?
    var previewPlayer: AVPlayer? { player }
    private var timeObserver: Any?
    private var isSeeking = false
    /// The selection the file opened with
    private var opened: ClosedRange<Double>?
    var hasEdits: Bool { opened.map { !cuts.isEmpty || start != $0.lowerBound || end != $0.upperBound } ?? false }

    init(url: URL?, kind: TimelineKind, duration: Double = 8, thumbnails: [NSImage] = [], waveform: [CGFloat] = [], displaySize: CGSize = CGSize(width: 640, height: 360)) {
        self.url = url
        self.kind = kind
        isReady = url == nil
        self.duration = duration
        let initialStart = min(0.8, duration * 0.15)
        self.start = initialStart
        self.end = max(initialStart + 0.2, duration * 0.82)
        self.cuts = [duration * 0.42, duration * 0.66].filter { $0 < duration }
        self.playhead = initialStart
        self.thumbnails = thumbnails
        self.waveform = waveform
        self.displaySize = displaySize
    }

    // AVPlayer asks for this before the observer goes away
    deinit { if let timeObserver { player?.removeTimeObserver(timeObserver) } }

    static func demo(kind: TimelineKind) -> MediaTimelineModel {
        let images: [NSImage] = stride(from: 0.0, through: 1.0, by: 0.125).map { fraction in
            let image = NSImage(size: CGSize(width: 128, height: 72))
            image.lockFocus()
            NSColor(hue: 0.56 + fraction * 0.16, saturation: 0.58, brightness: 0.5 + fraction * 0.3, alpha: 1).setFill()
            NSRect(x: 0, y: 0, width: 128, height: 72).fill()
            NSColor.white.withAlphaComponent(0.9).setFill()
            NSRect(x: 18 + fraction * 64, y: 18, width: 18, height: 36).fill()
            image.unlockFocus()
            return image
        }
        var wave: [CGFloat] = []
        for index in 0..<180 {
            let first = abs(sin(Double(index) * 0.13)) * 0.5
            let second = abs(sin(Double(index) * 0.031)) * 0.22
            wave.append(CGFloat(0.22 + first + second))
        }
        return MediaTimelineModel(url: nil, kind: kind, duration: 8, thumbnails: images, waveform: wave)
    }

    /// `longest` limits the starting selection, for outputs that get huge fast.
    func load(longest: Double = .infinity) {
        guard let url else { return }
        Task { [weak self] in
            guard let self else { return }
            do {
                let probe = try await MediaProbe.firstReadable(of: [url])
                if kind == .filmstrip, !probe.hasVideo { throw MediaError.noVideoTrack }
                if kind == .waveform, !probe.hasAudio { throw MediaError.noAudioTrack }
                duration = max(0.1, probe.duration)
                start = 0
                end = min(duration, longest)
                cuts = []
                opened = start...end
                playhead = 0
                displaySize = probe.displaySize
                problem = nil
                isReady = true
                preparePlayer()
                if kind == .filmstrip {
                    let picture = await Task.detached(priority: .userInitiated) { TimelineSendableBox(Self.makePoster(url: url, duration: probe.duration)) }.value
                    poster = picture.value
                    let boxed = await Task.detached(priority: .userInitiated) {
                        TimelineSendableBox(Self.makeThumbnails(url: url, duration: probe.duration))
                    }.value
                    thumbnails = boxed.value
                } else {
                    let boxed = await Task.detached(priority: .userInitiated) {
                        TimelineSendableBox(Self.makeWaveform(url: url))
                    }.value
                    waveform = boxed.value
                }
            } catch {
                problem = "This file could not be read. \(error.localizedDescription)"
            }
        }
    }

    private func preparePlayer() {
        guard player == nil, let url else { return }
        let player = AVPlayer(url: url)
        self.player = player
        timeObserver = player.addPeriodicTimeObserver(forInterval: CMTime(seconds: 0.05, preferredTimescale: 600), queue: .main) { [weak self] time in
            Task { @MainActor [weak self] in
                // A time from before a seek would throw the playhead back.
                guard let self, isPlaying, !isSeeking else { return }
                playhead = min(max(0, time.seconds), duration)
                if playhead >= end || self.player?.timeControlStatus == .paused { pausePlayback() }
            }
        }
    }

    func togglePlayback() {
        if isPlaying {
            player?.pause()
            isPlaying = false
            return
        }
        guard url != nil else { return }
        preparePlayer()
        if playhead < start || playhead >= end { seek(to: start) }
        player?.play()
        isPlaying = true
    }

    func pausePlayback() {
        player?.pause()
        isPlaying = false
    }

    func seek(to seconds: Double) {
        playhead = min(max(0, seconds), duration)
        showPlayhead()
    }

    /// One seek at a time. A drag asks for more than the player can do, and each new seek would cancel the last.
    private func showPlayhead() {
        guard let player, !isSeeking else { return }
        isSeeking = true
        let goal = playhead
        player.seek(to: CMTime(seconds: goal, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                isSeeking = false
                if playhead != goal { showPlayhead() }
            }
        }
    }

    func clampRange() {
        start = start.isFinite ? min(max(0, start), duration) : 0
        end = end.isFinite ? min(max(0, end), duration) : duration
        if end < start + 0.1 { end = min(duration, start + 0.1) }
        if end <= start { start = max(0, end - 0.1) }
        cuts = MediaOperations.splitCuts(duration: duration, cuts: cuts)
    }

    /// The selection as it can be exported, whatever was typed into the fields.
    func exportRange() -> ClosedRange<Double> {
        clampRange()
        return start...max(start, end)
    }

    func moveStart(to seconds: Double) {
        start = min(max(0, seconds), max(0, end - 0.1))
        seek(to: start)
    }

    func moveEnd(to seconds: Double) {
        end = min(duration, max(seconds, start + 0.1))
        seek(to: end)
    }

    /// Where a cut would go now. Nil when it would leave a piece that is too short.
    var nextCut: Double? {
        let minimum = MediaOperations.minimumPieceLength
        let cut = min(max(minimum, playhead), max(minimum, duration - minimum))
        guard cut >= minimum, cut <= duration - minimum else { return nil }
        return cuts.contains { abs($0 - cut) < minimum - MediaOperations.pieceTolerance } ? nil : cut
    }

    func addCut() {
        guard let nextCut else { return }
        cuts.append(nextCut)
        cuts.sort()
    }

    func moveCut(at index: Int, to seconds: Double) {
        guard seconds.isFinite, cuts.indices.contains(index) else { return }
        let minimum = MediaOperations.minimumPieceLength
        let lower = index > 0 ? cuts[index - 1] + minimum : minimum
        let upper = index + 1 < cuts.count ? cuts[index + 1] - minimum : duration - minimum
        guard lower <= upper else { return }
        cuts[index] = min(max(lower, seconds), upper)
        seek(to: cuts[index])
    }

    func removeNearestCut() {
        guard let nearest = cuts.enumerated().min(by: { abs($0.element - playhead) < abs($1.element - playhead) })?.offset else { return }
        cuts.remove(at: nearest)
    }

    private nonisolated static func makePoster(url: URL, duration: Double) -> NSImage? {
        let generator = AVAssetImageGenerator(asset: AVURLAsset(url: url))
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 1600, height: 1600)
        // Not the first frame: that one is often black.
        guard let image = try? generator.copyCGImage(at: CMTime(seconds: duration * 0.1, preferredTimescale: 600), actualTime: nil) else { return nil }
        return NSImage(cgImage: image, size: NSSize(width: image.width, height: image.height))
    }

    private nonisolated static func makeThumbnails(url: URL, duration: Double) -> [NSImage] {
        let asset = AVURLAsset(url: url)
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 160, height: 100)
        generator.requestedTimeToleranceBefore = CMTime(seconds: 0.08, preferredTimescale: 600)
        generator.requestedTimeToleranceAfter = CMTime(seconds: 0.08, preferredTimescale: 600)
        let count = 10
        var images: [NSImage] = []
        for index in 0..<count {
            let seconds = duration * Double(index) / Double(max(1, count - 1))
            guard let cgImage = try? generator.copyCGImage(at: CMTime(seconds: seconds, preferredTimescale: 600), actualTime: nil) else { continue }
            images.append(NSImage(cgImage: cgImage, size: NSSize(width: cgImage.width, height: cgImage.height)))
        }
        return images
    }

    private nonisolated static func makeWaveform(url: URL) -> [CGFloat] {
        guard let file = try? AVAudioFile(forReading: url, commonFormat: .pcmFormatFloat32, interleaved: false) else { return [] }
        let buckets = 240
        var values = [Float](repeating: 0, count: buckets)
        let capacity: AVAudioFrameCount = 16_384
        guard let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: capacity) else { return [] }
        var framePosition: AVAudioFramePosition = 0
        let length = max(1, Int(file.length))
        while file.framePosition < file.length {
            do { try file.read(into: buffer, frameCount: capacity) } catch { break }
            if buffer.frameLength == 0 { break }
            let frames = Int(buffer.frameLength)
            for channelIndex in 0..<Int(buffer.format.channelCount) {
                if let data = buffer.floatChannelData?[channelIndex] {
                    var start = 0
                    while start < frames {
                        let bucket = min(buckets - 1, (Int(framePosition) + start) * buckets / length)
                        // Where the next bucket begins, rounded up
                        let next = bucket == buckets - 1 ? frames : min(frames, ((bucket + 1) * length + buckets - 1) / buckets - Int(framePosition))
                        values[bucket] = max(values[bucket], vDSP.maximumMagnitude(UnsafeBufferPointer(start: data + start, count: next - start)))
                        start = next
                    }
                }
            }
            framePosition = file.framePosition
        }
        let peak = max(0.001, values.max() ?? 1)
        return values.map { CGFloat(max(0.035, $0 / peak)) }
    }
}

struct MediaPlayerPreview: NSViewRepresentable {
    let player: AVPlayer

    func makeNSView(context: Context) -> AVPlayerView {
        let view = AVPlayerView()
        view.controlsStyle = .none
        view.videoGravity = .resizeAspect
        view.player = player
        return view
    }

    func updateNSView(_ nsView: AVPlayerView, context: Context) {
        nsView.player = player
    }
}

struct MediaTimelineView: View {
    @ObservedObject var model: MediaTimelineModel
    var showCuts = false
    @State private var handleDragStart: Double?
    @State private var draggingStart = false
    @FocusState private var stripFocused: Bool
    @State private var cutDragStart: Double?
    private static let grip: CGFloat = 14
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 8) {
            if let problem = model.problem {
                Label(problem, systemImage: "exclamationmark.triangle.fill").hint(.orange)
            }
            if model.kind == .filmstrip { preview }
            GeometryReader { geometry in
                let gutter = showCuts ? 0 : Self.grip
                let width = max(1, geometry.size.width - gutter * 2)
                ZStack(alignment: .leading) {
                    track(width: width)
                    if showCuts {
                        ForEach(Array(model.cuts.enumerated()), id: \.offset) { _, cut in
                            Rectangle().fill(Color.orange).frame(width: 2).offset(x: x(for: cut, width: width) - 1).allowsHitTesting(false)
                        }
                        // Under the round handles, so a cut that was just made can still be moved
                        playhead(width: width)
                        ForEach(Array(model.cuts.enumerated()), id: \.offset) { index, cut in
                            cutHandle(at: x(for: cut, width: width), width: width, index: index)
                        }
                    } else {
                        dimmed(start: 0, end: x(for: model.start, width: width))
                        dimmed(start: x(for: model.end, width: width), end: width)
                    }
                    if !showCuts {
                        playhead(width: width)
                        selectionFrame(width: width)
                        handle(isStart: true, width: width)
                        handle(isStart: false, width: width)
                    }
                }
                .frame(width: width)
                .padding(.horizontal, gutter)
                .background(Color(white: 0.12))
                // Around the gutters too: the handles are in them at both ends.
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 0).onChanged { value in
                    stripFocused = true
                    model.pausePlayback()
                    model.seek(to: Double((value.location.x - gutter) / width) * model.duration)
                })
                .focusable()
                .focused($stripFocused)
                .focusEffectDisabled()
                .onKeyPress(keys: [.leftArrow, .rightArrow]) { press in
                    let step = press.modifiers.contains(.shift) ? 0.5 : 0.1
                    model.pausePlayback()
                    model.seek(to: model.playhead + (press.key == .leftArrow ? -step : step))
                    return .handled
                }
                .accessibilityElement(children: .contain)
            }
            .frame(minHeight: model.kind == .waveform ? 120 : 88, idealHeight: model.kind == .waveform ? 180 : 88, maxHeight: model.kind == .waveform ? nil : 88)
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))

            HStack(spacing: 8) {
                Button(model.isPlaying ? "Pause" : showCuts ? "Play" : "Play range") { model.togglePlayback() }
                    .keyboardShortcut(.space, modifiers: [])
                    .accessibilityLabel(model.isPlaying ? "Pause playback" : showCuts ? "Play" : "Play selected range")
                Text(showCuts ? model.duration < 60 ? String(format: "%.1f of %.1f s", model.playhead, model.duration) : "\(MediaFormatters.time(model.playhead)) of \(MediaFormatters.time(model.duration))" : "\(selectedLength) selected")
                    .font(.callout.monospacedDigit())
                    .foregroundStyle(.secondary)
                Spacer()
                if showCuts {
                    Button("Add cut") { model.addCut() }
                        .keyboardShortcut("s", modifiers: [])
                        .disabled(model.nextCut == nil)
                    Button("Remove cut") { model.removeNearestCut() }
                        .disabled(model.cuts.isEmpty)
                }
            }
            .buttonStyle(.tool)
            .controlSize(.small)

            if !showCuts {
                FlowRow {
                    exactTimeField("Start", value: $model.start)
                    exactTimeField("End", value: $model.end)
                    Text("Drag handles, or focus one and use arrow keys. Shift moves faster.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .onAppear { model.clampRange() }
        .onDisappear { model.pausePlayback() }
    }

    private var selectedLength: String {
        let seconds = max(0, model.end - model.start)
        return seconds < 60 ? String(format: "%.1f s", seconds) : MediaFormatters.time(seconds)
    }

    private func exactTimeField(_ label: String, value: Binding<Double>) -> some View {
        let value = Binding<Double>(get: { value.wrappedValue }, set: { typed in
            if typed.isFinite { value.wrappedValue = min(max(0, typed), model.duration) }
        })
        return LabeledContent(label) {
            TextField(label, value: value, format: .number.precision(.fractionLength(3)), prompt: Text("seconds"))
                .textFieldStyle(.roundedBorder)
                .frame(width: 92)
                .multilineTextAlignment(.trailing)
                .font(.callout.monospacedDigit())
                .onSubmit { model.clampRange() }
                .accessibilityLabel("\(label) time in seconds")
        }
    }

    private var preview: some View {
        let index = model.thumbnails.isEmpty ? 0 : min(model.thumbnails.count - 1, max(0, Int((model.playhead / max(0.001, model.duration)) * Double(model.thumbnails.count - 1))))
        return ZStack {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color(white: 0.1))
            if let player = model.previewPlayer {
                MediaPlayerPreview(player: player)
                    .padding(1)
            } else if model.thumbnails.indices.contains(index) {
                Image(nsImage: model.thumbnails[index])
                    .resizable()
                    .scaledToFit()
                    .padding(8)
            } else {
                Image(systemName: "film")
                    .font(.system(size: 34))
                    .foregroundStyle(.secondary)
            }
        }
        .frame(minHeight: 150, maxHeight: .infinity)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private func x(for seconds: Double, width: CGFloat) -> CGFloat {
        CGFloat(seconds / max(0.001, model.duration)) * width
    }

    private func track(width: CGFloat) -> some View {
        ZStack(alignment: .leading) {
            if model.kind == .filmstrip {
                HStack(spacing: 0) {
                    ForEach(Array(model.thumbnails.enumerated()), id: \.offset) { _, image in
                        // An overlay, because an upright picture would make the whole strip taller.
                        Color.clear
                            .overlay { Image(nsImage: image).resizable().scaledToFill() }
                            .clipped()
                    }
                }
            } else {
                Canvas { context, size in
                    let count = max(1, model.waveform.count)
                    let step = size.width / CGFloat(count)
                    for (index, value) in model.waveform.enumerated() {
                        let height = max(2, size.height * 0.82 * value)
                        let rect = CGRect(x: CGFloat(index) * step, y: (size.height - height) / 2, width: max(1, step * 0.72), height: height)
                        context.fill(Path(roundedRect: rect, cornerRadius: 1.5), with: .color(Look.shared.accent.opacity(0.8)))
                    }
                }
                .padding(.horizontal, 4)
            }
        }
    }

    private func dimmed(start: CGFloat, end: CGFloat) -> some View {
        Rectangle()
            .fill(Color.black.opacity(0.58))
            .frame(width: max(0, end - start))
            .offset(x: start)
            .allowsHitTesting(false)
    }

    private func playhead(width: CGFloat) -> some View {
        Rectangle()
            .fill(Color.white)
            .frame(width: 2)
            .overlay(alignment: .top) {
                if showCuts {
                    UnevenRoundedRectangle(bottomLeadingRadius: 5, bottomTrailingRadius: 5, style: .continuous)
                        .fill(Color.white)
                        .frame(width: 12, height: stripFocused ? 15 : 11)
                        .animation(reduceMotion ? nil : .snappy(duration: 0.2), value: stripFocused)
                }
            }
            .shadow(color: .black.opacity(0.6), radius: 2)
            .frame(width: 12)
            .offset(x: x(for: model.playhead, width: width) - 6)
            .allowsHitTesting(false)
            .accessibilityElement()
            .accessibilityLabel("Playhead")
            .accessibilityValue("\(MediaFormatters.preciseTime(model.playhead)) seconds")
            .accessibilityAdjustableAction { direction in
                model.seek(to: model.playhead + (direction == .increment ? 0.1 : -0.1))
            }
    }

    /// Joins the handles, so the kept part reads as one piece.
    private func selectionFrame(width: CGFloat) -> some View {
        let start = x(for: model.start, width: width), end = x(for: model.end, width: width)
        return VStack {
            Rectangle().frame(height: 3)
            Spacer(minLength: 0)
            Rectangle().frame(height: 3)
        }
        .foregroundStyle(Look.shared.accent)
        .frame(width: max(0, end - start))
        .offset(x: start)
        .allowsHitTesting(false)
    }

    /// Sits outside the kept part, so it covers none of it and is whole at both ends of the track.
    private func handle(isStart: Bool, width: CGFloat) -> some View {
        let seconds = isStart ? model.start : model.end
        let outer: CGFloat = 8
        let shape = UnevenRoundedRectangle(topLeadingRadius: isStart ? outer : 0, bottomLeadingRadius: isStart ? outer : 0,
                                           bottomTrailingRadius: isStart ? 0 : outer, topTrailingRadius: isStart ? 0 : outer, style: .continuous)
        let held = handleDragStart != nil && draggingStart == isStart
        return shape
            .fill(Look.shared.accent)
            .overlay(Capsule().fill(.black.opacity(0.55)).frame(width: 2.5, height: held ? 34 : 22))
            .animation(reduceMotion ? nil : .snappy(duration: 0.2), value: held)
            .frame(width: Self.grip)
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle().inset(by: -5))
            .hoverCursor(.resizeLeftRight)
            .handleFocus(shape)
            .offset(x: x(for: seconds, width: width) - (isStart ? Self.grip : 0))
            .gesture(DragGesture(minimumDistance: 0).onChanged { value in
                let initial = handleDragStart ?? seconds
                handleDragStart = initial
                draggingStart = isStart
                let initialX = x(for: initial, width: width)
                let seconds = Double((initialX + value.translation.width) / width) * model.duration
                model.pausePlayback()
                if isStart { model.moveStart(to: seconds) } else { model.moveEnd(to: seconds) }
            }.onEnded { _ in
                handleDragStart = nil
            })
            .onKeyPress(keys: [.leftArrow, .rightArrow]) { press in
                let step = press.modifiers.contains(.shift) ? 0.5 : 0.1
                let delta = press.key == .leftArrow ? -step : step
                if isStart { model.moveStart(to: model.start + delta) } else { model.moveEnd(to: model.end + delta) }
                return .handled
            }
            .accessibilityElement()
            .accessibilityLabel(isStart ? "Start handle" : "End handle")
            .accessibilityValue("\(MediaFormatters.preciseTime(seconds)) seconds")
            .accessibilityHint("Use Left and Right Arrow to move. Hold Shift for bigger steps.")
            .accessibilityAdjustableAction { direction in
                let delta = direction == .increment ? 0.1 : -0.1
                if isStart { model.moveStart(to: model.start + delta) } else { model.moveEnd(to: model.end + delta) }
            }
    }

    private func cutHandle(at position: CGFloat, width: CGFloat, index: Int) -> some View {
        Circle()
            .fill(Color.orange)
            .overlay(Circle().stroke(.white.opacity(0.85), lineWidth: 1))
            .frame(width: 14, height: 14)
            .contentShape(Circle().inset(by: -5))
            .hoverCursor(.resizeLeftRight)
            .handleFocus(Circle())
            .offset(x: position - 7)
            .gesture(DragGesture(minimumDistance: 0).onChanged { value in
                let initial = cutDragStart ?? model.cuts[index]
                cutDragStart = initial
                model.pausePlayback()
                let initialX = x(for: initial, width: width)
                let seconds = Double((initialX + value.translation.width) / width) * model.duration
                model.moveCut(at: index, to: seconds)
            }.onEnded { _ in
                model.cuts.sort()
                cutDragStart = nil
            })
            .onKeyPress(keys: [.leftArrow, .rightArrow]) { press in
                let step = press.modifiers.contains(.shift) ? 0.5 : 0.1
                let delta = press.key == .leftArrow ? -step : step
                model.moveCut(at: index, to: model.cuts[index] + delta)
                return .handled
            }
            .accessibilityElement()
            .accessibilityLabel("Cut \(index + 1)")
            .accessibilityValue("\(MediaFormatters.preciseTime(model.cuts[index])) seconds")
            .accessibilityHint("Use Left and Right Arrow to move. Hold Shift for bigger steps.")
            .accessibilityAdjustableAction { direction in
                let delta = direction == .increment ? 0.1 : -0.1
                model.moveCut(at: index, to: model.cuts[index] + delta)
            }
    }
}
