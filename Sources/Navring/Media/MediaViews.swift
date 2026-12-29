import AVFoundation
import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct MediaSheetHeader: View {
    let title: String
    let subtitle: String
    let symbol: String

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: symbol)
                .font(.title2.weight(.semibold))
                .foregroundStyle(.white)
                .frame(width: 40, height: 40)
                .background(Color.accentColor.gradient, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.title3.weight(.semibold))
                Text(subtitle).font(.callout).foregroundStyle(.secondary)
            }
            Spacer()
        }
        .padding(.horizontal, 20)
        .padding(.top, 4)
        .padding(.bottom, 16)
    }
}

struct MediaCutoutShape: Shape {
    var rect: CGRect

    func path(in bounds: CGRect) -> Path {
        var path = Path(bounds)
        path.addRect(rect)
        return path
    }
}

struct MediaFact: View {
    let label: String
    let value: String

    var body: some View {
        VStack(spacing: 4) {
            Text(value)
                .font(.callout.weight(.semibold))
                .monospacedDigit()
                .lineLimit(1)
            Text(label)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 12)
        .background(.white.opacity(0.055), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(.white.opacity(0.08)))
    }
}

struct MediaTrimSplitView: View {
    enum Mode {
        case trim, split
        var title: String { self == .trim ? "Trim" : "Split" }
    }

    let source: URL
    let mode: Mode
    let isAudio: Bool
    @StateObject private var model: MediaTimelineModel
    @Environment(\.closeTool) private var close

    init(source: URL, mode: Mode, isAudio: Bool, demoModel: MediaTimelineModel? = nil) {
        self.source = source
        self.mode = mode
        self.isAudio = isAudio
        _model = StateObject(wrappedValue: demoModel ?? MediaTimelineModel(url: source, kind: isAudio ? .waveform : .filmstrip))
    }

    var body: some View {
        ToolLayout {
            VStack(spacing: 0) {
                MediaSheetHeader(title: "\(mode.title) \(isAudio ? "sound" : "video")", subtitle: source.lastPathComponent, symbol: isAudio ? "waveform" : "film")
                MediaTimelineView(model: model, showCuts: mode == .split)
                    .padding(.horizontal, 20)
                    .padding(.bottom, 20)
                Spacer(minLength: 0)
            }
        } controls: {
            if mode == .split {
                Label(model.cuts.isEmpty ? "Click the strip to move the playhead, then add a cut." : "Cuts make \(model.cuts.count + 1) parts. Click the strip to move the playhead, then add a cut.", systemImage: "scissors")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            } else {
                Label("Only the highlighted range is saved. The original stays untouched.", systemImage: "checkmark.shield")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
        } actions: {
            Button("Cancel", role: .cancel) { close() }
                .keyboardShortcut(.cancelAction)
            Button(mode == .trim ? "Save trimmed copy" : "Save parts") { run() }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
                .disabled(!model.isReady || mode == .split && model.cuts.isEmpty)
        }
        .task { model.load() }
        .onExitCommand { close() }
    }

    private func run() {
        model.pausePlayback()
        let range = model.exportRange()
        let cuts = model.cuts
        if isAudio {
            if mode == .trim {
                Jobs.run("Trimming sound") { progress in
                    let output = try await MediaOperations.trimAudio(source, range: range, progress: progress)
                    return JobResult(message: "Saved trimmed sound", urls: [output])
                }
            } else {
                Jobs.run("Splitting sound") { progress in
                    let outputs = try await MediaOperations.splitAudio(source, cuts: cuts, progress: progress)
                    return JobResult(message: "Saved \(outputs.count) sound parts", urls: outputs)
                }
            }
        } else {
            if mode == .trim {
                Jobs.run("Trimming video") { progress in
                    let output = try await MediaOperations.trimVideo(source, range: range, progress: progress)
                    return JobResult(message: "Saved trimmed video", urls: [output])
                }
            } else {
                Jobs.run("Splitting video") { progress in
                    let outputs = try await MediaOperations.splitVideo(source, cuts: cuts, progress: progress)
                    return JobResult(message: "Saved \(outputs.count) video parts", urls: outputs)
                }
            }
        }
        close()
    }
}

struct MediaGIFView: View {
    let source: URL
    @StateObject private var model: MediaTimelineModel
    @State private var maxDimension = 480.0
    @State private var framesPerSecond = 12.0
    @State private var loopsForever = true
    @Environment(\.closeTool) private var close

