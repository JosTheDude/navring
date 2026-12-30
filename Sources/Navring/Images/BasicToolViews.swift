import AppKit
import SwiftUI

private func fileSize(_ url: URL) -> Int {
    ((try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize) ?? 0
}

func validTargetBytes(megabytes text: String) -> Int? {
    guard let value = Double(text), value.isFinite, value > 0 else { return nil }
    let bytes = (value * 1_000_000).rounded(.down)
    guard bytes.isFinite, bytes >= 1, let output = Int(exactly: bytes), output > 0 else { return nil }
    return output
}

struct CompressToolView: View {
    @Environment(\.closeTool) private var closeTool
    let urls: [URL]
    @State private var image: CGImage?
    @State private var compressedImage: CGImage?
    @State private var compressedBytes = 0
    @State private var compressedQuality = 0.0
    @State private var compressedPixels = 0
    @State private var error: String?
    @State private var quality = 0.75
    @State private var maxPixels = "2560"
    @State private var targetMB = ""
    @State private var previewTask: Task<Void, Never>?

    init(urls: [URL], initialImage: CGImage? = nil) {
        self.urls = urls
        _image = State(initialValue: initialImage)
    }

    private var targetBytes: Int? {
        validTargetBytes(megabytes: targetMB)
    }

    private var maxPixelValue: Int? {
        guard !maxPixels.isEmpty else { return nil }
        guard let value = Int(maxPixels), value > 0 else { return nil }
        return value
    }

    private var settingsError: String? {
        if !maxPixels.isEmpty && maxPixelValue == nil { return "Largest side must be a positive whole number." }
        if !targetMB.isEmpty && targetBytes == nil { return "Target must be a positive number of megabytes and not too large." }
        return nil
    }

    var body: some View {
        ToolLayout {
            ImagePreview(image: compressedImage ?? image, message: "Making preview…")
        } controls: {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("Quality")
                    Slider(value: $quality, in: 0.05...1)
                        .accessibilityLabel("JPEG quality")
                    Text("\(Int(quality * 100))%").monospacedDigit().rolls(with: Int(quality * 100)).frame(width: 42, alignment: .trailing)
                }
                FlowRow {
                    HStack {
                        Text("Largest side")
                        TextField("Pixels", text: $maxPixels)
                            .frame(width: 90)
                            .accessibilityLabel("Largest side in pixels")
                    }
                    HStack {
                        Text("Target MB")
                        TextField("Optional", text: $targetMB)
                            .frame(width: 90)
                            .accessibilityLabel("Target size in megabytes")
                    }
                    if targetBytes != nil { Text("Target wins over quality").foregroundStyle(.secondary).transition(.row) }
                }
                FlowRow {
                    if let url = urls.first, fileSize(url) > 0 { Text("Now \(byteString(fileSize(url)))") }
                    if compressedBytes > 0 {
                        Text("New \(byteString(compressedBytes))")
                            .fontWeight(.semibold)
                        if compressedPixels > 0 { Text("largest side \(compressedPixels)").foregroundStyle(.secondary) }
                        if compressedQuality > 0 { Text("quality \(Int(compressedQuality * 100))%").foregroundStyle(.secondary) }
                    }
                }
                .monospacedDigit()
                .rolls(with: compressedBytes)
                if let problem = settingsError ?? error { Text(problem).hint(.orange).transition(.row) }
            }
            .glides(with: settingsError ?? error)
            .glides(with: targetBytes != nil)
        } actions: {
            DoneButton("Copy compressed image") {
                if let compressedImage { try copyImage(compressedImage) }
            }
            .disabled(compressedImage == nil)
            Button("Save copy") { save() }
                .buttonStyle(.toolPrimary)
                .keyboardShortcut("s", modifiers: .command)
                .disabled(image == nil || settingsError != nil)
        }
        .task { await loadIfNeeded() }
        .onChange(of: quality) { schedulePreview() }
        .onChange(of: maxPixels) { schedulePreview() }
        .onChange(of: targetMB) { schedulePreview() }
        .onDisappear { previewTask?.cancel() }
    }

    private func loadIfNeeded() async {
        if image != nil { schedulePreview(); return }
        guard let url = urls.first else { return }
        do { image = try await loadImageAsync(url, fullSize: true); schedulePreview() }
        catch { self.error = error.localizedDescription }
    }

    private func schedulePreview() {
        previewTask?.cancel()
        guard let image else { return }
        let qualityCopy = quality
        let targetCopy = targetBytes
        let maxCopy = maxPixelValue
        previewTask = Task {
            try? await Task.sleep(for: .milliseconds(180))
            guard !Task.isCancelled else { return }
            do {
                let work = Task.detached(priority: .userInitiated) {
                    if let targetCopy {
                        let compressed = try ImageEngine.compressToTarget(image, targetBytes: targetCopy, maxPixelSize: maxCopy)
                        return (compressed.data, compressed.quality, compressed.pixelSize)
                    }
                    let data = try ImageEngine.compressedData(image, quality: qualityCopy, maxPixelSize: maxCopy)
                    return (data, qualityCopy, maxCopy ?? max(image.width, image.height))
                }
                // A detached task does not hear about the cancellation on its own
                let result = try await withTaskCancellationHandler { try await work.value } onCancel: { work.cancel() }
                guard !Task.isCancelled else { return }
                let decoded = try ImageEngine.decode(result.0)
                compressedImage = decoded
                compressedBytes = result.0.count
                compressedQuality = result.1
                compressedPixels = max(decoded.width, decoded.height)
                error = nil
            } catch is CancellationError {
            } catch {
                if !Task.isCancelled { self.error = error.localizedDescription }
            }
        }
    }

    private func save() {
        Jobs.run("Compress images") { progress in
            try await ImageEngine.compressAndWrite(urls, quality: quality, maxPixelSize: maxPixelValue, targetBytes: targetBytes, progress: progress)
        }
        closeTool()
    }
}