    init(source: URL, demoModel: MediaTimelineModel? = nil) {
        self.source = source
        _model = StateObject(wrappedValue: demoModel ?? MediaTimelineModel(url: source, kind: .filmstrip))
    }

    var body: some View {
        ToolLayout {
            VStack(spacing: 0) {
                MediaSheetHeader(title: "Make a GIF", subtitle: source.lastPathComponent, symbol: "photo.stack")
                MediaTimelineView(model: model)
                    .padding(.horizontal, 20)
                    .padding(.bottom, 16)
                Spacer(minLength: 0)
            }
        } controls: {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 16) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Size").font(.callout.weight(.medium))
                        Picker("Size", selection: $maxDimension) {
                            Text("320 px").tag(320.0)
                            Text("480 px").tag(480.0)
                            Text("640 px").tag(640.0)
                            Text("800 px").tag(800.0)
                        }
                        .labelsHidden()
                        .pickerStyle(.segmented)
                        .frame(width: 300)
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Frame rate: \(Int(framesPerSecond)) fps").font(.callout.weight(.medium))
                        Slider(value: $framesPerSecond, in: 5...24, step: 1) {
                            Text("Frame rate")
                        }
                        .labelsHidden()
                        .frame(width: 190)
                        .accessibilityLabel("GIF frame rate")
                    }
                    Toggle("Loop forever", isOn: $loopsForever)
                        .toggleStyle(.checkbox)
                }
                Text("The GIF keeps the video's orientation and length.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        } actions: {
            Button("Cancel", role: .cancel) { close() }.keyboardShortcut(.cancelAction)
            Button("Save GIF") {
                let options = GIFOptions(range: model.exportRange(), maxDimension: Int(maxDimension), framesPerSecond: Int(framesPerSecond), loopsForever: loopsForever)
                Jobs.run("Making GIF") { progress in
                    let output = try await MediaOperations.convertVideo(source, format: .gif, gifOptions: options, progress: progress)
                    return JobResult(message: "Saved GIF", urls: [output])
                }
                close()
            }
            .buttonStyle(.borderedProminent)
            .keyboardShortcut(.defaultAction)
            .disabled(!model.isReady)
        }
        .task { model.load(longest: 10) }
        .onExitCommand { close() }
    }
}

struct MediaSpeedView: View {
    let sources: [URL]
    let isAudio: Bool
    @State private var speed = 1.5
    @State private var duration = 0.0
    @State private var problem: String?
    @Environment(\.closeTool) private var close

    init(sources: [URL], isAudio: Bool, demoDuration: Double? = nil) {
        self.sources = sources
        self.isAudio = isAudio
        _duration = State(initialValue: demoDuration ?? 0)
    }