struct PDFPageThumbnail: View {
    let url: URL
    @State private var image: CGImage?

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 5, style: .continuous)
                .fill(Color.white.opacity(0.08))
            if let image {
                Image(decorative: image, scale: 1)
                    .resizable()
                    .scaledToFit()
                    .padding(2)
            } else {
                Image(systemName: "photo")
                    .foregroundStyle(.secondary)
            }
        }
        .frame(width: 42, height: 54)
        .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
        .task { image = try? await loadImageAsync(url, maxPixelSize: 160) }
        .accessibilityLabel("\(url.lastPathComponent) page thumbnail")
    }
}

struct ConvertPDFToolView: View {
    @Environment(\.closeTool) private var closeTool
    @State private var ordered: [URL]

    init(urls: [URL]) { _ordered = State(initialValue: urls) }

    var body: some View {
        ToolLayout {
            List {
                ForEach(ordered, id: \.self) { url in
                    HStack {
                        PDFPageThumbnail(url: url)
                        Text(url.lastPathComponent).lineLimit(1).truncationMode(.middle)
                        Spacer()
                        Button("Move up") { move(url, offset: -1) }
                            .disabled(ordered.first == url)
                        Button("Move down") { move(url, offset: 1) }
                            .disabled(ordered.last == url)
                    }
                    .controlSize(.small)
                }
                .onMove { indices, offset in ordered.move(fromOffsets: indices, toOffset: offset) }
            }
            .scrollContentBackground(.hidden)
            .buttonStyle(.tool)
            .glides(with: ordered)
        } controls: {
            Text("Pages are written in this order. Drag rows or use the move buttons.").hint()
        } actions: {
            Button("Save PDF") {
                let urls = ordered
                Jobs.run("Make PDF") { progress in try await ImageEngine.convertToPDF(urls: urls, progress: progress) }
                closeTool()
            }
            .buttonStyle(.toolPrimary)
                .keyboardShortcut("s", modifiers: .command)
            .disabled(ordered.isEmpty)
        }
    }

    private func move(_ url: URL, offset: Int) {
        guard let index = ordered.firstIndex(of: url) else { return }
        let destination = index + offset
        guard ordered.indices.contains(destination) else { return }
        ordered.move(fromOffsets: IndexSet(integer: index), toOffset: destination > index ? destination + 1 : destination)
    }
}

struct ResizeExactToolView: View {
    @Environment(\.closeTool) private var closeTool
    let urls: [URL]
    @State private var image: CGImage?
    @State private var width = 1920
    @State private var height = 1080
    @State private var mode = ResizeMode.fit

    init(urls: [URL], initialImage: CGImage? = nil) {
        self.urls = urls
        _image = State(initialValue: initialImage)
    }

    var body: some View {
        ToolLayout {
            ImagePreview(image: image)
        } controls: {
            FlowRow(spacing: 20) {
                Stepper("Width \(width)", value: $width, in: 1...20000)
                    .accessibilityLabel("Width in pixels")
                Stepper("Height \(height)", value: $height, in: 1...20000)
                    .accessibilityLabel("Height in pixels")
                SlidingPicker(title: "Resize mode", selection: $mode, options: [(.fit, "Fit"), (.fill, "Fill"), (.stretch, "Stretch")], showsTitle: false)
            }
        } actions: {
            Button("Save copy") {
                Jobs.run("Resize images") { progress in
                    try await ImageEngine.resizeAndWrite(urls, maxDimension: nil, exact: CGSize(width: width, height: height), mode: mode, suffix: "resized", progress: progress)
                }
                closeTool()
            }
            .buttonStyle(.toolPrimary)
                .keyboardShortcut("s", modifiers: .command)
        }
        .task {
            if image == nil, let first = urls.first { image = try? await loadImageAsync(first) }
        }
    }
}

struct BackgroundRemoveToolView: View {
    @Environment(\.closeTool) private var closeTool
    let url: URL
    @State private var source: CGImage?
    @State private var cutout: CGImage?
    @State private var error: String?

    init(url: URL, initialImage: CGImage? = nil, initialCutout: CGImage? = nil) {
        self.url = url
        _source = State(initialValue: initialImage)
        _cutout = State(initialValue: initialCutout)
    }

    var body: some View {
        ToolLayout {
            ImagePreview(image: cutout ?? source, message: "Removing background…")
        } controls: {
            FlowRow {
                if error != nil {}
                else if cutout == nil { ProgressView().controlSize(.small); Text("Finding the foreground") }
                else { Text("Transparent PNG ready").transition(.row) }
                if let error { Text(error).hint(.orange) }
            }
            .glides(with: cutout == nil)
        } actions: {
            DoneButton("Copy cutout") { if let cutout { try copyImage(cutout) } }
                .keyboardShortcut("c", modifiers: .command)
                .disabled(cutout == nil)
            Button("Save PNG") { save() }
                .buttonStyle(.toolPrimary)
                .keyboardShortcut("s", modifiers: .command)
                .disabled(cutout == nil)
        }
        .task { await prepare() }
    }