    var body: some View {
        ToolLayout {
            VStack(spacing: 24) {
                MediaSheetHeader(title: "Change speed", subtitle: subtitle, symbol: "gauge.with.dots.needle.50percent")
                VStack(spacing: 8) {
                    Text("\(speed, format: .number.precision(.fractionLength(2)))×")
                        .font(.system(size: 44, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                    Text(problem ?? (duration > 0 ? "New duration \(MediaFormatters.time(duration / speed))" : "Pitch is kept in the sound"))
                        .font(.callout)
                        .foregroundStyle(problem == nil ? Color.secondary : .orange)
                }
                Spacer()
            }
        } controls: {
            VStack(alignment: .leading, spacing: 12) {
                Slider(value: $speed, in: 0.5...2, step: 0.05) {
                    Text("Speed")
                }
                .accessibilityLabel("Playback speed")
                HStack(spacing: 8) {
                    ForEach([0.5, 1.25, 1.5, 2.0], id: \.self) { value in
                        Button("\(value, format: .number.precision(.fractionLength(2)))×") { speed = value }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                    }
                }
            }
        } actions: {
            Button("Cancel", role: .cancel) { close() }.keyboardShortcut(.cancelAction)
            Button("Save copy") {
                let isAudio = isAudio, speed = speed
                MediaModule.batch(sources, title: "Changing speed", noun: "speed copy", plural: "speed copies") { source, progress in
                    isAudio ? try await MediaOperations.speedAudio(source, speed: speed, progress: progress) : try await MediaOperations.speedVideo(source, speed: speed, progress: progress)
                }
                close()
            }
            .buttonStyle(.borderedProminent)
            .keyboardShortcut(.defaultAction)
            .disabled(problem != nil)
        }
        .task {
            guard duration == 0 else { return }
            do { duration = try await MediaProbe.firstReadable(of: sources).duration }
            catch { problem = "This cannot be read. \(error.localizedDescription)" }
        }
        .onExitCommand { close() }
    }

    private var subtitle: String {
        sources.count == 1 ? sources[0].lastPathComponent : "\(sources.count) files"
    }
}

struct MediaCompressView: View {
    let sources: [URL]
    let isAudio: Bool
    @State private var videoPreset = VideoCompressPreset.balanced
    @State private var audioPreset = AudioCompressPreset.balanced
    @State private var targetMB = 8.0
    @State private var resolution = 0.0
    @State private var useHEVC = false
    @State private var probe: MediaProbe?
    @State private var problem: String?
    private let demoProbe: MediaProbe?
    @Environment(\.closeTool) private var close

    init(sources: [URL], isAudio: Bool, demoProbe: MediaProbe? = nil) {
        self.sources = sources
        self.isAudio = isAudio
        self.demoProbe = demoProbe
        _probe = State(initialValue: demoProbe)
    }

    static func targetBytes(forMB megabytes: Double) -> Int? {
        guard megabytes.isFinite, megabytes > 0 else { return nil }
        guard let bytes = Int(exactly: (megabytes * 1_000_000).rounded(.down)), bytes >= 1 else { return nil }
        return bytes
    }

    var body: some View {
        ToolLayout {
            VStack(spacing: 20) {
                MediaSheetHeader(title: "Compress \(isAudio ? "sound" : "video")", subtitle: subtitle, symbol: "arrow.down.right.and.arrow.up.left")
                VStack(spacing: 16) {
                    VStack(spacing: 8) {
                        Text(estimateLine)
                            .font(.title3.weight(.semibold))
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 24)
                        if !warningLine.isEmpty {
                            Label(warningLine, systemImage: "exclamationmark.triangle.fill")
                                .font(.callout)
                                .foregroundStyle(.orange)
                                .multilineTextAlignment(.center)
                                .padding(.horizontal, 24)
                        }
                    }
                    if let probe {
                        HStack(spacing: 12) {
                            MediaFact(label: "Source", value: MediaFormatters.bytes(probe.byteCount))
                            MediaFact(label: "Duration", value: MediaFormatters.time(probe.duration))
                            MediaFact(label: isAudio ? "Sound" : "Picture", value: factDetail(probe))
                        }
                        .padding(.horizontal, 32)
                    }
                }
                Spacer()
            }
        } controls: {
            VStack(alignment: .leading, spacing: 12) {
                if isAudio {
                    Picker("Quality", selection: $audioPreset) {
                        ForEach(AudioCompressPreset.allCases) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.segmented)
                } else {
                    Picker("Quality", selection: $videoPreset) {
                        ForEach(VideoCompressPreset.allCases) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.segmented)
                }
                if isAudio ? audioPreset == .fit : videoPreset == .fit {
                    HStack {
                        Text("Target size")
                        TextField("Target size in MB", value: $targetMB, format: .number.precision(.fractionLength(1)))
                            .textFieldStyle(.roundedBorder)
                            .frame(width: 76)
                            .multilineTextAlignment(.trailing)
                        Text("MB").foregroundStyle(.secondary)
                    }
                }
                if !isAudio {
                    HStack(spacing: 16) {
                        Picker("Resolution", selection: $resolution) {
                            Text("Source").tag(0.0)
                            Text("4K").tag(3840.0)
                            Text("1920").tag(1920.0)
                            Text("1080").tag(1080.0)
                            Text("640").tag(640.0)
                        }
                        .frame(width: 300)
                        Toggle("HEVC", isOn: $useHEVC)
                            .help("Smaller files on Macs that support HEVC")
                    }
                }
            }
        } actions: {
            Button("Cancel", role: .cancel) { close() }.keyboardShortcut(.cancelAction)
            Button(sources.count == 1 ? "Save compressed copy" : "Save compressed copies") { run() }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
                .disabled(!canRun)
        }
        .task { await loadProbe() }
        .onExitCommand { close() }
    }

    private func factDetail(_ probe: MediaProbe) -> String {
        if isAudio {
            return "\(probe.audioChannels) ch · \(Int(probe.audioSampleRate / 1000)) kHz"
        }
        return "\(Int(probe.displaySize.width))×\(Int(probe.displaySize.height))"
    }

    private var subtitle: String {
        sources.count == 1 ? sources[0].lastPathComponent : "\(sources.count) files"
    }

    private var targetBytes: Int? {
        Self.targetBytes(forMB: targetMB)
    }

    private var targetProblem: String {
        guard isAudio ? audioPreset == .fit : videoPreset == .fit else { return "" }
        guard targetBytes == nil else { return "" }
        if !targetMB.isFinite || targetMB <= 0 { return "Enter a target size above zero." }
        if targetMB * 1_000_000 < 1 { return "Enter a target size of at least 1 byte." }
        return "Enter a smaller target size."
    }

    private var videoOptions: VideoCompressOptions {
        VideoCompressOptions(preset: videoPreset,
                             targetBytes: targetBytes ?? 1,
                             maxLongSide: resolution == 0 ? nil : resolution,
                             useHEVC: useHEVC)
    }

    private var audioOptions: AudioCompressOptions {
        AudioCompressOptions(preset: audioPreset, targetBytes: targetBytes ?? 1)
    }

    private var estimateLine: String {
        guard let probe else { return problem ?? "Reading media…" }
        if isAudio {
            let bitrate = MediaOperations.audioCompressBitrate(for: probe, options: audioOptions)
            let bytes = Int(Double(bitrate) * probe.duration / 8 * 1.08)
            return "Estimated \(MediaFormatters.bytes(bytes)) at \(max(1, bitrate / 1000)) kbps."
        }
        let plan = MediaOperations.videoCompressPlan(for: probe, options: videoOptions)
        return plan.reachable ? plan.message : "This target is not reachable at a watchable quality."
    }

    private var warningLine: String {
        if !targetProblem.isEmpty { return targetProblem }
        guard let probe, !isAudio else {
            if isAudio, let probe, audioPreset == .fit {
                let bitrate = MediaOperations.audioCompressBitrate(for: probe, options: audioOptions)
                if bitrate < min(48_000, MediaOperations.soundBitrateLimit(probe)) { return "That size needs under 48 kbps and would not be listenable." }
            }
            return ""
        }
        let plan = MediaOperations.videoCompressPlan(for: probe, options: videoOptions)
        return plan.reachable ? "" : plan.message
    }

    private var canRun: Bool {
        guard probe != nil else { return false }
        return warningLine.isEmpty
    }

    private func loadProbe() async {
        guard demoProbe == nil else { return }
        do { probe = try await MediaProbe.firstReadable(of: sources) }
        catch { problem = "This cannot be read. \(error.localizedDescription)" }
        if let probe { targetMB = max(0.1, Double(probe.byteCount) / 2_000_000) }
    }

    private func run() {
        let isAudio = isAudio, audioOptions = audioOptions, videoOptions = videoOptions
        MediaModule.batch(sources, title: "Compressing", noun: "compressed copy", plural: "compressed copies") { source, progress in
            isAudio ? try await MediaOperations.compressAudio(source, options: audioOptions, progress: progress) : try await MediaOperations.compressVideo(source, options: videoOptions, progress: progress)
        }
        close()
    }
}

struct MediaFramesView: View {
    let source: URL
    @State private var count = 6.0
    @State private var format = StillImageFormat.jpeg
    @Environment(\.closeTool) private var close