    private func prepare() async {
        guard source == nil || cutout == nil else { return }
        do {
            let loaded: CGImage
            if let source { loaded = source } else { loaded = try await loadImageAsync(url, fullSize: true) }
            source = loaded
            let removed = try await Task.detached(priority: .userInitiated) { try ImageEngine.removeBackground(loaded) }.value
            cutout = removed
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func save() {
        guard let cutout else { return }
        Jobs.run("Save cutout") { _ in
            let destination = Output.sibling(of: url, suffix: "cutout", ext: ImageFormat.png.ext)
            try await ImageEngine.write(cutout, format: .png, to: destination)
            return JobResult(message: "Cutout saved", urls: [destination])
        }
        closeTool()
    }
}

enum GradientDirection: String, CaseIterable, Sendable {
    case down, across, diagonal, round
    var title: String { rawValue.capitalized }
}

struct BackgroundAddToolView: View {
    @Environment(\.closeTool) private var closeTool
    let url: URL
    @State private var image: CGImage?
    @State private var output: CGImage?
    @AppStorage("images.background.color") private var colorHex = "#FFFFFF"
    @AppStorage("images.background.gradient") private var useGradient = false
    /// Hex colours with commas between them
    @AppStorage("images.background.colors") private var gradientHexes = presets[0].joined(separator: ",")
    @AppStorage("images.background.direction") private var direction = GradientDirection.diagonal
    @State private var padding = 48.0
    @State private var shadowRadius = 18.0
    @State private var shadowOpacity = 0.35
    @State private var fullWidth: CGFloat?
    @State private var error: String?
    @State private var task: Task<Void, Never>?

    init(url: URL, initialImage: CGImage? = nil) {
        self.url = url
        _image = State(initialValue: initialImage)
    }

    var body: some View {
        ToolLayout {
            ImagePreview(image: output ?? image)
        } controls: {
            VStack(alignment: .leading, spacing: 10) {
                FlowRow(spacing: 16) {
                    SlidingPicker(title: "Background", selection: $useGradient, options: [(false, "Solid"), (true, "Gradient")])
                    if useGradient {
                        gradientColors
                        SlidingPicker(title: "Direction", selection: $direction, options: GradientDirection.allCases.map { ($0, $0.title) }, showsTitle: false)
                    } else {
                        LabeledColorButton(title: "Colour", selection: $colorHex.color)
                    }
                }
                if useGradient { presetRow.transition(.row) }
                HStack {
                    Text("Padding")
                    Slider(value: $padding, in: 0...240).accessibilityLabel("Padding")
                    Text("\(Int(padding)) px").monospacedDigit().rolls(with: Int(padding)).frame(width: 54, alignment: .trailing)
                }
                HStack {
                    Text("Shadow")
                    Slider(value: $shadowRadius, in: 0...80).accessibilityLabel("Shadow blur")
                    Slider(value: $shadowOpacity, in: 0...1).frame(width: 100).accessibilityLabel("Shadow opacity")
                }
                if let error { Text(error).hint(.orange) }
            }
        } actions: {
            DoneButton("Copy image") { try await copyOutput() }.disabled(image == nil)
                .keyboardShortcut("c", modifiers: .command)
            Button("Save PNG") { save() }
                .buttonStyle(.toolPrimary)
                .keyboardShortcut("s", modifiers: .command)
                .disabled(image == nil)
        }
        .task { await load() }
        .onChange(of: colorHex) { renderPreview() }
        .onChange(of: gradientHexes) { renderPreview() }
        .onChange(of: direction) { renderPreview() }
        .onChange(of: useGradient) { renderPreview() }
        .onChange(of: padding) { renderPreview() }
        .onChange(of: shadowRadius) { renderPreview() }
        .onChange(of: shadowOpacity) { renderPreview() }
        .onDisappear { task?.cancel() }
    }

    private static let presets = [
        ["#FF5F6D", "#FF9A5A", "#FFD98A"], ["#5B2A86", "#C2417C", "#FF8A5C"], ["#0B1D51", "#1F6FB2", "#7FE0D6"],
        ["#12372A", "#3F8F5B", "#D6E88C"], ["#7F7FD5", "#86A8E7", "#91EAE4"], ["#FBC2EB", "#C9B6F2", "#A6C1EE"],
        ["#15161A", "#33363F", "#6B7280"],
    ]

    private var colors: [String] {
        get { gradientHexes.split(separator: ",").map(String.init) }
        nonmutating set { gradientHexes = newValue.joined(separator: ",") }
    }

    private var gradientColors: some View {
        HStack(spacing: 6) {
            ForEach(Array(colors.enumerated()), id: \.offset) { index, hex in
                ColorButton(title: "Colour \(index + 1)", selection: Binding(
                    get: { colors.indices.contains(index) ? colors[index] : hex },
                    set: { if colors.indices.contains(index) { colors[index] = $0 } }
                ).color) {
                    Circle()
                        .fill(Color(nsColor: HexColor.color(from: hex) ?? .white))
                        .overlay(Circle().strokeBorder(.white.opacity(0.3)))
                        .frame(width: 22, height: 22)
                }
                .contextMenu { Button("Remove colour") { colors.remove(at: index) }.disabled(colors.count <= 2) }
            }
            stepButton("minus", "Remove the last colour") { colors.removeLast() }.disabled(colors.count <= 2)
            stepButton("plus", "Add a colour") {
                var next = HSB()
                next.adopt(HexColor.color(from: colors.last ?? "") ?? .white)
                next.hue = (next.hue + 0.12).truncatingRemainder(dividingBy: 1)
                next.saturation = max(next.saturation, 0.4) // grey turned to another hue is still the same grey
                colors.append(next.hex)
            }
            .disabled(colors.count >= 6)
        }
        .glides(with: colors.count)
    }

    private func stepButton(_ symbol: String, _ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: symbol).frame(width: 10) }
            .controlSize(.small)
            .help(title)
            .accessibilityLabel(title)
    }

    private var presetRow: some View {
        FlowRow(spacing: 8) {
            ForEach(Array(Self.presets.enumerated()), id: \.offset) { index, preset in
                let shape = RoundedRectangle(cornerRadius: 7, style: .continuous)
                let isChosen = colors == preset
                Button { colors = preset } label: {
                    shape
                        .fill(LinearGradient(colors: preset.map { Color(nsColor: HexColor.color(from: $0) ?? .white) }, startPoint: .topLeading, endPoint: .bottomTrailing))
                        .overlay(shape.strokeBorder(.white.opacity(isChosen ? 1 : 0.2), lineWidth: isChosen ? 2 : 1))
                        .frame(width: 44, height: 26)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Gradient \(index + 1)")
                .accessibilityAddTraits(isChosen ? .isSelected : [])
            }
        }
    }

    private func load() async {
        guard image == nil else { renderPreview(); return }
        fullWidth = ImageEngine.size(of: url)?.width
        do { image = try await loadImageAsync(url) }
        catch { self.error = error.localizedDescription }
        renderPreview()
    }

    private func settings() -> ([String], GradientDirection, Int, Double, Double) {
        (useGradient ? colors : [colorHex], direction, Int(padding), shadowRadius, shadowOpacity)
    }

    private func renderPreview() {
        task?.cancel()
        guard let image else { return }
        let setting = settings()
        // The preview is smaller than the picture, and padding and shadow are pixels of the picture
        let scale = fullWidth.map { Double(image.width) / $0 } ?? 1
        task = Task {
            try? await Task.sleep(for: .milliseconds(100))
            guard !Task.isCancelled else { return }
            let drawn = try? await Task.detached(priority: .userInitiated) {
                try ImageEngine.addBackground(image, colors: setting.0, direction: setting.1, padding: Int((Double(setting.2) * scale).rounded()),
                                              shadowRadius: setting.3 * scale, shadowOpacity: setting.4)
            }.value
            guard !Task.isCancelled else { return }
            output = drawn
        }
    }

    private func renderFull() async throws -> CGImage {
        let loaded = try await loadImageAsync(url, fullSize: true)
        let setting = settings()
        return try await Task.detached(priority: .userInitiated) {
            try ImageEngine.addBackground(loaded, colors: setting.0, direction: setting.1, padding: setting.2, shadowRadius: setting.3, shadowOpacity: setting.4)
        }.value
    }

    private func copyOutput() async throws { try copyImage(try await renderFull()) }

    private func save() {
        let setting = settings()
        Jobs.run("Add background") { _ in
            let loaded = try ImageEngine.load(url)
            let rendered = try ImageEngine.addBackground(loaded, colors: setting.0, direction: setting.1, padding: setting.2, shadowRadius: setting.3, shadowOpacity: setting.4)
            let destination = Output.sibling(of: url, suffix: "background", ext: ImageFormat.png.ext)
            try await ImageEngine.write(rendered, format: .png, to: destination)
            return JobResult(message: "Image saved", urls: [destination])
        }
        closeTool()
    }
}

struct CollageToolView: View {
    @Environment(\.closeTool) private var closeTool
    let urls: [URL]
    @State private var images: [CGImage]
    @State private var output: CGImage?
    @State private var layout = CollageLayout.grid
    @State private var spacing = 24.0
    @State private var background = Color.white
    @State private var format = ImageFormat.jpg
    @State private var task: Task<Void, Never>?