    var body: some View {
        ToolLayout {
            VStack(spacing: 24) {
                MediaSheetHeader(title: "Save still frames", subtitle: source.lastPathComponent, symbol: "photo.on.rectangle.angled")
                HStack(spacing: 12) {
                    Image(systemName: "film.stack")
                        .font(.system(size: 42))
                        .foregroundStyle(.secondary)
                    VStack(alignment: .leading, spacing: 4) {
                        Text("\(Int(count)) frames").font(.title2.weight(.semibold)).monospacedDigit()
                        Text("Spread evenly across the video").font(.callout).foregroundStyle(.secondary)
                    }
                }
                Spacer()
            }
        } controls: {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("Frames")
                    Slider(value: $count, in: 1...24, step: 1) {
                        Text("Number of frames")
                    }
                    .labelsHidden()
                    .accessibilityLabel("Number of frames")
                }
                Picker("Format", selection: $format) {
                    ForEach(StillImageFormat.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                .frame(width: 180)
            }
        } actions: {
            Button("Cancel", role: .cancel) { close() }.keyboardShortcut(.cancelAction)
            Button("Save frames") {
                Jobs.run("Saving frames") { progress in
                    let outputs = try await MediaOperations.extractFrames(source, count: Int(count), format: format, progress: progress)
                    return JobResult(message: "Saved \(outputs.count) frames", urls: outputs)
                }
                close()
            }
            .buttonStyle(.borderedProminent)
            .keyboardShortcut(.defaultAction)
        }
        .onExitCommand { close() }
    }
}

struct MediaCropView: View {
    enum Ratio: String, CaseIterable, Identifiable {
        case free, square, wide, vertical
        var id: String { rawValue }
        var title: String {
            switch self {
            case .free: "Free"
            case .square: "1:1"
            case .wide: "16:9"
            case .vertical: "4:5"
            }
        }
        var value: CGFloat? {
            switch self {
            case .free: nil
            case .square: 1
            case .wide: 16 / 9
            case .vertical: 4 / 5
            }
        }
    }