    init(urls: [URL], initialImages: [CGImage] = []) {
        self.urls = urls
        _images = State(initialValue: initialImages)
    }

    var body: some View {
        ToolLayout {
            ImagePreview(image: output, message: "Making collage…")
        } controls: {
            FlowRow(spacing: 18) {
                Picker("Layout", selection: $layout) {
                    ForEach(CollageLayout.allCases) { Text($0.title).tag($0) }
                }
                .fixedSize()
                HStack {
                    Text("Spacing")
                    Slider(value: $spacing, in: 0...120).frame(width: 150).accessibilityLabel("Spacing")
                    Text("\(Int(spacing)) px").monospacedDigit().rolls(with: Int(spacing)).frame(width: 52, alignment: .trailing)
                }
                LabeledColorButton(title: "Background", selection: $background)
                SlidingPicker(title: "Format", selection: $format, options: [(.jpg, "JPG"), (.png, "PNG")])
            }
        } actions: {
            DoneButton("Copy collage") { try await copyCollage() }
                .keyboardShortcut("c", modifiers: .command)
                .disabled(urls.count < 2)
            Button("Save copy") { save() }
                .buttonStyle(.toolPrimary)
                .keyboardShortcut("s", modifiers: .command)
                .disabled(urls.count < 2)
        }
        .task { renderPreview() }
        .onChange(of: layout) { renderPreview() }
        .onChange(of: spacing) { renderPreview() }
        .onChange(of: background) { renderPreview() }
        .onDisappear { task?.cancel() }
    }

    private func renderPreview() {
        task?.cancel()
        guard !urls.isEmpty else { return }
        let input = images
        let sourceURLs = urls
        let chosenLayout = layout
        let gap = Int(spacing)
        let hex = hexString(for: background)
        task = Task {
            try? await Task.sleep(for: .milliseconds(100))
            guard !Task.isCancelled else { return }
            let work = Task.detached(priority: .userInitiated) {
                // About what the preview area can show. Saving makes the full size.
                let previewPixels = 3_000_000
                if input.isEmpty {
                    return try ImageEngine.collage(urls: sourceURLs, layout: chosenLayout, spacing: gap, backgroundHex: hex, maxPixels: previewPixels)
                }
                return try ImageEngine.collage(input, layout: chosenLayout, spacing: gap, backgroundHex: hex, maxPixels: previewPixels)
            }
            // A detached task does not hear about the cancellation on its own
            let made = try? await withTaskCancellationHandler { try await work.value } onCancel: { work.cancel() }
            if !Task.isCancelled { output = made }
        }
    }

    private func renderFull() async throws -> CGImage {
        let input = images
        let sourceURLs = urls
        let chosenLayout = layout
        let gap = Int(spacing)
        let hex = hexString(for: background)
        return try await Task.detached(priority: .userInitiated) {
            if input.isEmpty {
                return try ImageEngine.collage(urls: sourceURLs, layout: chosenLayout, spacing: gap, backgroundHex: hex)
            }
            return try ImageEngine.collage(input, layout: chosenLayout, spacing: gap, backgroundHex: hex)
        }.value
    }

    private func copyCollage() async throws { try copyImage(try await renderFull()) }

    private func save() {
        let chosenLayout = layout
        let gap = Int(spacing)
        let hex = hexString(for: background)
        let chosenFormat = format
        Jobs.run("Make collage") { _ in
            let rendered = try ImageEngine.collage(urls: urls, layout: chosenLayout, spacing: gap, backgroundHex: hex)
            guard let first = urls.first else { throw ToolError("Choose at least two images.") }
            let destination = Output.sibling(of: first, suffix: "collage", ext: chosenFormat.ext)
            try await ImageEngine.write(rendered, format: chosenFormat, quality: 0.9, to: destination)
            return JobResult(message: "Collage saved", urls: [destination])
        }
        closeTool()
    }
}

struct ReadQRToolView: View {
    @Environment(\.closeTool) private var closeTool
    let url: URL
    @State private var image: CGImage?
    @State private var values: [String]
    @State private var error: String?

    init(url: URL, initialImage: CGImage? = nil, initialValues: [String] = []) {
        self.url = url
        _image = State(initialValue: initialImage)
        _values = State(initialValue: initialValues)
    }

    var body: some View {
        ToolLayout {
            ImagePreview(image: image)
        } controls: {
            VStack(alignment: .leading, spacing: 8) {
                if values.isEmpty {
                    Text(error ?? (image == nil ? "Reading code…" : "No code found"))
                        .hint(error == nil ? .secondary : .orange)
                } else {
                    // A picture can hold any number of codes
                    ScrollView {
                        VStack(spacing: 8) {
                            ForEach(values, id: \.self) { value in
                                HStack {
                                    Text(value).textSelection(.enabled).lineLimit(2)
                                    Spacer()
                                    DoneButton("Copy") { try copyTextToPasteboard(value) }
                                }
                            }
                        }
                    }
                    .scrollBounceBehavior(.basedOnSize)
                    .frame(maxHeight: 160)
                    .transition(.row)
                }
            }
            .glides(with: values)
        } actions: {
            DoneButton("Copy all") { try copyTextToPasteboard(values.joined(separator: "\n")) }
                .buttonStyle(.toolPrimary)
                .keyboardShortcut("c", modifiers: .command)
                .disabled(values.isEmpty)
        }
        .task { await read() }
    }

    private func read() async {
        guard values.isEmpty else { return }
        do {
            let loaded: CGImage
            if let image { loaded = image } else { loaded = try await loadImageAsync(url, fullSize: true) }
            image = loaded
            values = try await Task.detached(priority: .userInitiated) { try ImageEngine.readBarcodes(loaded) }.value
            if values.isEmpty { error = "No QR code or barcode was found." }
        } catch {
            self.error = error.localizedDescription
        }
    }
}

struct CopyTextToolView: View {
    @Environment(\.closeTool) private var closeTool
    let url: URL
    @State private var image: CGImage?
    @State private var text: String
    @State private var saved: String
    @State private var error: String?

    init(url: URL, initialImage: CGImage? = nil, initialText: String = "") {
        self.url = url
        _image = State(initialValue: initialImage)
        _text = State(initialValue: initialText)
        _saved = State(initialValue: initialText)
    }

    var body: some View {
        ToolLayout {
            HStack(spacing: 0) {
                ImagePreview(image: image)
                Divider()
                TextEditor(text: $text)
                    .font(.body)
                    .padding(10)
                    .scrollContentBackground(.hidden)
                    .frame(minWidth: 240)
                    .accessibilityLabel("Recognized text")
            }
        } controls: {
            FlowRow {
                Text(text.isEmpty ? (error ?? "Recognizing text…") : "\(text.count) characters")
                    .foregroundStyle(error == nil ? Color.secondary : Color.orange)
                Text("Edit before copying if recognition missed a character").hint()
            }
        } actions: {
            DoneButton("Copy text") {
                try copyTextToPasteboard(text)
                saved = text
            }
                .keyboardShortcut("c", modifiers: [.command, .shift]) // plain Command-C copies the selected words
                .disabled(text.isEmpty)
            Button("Save text") { saveText() }
                .buttonStyle(.toolPrimary)
                .keyboardShortcut("s", modifiers: .command)
                .disabled(text.isEmpty)
        }
        .task { await recognize() }
        .asksBeforeDiscarding(text != saved)
    }

    private func recognize() async {
        guard text.isEmpty else { return }
        do {
            let loaded: CGImage
            if let image { loaded = image } else { loaded = try await loadImageAsync(url, fullSize: true) }
            image = loaded
            text = try await Task.detached(priority: .userInitiated) { try ImageEngine.recognizeText(loaded) }.value
            saved = text
            if text.isEmpty { error = "No text was found." }
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func saveText() {
        let value = text
        saved = value
        Jobs.run("Save text") { _ in
            let destination = Output.sibling(of: url, suffix: "text", ext: "txt")
            try await Output.write(to: destination) { temp in try value.write(to: temp, atomically: true, encoding: .utf8) }
            return JobResult(message: "Text saved", urls: [destination])
        }
    }
}