    let source: URL
    @StateObject private var model: MediaTimelineModel
    @State private var crop = CGRect(x: 0.12, y: 0.12, width: 0.76, height: 0.76)
    @State private var ratio = Ratio.free
    @State private var dragStart: CGRect?
    @Environment(\.closeTool) private var close

    init(source: URL, demoModel: MediaTimelineModel? = nil) {
        self.source = source
        _model = StateObject(wrappedValue: demoModel ?? MediaTimelineModel(url: source, kind: .filmstrip))
    }

    var body: some View {
        ToolLayout {
            VStack(spacing: 0) {
                MediaSheetHeader(title: "Crop video", subtitle: source.lastPathComponent, symbol: "crop")
                cropCanvas
                    .padding(.horizontal, 20)
                    .padding(.bottom, 20)
            }
        } controls: {
            VStack(alignment: .leading, spacing: 12) {
                Picker("Aspect ratio", selection: $ratio) {
                    ForEach(Ratio.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                .frame(width: 300)
                .onChange(of: ratio) { _, _ in applyRatio() }

                HStack(spacing: 8) {
                    pixelField("X", keyPath: \.minX)
                    pixelField("Y", keyPath: \.minY)
                    pixelField("Width", keyPath: \.width)
                    pixelField("Height", keyPath: \.height)
                    Spacer()
                    Text(model.problem ?? "Pixels in the displayed video")
                        .font(.caption)
                        .foregroundStyle(model.problem == nil ? Color.secondary : .orange)
                }
            }
        } actions: {
            Button("Cancel", role: .cancel) { close() }.keyboardShortcut(.cancelAction)
            Button("Save cropped copy") { run() }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
                .disabled(!model.isReady)
        }
        .task { model.load() }
        .onExitCommand { close() }
    }

    private var cropCanvas: some View {
        GeometryReader { geometry in
            let frame = fittedRect(in: geometry.size)
            ZStack(alignment: .topLeading) {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(Color(white: 0.1))
                if let image = model.poster ?? model.thumbnails.first {
                    Image(nsImage: image)
                        .resizable()
                        .scaledToFit()
                        .frame(width: frame.width, height: frame.height)
                        .offset(x: frame.minX, y: frame.minY)
                } else {
                    Image(systemName: "film")
                        .font(.system(size: 44))
                        .foregroundStyle(.secondary)
                        .frame(width: frame.width, height: frame.height)
                        .offset(x: frame.minX, y: frame.minY)
                }
                cropOverlay(in: frame)
            }
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func fittedRect(in container: CGSize) -> CGRect {
        let media = model.displaySize.width > 0 ? model.displaySize : CGSize(width: 640, height: 360)
        let scale = min((container.width - 32) / media.width, (container.height - 32) / media.height)
        let size = CGSize(width: media.width * scale, height: media.height * scale)
        return CGRect(x: (container.width - size.width) / 2, y: (container.height - size.height) / 2, width: size.width, height: size.height)
    }

    private func cropOverlay(in frame: CGRect) -> some View {
        let rect = CGRect(x: frame.minX + crop.minX * frame.width,
                          y: frame.minY + crop.minY * frame.height,
                          width: crop.width * frame.width,
                          height: crop.height * frame.height)
        let media = model.displaySize.width > 0 ? model.displaySize : CGSize(width: 640, height: 360)
        let stepX = 1 / max(1, media.width)
        let stepY = 1 / max(1, media.height)
        return ZStack(alignment: .topLeading) {
            MediaCutoutShape(rect: rect)
                .fill(Color.black.opacity(0.28), style: FillStyle(eoFill: true))
            Rectangle()
                .stroke(Color.accentColor, lineWidth: 2)
                .background(Rectangle().fill(Color.accentColor.opacity(0.08)))
                .frame(width: rect.width, height: rect.height)
                .offset(x: rect.minX, y: rect.minY)
                .gesture(DragGesture().onChanged { value in
                    let start = dragStart ?? crop
                    dragStart = start
                    let dx = value.translation.width / frame.width
                    let dy = value.translation.height / frame.height
                    var next = start
                    next.origin.x = min(max(0, start.minX + dx), 1 - start.width)
                    next.origin.y = min(max(0, start.minY + dy), 1 - start.height)
                    crop = next
                }.onEnded { _ in dragStart = nil })
                .focusable()
                .onKeyPress(keys: [.leftArrow, .rightArrow, .upArrow, .downArrow]) { press in
                    let amount: CGFloat = press.modifiers.contains(.shift) ? 10 : 1
                    switch press.key {
                    case .leftArrow: moveCrop(dx: -stepX * amount, dy: 0)
                    case .rightArrow: moveCrop(dx: stepX * amount, dy: 0)
                    case .upArrow: moveCrop(dx: 0, dy: -stepY * amount)
                    case .downArrow: moveCrop(dx: 0, dy: stepY * amount)
                    default: return .ignored
                    }
                    return .handled
                }
                .accessibilityElement()
                .accessibilityLabel("Crop area")
                .accessibilityValue(cropPositionValue(media: media))
                .accessibilityHint("Use arrow keys to move the crop. Hold Shift for bigger steps.")
                .accessibilityAdjustableAction { direction in
                    moveCrop(dx: direction == .increment ? stepX : -stepX, dy: 0)
                }
            Circle()
                .fill(Color.accentColor)
                .overlay(Circle().stroke(.white, lineWidth: 1.5))
                .frame(width: 18, height: 18)
                .offset(x: rect.maxX - 9, y: rect.maxY - 9)
                .gesture(DragGesture().onChanged { value in
                    let start = dragStart ?? crop
                    dragStart = start
                    var next = start
                    next.size.width = min(max(0.08, start.width + value.translation.width / frame.width), 1 - start.minX)
                    next.size.height = min(max(0.08, start.height + value.translation.height / frame.height), 1 - start.minY)
                    crop = next
                    applyRatio()
                }.onEnded { _ in dragStart = nil })
                .focusable()
                .onKeyPress(keys: [.leftArrow, .rightArrow, .upArrow, .downArrow]) { press in
                    let amount: CGFloat = press.modifiers.contains(.shift) ? 10 : 1
                    switch press.key {
                    case .leftArrow: resizeCrop(widthDelta: -stepX * amount, heightDelta: 0)
                    case .rightArrow: resizeCrop(widthDelta: stepX * amount, heightDelta: 0)
                    case .upArrow: resizeCrop(widthDelta: 0, heightDelta: -stepY * amount)
                    case .downArrow: resizeCrop(widthDelta: 0, heightDelta: stepY * amount)
                    default: return .ignored
                    }
                    return .handled
                }
                .accessibilityElement()
                .accessibilityLabel("Resize crop")
                .accessibilityValue(cropSizeValue(media: media))
                .accessibilityHint("Use arrow keys to resize the crop. Hold Shift for bigger steps.")
                .accessibilityAdjustableAction { direction in
                    let sign: CGFloat = direction == .increment ? 1 : -1
                    resizeCrop(widthDelta: stepX * sign, heightDelta: stepY * sign)
                }
        }
    }

    private func cropPositionValue(media: CGSize) -> String {
        "X \(Int((crop.minX * media.width).rounded())), Y \(Int((crop.minY * media.height).rounded())) pixels"
    }

    private func cropSizeValue(media: CGSize) -> String {
        "\(Int((crop.width * media.width).rounded())) by \(Int((crop.height * media.height).rounded())) pixels"
    }

    private func moveCrop(dx: CGFloat, dy: CGFloat) {
        crop.origin.x = min(max(0, crop.minX + dx), 1 - crop.width)
        crop.origin.y = min(max(0, crop.minY + dy), 1 - crop.height)
    }

    private func resizeCrop(widthDelta: CGFloat, heightDelta: CGFloat) {
        var widthDelta = widthDelta, heightDelta = heightDelta
        if let value = ratio.value {
            // Both sides have to change, or `applyRatio` would undo the growth of one
            let media = model.displaySize.width > 0 ? model.displaySize : CGSize(width: 640, height: 360)
            if widthDelta != 0 { heightDelta = widthDelta * media.width / value / media.height }
            else { widthDelta = heightDelta * media.height * value / media.width }
        }
        crop.size.width = min(max(0.08, crop.width + widthDelta), 1 - crop.minX)
        crop.size.height = min(max(0.08, crop.height + heightDelta), 1 - crop.minY)
        applyRatio()
    }

    private func pixelField(_ label: String, keyPath: KeyPath<CGRect, CGFloat>) -> some View {
        let display = model.displaySize.width > 0 ? model.displaySize : CGSize(width: 640, height: 360)
        let isHorizontal = label == "X" || label == "Width"
        let scale = isHorizontal ? display.width : display.height
        let binding = Binding<Double>(
            get: { Double(crop[keyPath: keyPath] * scale).rounded() },
            set: { value in
                guard value.isFinite else { return }
                let normalized = CGFloat(max(0, value) / scale)
                switch label {
                case "X": crop.origin.x = min(normalized, 1 - crop.width)
                case "Y": crop.origin.y = min(normalized, 1 - crop.height)
                case "Width": crop.size.width = min(max(0.03, normalized), 1 - crop.minX)
                default: crop.size.height = min(max(0.03, normalized), 1 - crop.minY)
                }
            }
        )
        return LabeledContent(label) {
            TextField(label, value: binding, format: .number.precision(.fractionLength(0)))
                .textFieldStyle(.roundedBorder)
                .frame(width: 70)
                .multilineTextAlignment(.trailing)
                .monospacedDigit()
                .accessibilityLabel("\(label) in pixels")
        }
    }

    private func applyRatio() {
        guard let value = ratio.value else { return }
        let media = model.displaySize.width > 0 ? model.displaySize : CGSize(width: 640, height: 360)
        let pixelWidth = crop.width * media.width
        let pixelHeight = crop.height * media.height
        if pixelWidth / max(1, pixelHeight) > value {
            crop.size.width = min(1 - crop.minX, CGFloat(pixelHeight * value) / media.width)
        } else {
            crop.size.height = min(1 - crop.minY, CGFloat(pixelWidth / value) / media.height)
        }
    }

    private func run() {
        let display = model.displaySize
        let topLeftRect = CGRect(x: crop.minX * display.width,
                                 y: crop.minY * display.height,
                                 width: crop.width * display.width,
                                 height: crop.height * display.height)
        Jobs.run("Cropping video") { progress in
            let output = try await MediaOperations.cropVideo(source, crop: topLeftRect, progress: progress)
            return JobResult(message: "Saved cropped video", urls: [output])
        }
        close()
    }
}

struct MediaJoinView: View {
    let isAudio: Bool
    @State private var sources: [URL]
    @Environment(\.closeTool) private var close

    init(sources: [URL], isAudio: Bool) {
        self.isAudio = isAudio
        _sources = State(initialValue: sources)
    }

    var body: some View {
        ToolLayout {
            VStack(spacing: 0) {
                MediaSheetHeader(title: "Join \(isAudio ? "sound" : "video")", subtitle: "\(sources.count) files in order", symbol: "link")
                List {
                    ForEach(Array(sources.enumerated()), id: \.element) { index, url in
                        HStack(spacing: 10) {
                            Text("\(index + 1)")
                                .font(.callout.weight(.semibold))
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                                .frame(width: 22)
                            Image(systemName: isAudio ? "waveform" : "film")
                                .foregroundStyle(.secondary)
                            Text(url.lastPathComponent)
                                .lineLimit(1)
                                .truncationMode(.middle)
                            Spacer()
                            Button { move(index, by: -1) } label: { Image(systemName: "chevron.up") }
                                .disabled(index == 0)
                                .accessibilityLabel("Move \(url.lastPathComponent) up")
                            Button { move(index, by: 1) } label: { Image(systemName: "chevron.down") }
                                .disabled(index == sources.count - 1)
                                .accessibilityLabel("Move \(url.lastPathComponent) down")
                            Button { sources.remove(at: index) } label: { Image(systemName: "minus.circle") }
                                .disabled(sources.count <= 2)
                                .accessibilityLabel("Remove \(url.lastPathComponent)")
                        }
                        .controlSize(.small)
                        .padding(.vertical, 3)
                    }
                }
                .scrollContentBackground(.hidden)
                .padding(.horizontal, 16)
            }
        } controls: {
            HStack {
                Button("Add files") { addFiles() }
                Text(isAudio ? "Sound is joined in the shown order." : "Mixed sizes are letterboxed, never stretched.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
        } actions: {
            Button("Cancel", role: .cancel) { close() }.keyboardShortcut(.cancelAction)
            Button("Save joined copy") {
                Jobs.run("Joining media") { progress in
                    let output = isAudio ? try await MediaOperations.joinAudio(sources, progress: progress) : try await MediaOperations.joinVideos(sources, progress: progress)
                    return JobResult(message: "Saved joined copy", urls: [output])
                }
                close()
            }
            .buttonStyle(.borderedProminent)
            .keyboardShortcut(.defaultAction)
            .disabled(sources.count < 2)
        }
        .onExitCommand { close() }
    }

    private func move(_ index: Int, by offset: Int) {
        let destination = index + offset
        guard sources.indices.contains(index), sources.indices.contains(destination) else { return }
        sources.swapAt(index, destination)
    }

    private func addFiles() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.allowedContentTypes = [isAudio ? .audio : .movie]
        panel.prompt = "Add"
        if panel.runModal() == .OK {
            sources.append(contentsOf: panel.urls.filter { !sources.contains($0) })
        }
    }
}
