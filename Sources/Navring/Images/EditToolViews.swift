import AppKit
import SwiftUI

private func outputMetadata(for url: URL, strip: Bool) -> CFDictionary {
    ImageEngine.cleanedMetadata((try? ImageEngine.metadata(from: url)) ?? [:], stripAll: strip)
}

private func saveEdited(_ image: CGImage, source url: URL, suffix: String, stripMetadata: Bool) async throws -> URL {
    let sourceFormat = format(for: url)
    let chosenFormat = stripMetadata && (sourceFormat == .heic || sourceFormat == .tiff) ? ImageFormat.png : sourceFormat
    let destination = Output.sibling(of: url, suffix: suffix, ext: chosenFormat.ext)
    if stripMetadata {
        try await RedactionEngine.writeStripped(image, format: chosenFormat, to: destination)
    } else {
        try await ImageEngine.write(image, format: chosenFormat, quality: 0.92, to: destination,
                                    metadata: outputMetadata(for: url, strip: false))
    }
    return destination
}

func cropTransformed(_ image: CGImage, rotation: Int, flipHorizontal: Bool, flipVertical: Bool) throws -> CGImage {
    var output = try ImageEngine.rotated(image, quarterTurnsClockwise: rotation)
    if flipHorizontal { output = try ImageEngine.flipped(output, horizontal: true) }
    if flipVertical { output = try ImageEngine.flipped(output, horizontal: false) }
    return output
}

private enum CropAspect: String, CaseIterable, Identifiable {
    case free, square, fourThree, threeTwo, sixteenNine
    var id: String { rawValue }
    var title: String {
        switch self {
        case .free: "Free"
        case .square: "Square"
        case .fourThree: "4:3"
        case .threeTwo: "3:2"
        case .sixteenNine: "16:9"
        }
    }
    var ratio: CGFloat? {
        switch self {
        case .free: nil
        case .square: 1
        case .fourThree: 4.0 / 3.0
        case .threeTwo: 3.0 / 2.0
        case .sixteenNine: 16.0 / 9.0
        }
    }
}

struct CropToolView: View {
    @Environment(\.saveTool) private var saveTool
    let url: URL
    @State private var baseImage: CGImage?
    @State private var displayImage: CGImage?
    @StateObject private var document = CropDocument()
    @State private var aspect = CropAspect.free
    @State private var saved = CropDocument().edits
    @State private var error: String?

    init(url: URL, initialImage: CGImage? = nil) {
        self.url = url
        _baseImage = State(initialValue: initialImage)
        _displayImage = State(initialValue: initialImage)
    }

    var body: some View {
        ToolLayout {
            if let displayImage {
                CropCanvasView(image: displayImage, document: document, aspectRatio: aspect.ratio)
                    .accessibilityLabel("Crop editor")
            } else {
                ImagePreview(image: nil, message: "Loading image…")
            }
        } controls: {
            VStack(alignment: .leading, spacing: 10) {
                FlowRow(spacing: 8) {
                    SlidingPicker(title: "Ratio", selection: $aspect, options: CropAspect.allCases.map { ($0, $0.title) })
                    Button("Rotate right") { rotate() }
                    Button("Flip horizontal") { flip(horizontal: true) }
                    Button("Flip vertical") { flip(horizontal: false) }
                    Button("Reset crop") { resetCrop() }
                }
                if let error { Text(error).hint(.orange) }
                Text("Drag a corner or edge to resize, or inside to move. Arrow keys move, Option+arrows resize, Shift makes bigger steps.").hint()
            }
        } actions: {
            DoneButton("Copy cropped image") { try await copyOutput() }
                .keyboardShortcut("c", modifiers: .command)
            Button("Save copy") { save() }
                .buttonStyle(.toolPrimary)
                .keyboardShortcut("s", modifiers: .command)
        }
        .task { await load() }
        .onChange(of: aspect) { applyAspectRatio() }
        .asksBeforeDiscarding(document.edits != saved)
    }

    private func load() async {
        guard baseImage == nil else { return }
        do {
            baseImage = try await loadImageAsync(url)
            displayImage = try await transformed(baseImage)
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func transformed(_ input: CGImage?) async throws -> CGImage? {
        guard let input else { return nil }
        let rotation = document.rotation, horizontal = document.flipHorizontal, vertical = document.flipVertical
        return try await Task.detached(priority: .userInitiated) {
            try cropTransformed(input, rotation: rotation, flipHorizontal: horizontal, flipVertical: vertical)
        }.value
    }

    private func refreshTransform() {
        let turn = document.edits.suffix(3) // rotation and flips, without the crop
        Task {
            let turned = try? await transformed(baseImage)
            // Pressed again meanwhile: that turn draws its own picture
            guard turn == document.edits.suffix(3) else { return }
            displayImage = turned
            document.resetCrop()
            applyAspectRatio()
        }
    }

    private func applyAspectRatio() {
        guard let displayImage, displayImage.height > 0 else { return }
        let imageAspect = CGFloat(displayImage.width) / CGFloat(displayImage.height)
        document.cropRect = CropGeometry.applyingAspect(aspect.ratio, centeredOn: document.cropRect, imageAspect: imageAspect)
    }

    private func resetCrop() {
        document.resetCrop()
        applyAspectRatio()
    }

    private func rotate() {
        document.rotateRight()
        refreshTransform()
    }

    private func flip(horizontal: Bool) {
        if horizontal { document.flipHorizontal.toggle() } else { document.flipVertical.toggle() }
        refreshTransform()
    }

    private func renderFull() async throws -> CGImage {
        let rotation = document.rotation, horizontal = document.flipHorizontal, vertical = document.flipVertical, crop = document.cropRect, ratio = aspect.ratio
        return try await Task.detached(priority: .userInitiated) {
            var image = try ImageEngine.load(url)
            image = try cropTransformed(image, rotation: rotation, flipHorizontal: horizontal, flipVertical: vertical)
            return try ImageEngine.cropped(image, normalizedTopLeftRect: crop, aspectRatio: ratio)
        }.value
    }

    private func copyOutput() async throws {
        let copied = document.edits
        try copyImage(try await renderFull())
        saved = copied
    }

    private func save() {
        let rotation = document.rotation, horizontal = document.flipHorizontal, vertical = document.flipVertical, crop = document.cropRect, ratio = aspect.ratio
        saveTool("Crop image") { _ in
            var image = try ImageEngine.load(url)
            image = try cropTransformed(image, rotation: rotation, flipHorizontal: horizontal, flipVertical: vertical)
            let cropped = try ImageEngine.cropped(image, normalizedTopLeftRect: crop, aspectRatio: ratio)
            let destination = try await saveEdited(cropped, source: url, suffix: "cropped", stripMetadata: false)
            return JobResult(message: "Crop saved", urls: [destination])
        }
    }
}

struct AnnotateToolView: View {
    @Environment(\.saveTool) private var saveTool
    let url: URL
    @State private var image: CGImage?
    @StateObject private var document: AnnotationDocument
    @AppStorage("images.annotate.tool") private var lastTool = AnnotationKind.freehand
    @AppStorage("images.annotate.color") private var colorHex = "#FF3B30"
    @AppStorage("images.annotate.width") private var lineWidth = 5.0
    @State private var tool = AnnotationKind.freehand
    @State private var textToPlace = "Text"
    @State private var saved: [Annotation]
    @State private var error: String?

    init(url: URL, initialImage: CGImage? = nil, initialAnnotations: [Annotation] = []) {
        self.url = url
        _image = State(initialValue: initialImage)
        _saved = State(initialValue: initialAnnotations)
        _document = StateObject(wrappedValue: AnnotationDocument(annotations: initialAnnotations))
    }

    var body: some View {
        ToolLayout {
            if let image {
                AnnotationCanvasView(image: image, document: document, tool: $tool,
                                     colorHex: colorHex, lineWidth: lineWidth, textToPlace: textToPlace)
                    .accessibilityLabel("Annotation editor")
            } else {
                ImagePreview(image: nil, message: "Loading image…")
            }
        } controls: {
            VStack(alignment: .leading, spacing: 10) {
                FlowRow(spacing: 16) {
                    Picker("Tool", selection: $tool) {
                        ForEach(AnnotationKind.allCases) { kind in
                            Label(kind.title, systemImage: kind.symbol).tag(kind)
                        }
                    }
                    .fixedSize()
                    LabeledColorButton(title: "Colour", selection: $colorHex.color)
                    HStack {
                        Text("Width")
                        Slider(value: $lineWidth, in: 2...20).frame(width: 120).accessibilityLabel("Annotation width")
                    }
                    if tool == .text {
                        TextField("Text", text: $textToPlace)
                            .frame(width: 170)
                            .accessibilityLabel("Text to place")
                            .transition(.row)
                    }
                }
                FlowRow(spacing: 8) {
                    Button("Add in centre") { addCentreAnnotation() }
                    Button("Undo") { document.undo() }
                        .keyboardShortcut("z", modifiers: .command)
                        .disabled(!document.canUndo)
                    Button("Redo") { document.redo() }
                        .keyboardShortcut("z", modifiers: [.command, .shift])
                        .disabled(!document.canRedo)
                    Button("Delete selected") { document.deleteSelected() }
                        .disabled(document.selectedID == nil)
                }
                Text("Drag the dots to reshape what is selected. Arrow keys move, Option+arrows resize, [ and ] select, Delete removes.").hint()
                if let error { Text(error).hint(.orange) }
            }
            .glides(with: tool == .text)
        } actions: {
            DoneButton("Copy image") { try await copyOutput() }
                .keyboardShortcut("c", modifiers: .command)
                .disabled(image == nil)
            Button("Save copy") { save() }
                .buttonStyle(.toolPrimary)
                .keyboardShortcut("s", modifiers: .command)
                .disabled(image == nil)
        }
        .asksBeforeDiscarding(document.annotations != saved)
        .onAppear { tool = lastTool }
        // A new picture has nothing to select, so that one isn't worth coming back to.
        .onChange(of: tool) { if tool != .select { lastTool = tool } }
        .task {
            guard image == nil else { return }
            do { image = try await loadImageAsync(url, fullSize: true) }
            catch { self.error = error.localizedDescription }
        }
    }

    private func addCentreAnnotation() {
        let kind = tool == .select ? .box : tool
        let centre = CGPoint(x: 0.5, y: 0.5)
        document.beginInteraction()
        var annotation = document.make(kind, at: centre, colorHex: colorHex, width: lineWidth, text: textToPlace)
        switch kind {
        case .freehand:
            annotation.start = CGPoint(x: 0.45, y: 0.5)
            annotation.end = CGPoint(x: 0.55, y: 0.5)
            annotation.points = [annotation.start, CGPoint(x: 0.5, y: 0.45), annotation.end]
        case .text, .step:
            break
        default:
            annotation.start = CGPoint(x: 0.45, y: 0.45)
            annotation.end = CGPoint(x: 0.55, y: 0.55)
        }
        document.insert(annotation)
        document.endInteraction()
    }

    private func renderFull() async throws -> CGImage {
        guard let image else { throw ToolError("The image is still loading.") }
        let annotations = document.annotations
        return try await Task.detached(priority: .userInitiated) {
            try AnnotationRenderer.render(image, annotations: annotations)
        }.value
    }

    private func copyOutput() async throws {
        let copied = document.annotations
        try copyImage(try await renderFull())
        saved = copied
    }

    private func save() {
        // The picture on screen, not the file: it may have changed since, and a cover would then miss what it hides
        guard let image else { return }
        let annotations = document.annotations
        saveTool("Save annotations") { _ in
            let rendered = try AnnotationRenderer.render(image, annotations: annotations)
            let strip = annotations.contains { $0.kind == .redact }
            let destination = try await saveEdited(rendered, source: url, suffix: "annotated", stripMetadata: strip)
            return JobResult(message: "Annotated image saved", urls: [destination])
        }
    }
}

struct RedactToolView: View {
    @Environment(\.saveTool) private var saveTool
    let url: URL
    @State private var image: CGImage?
    @State private var regions: [RedactionRegion]
    @State private var selectedRedactionID: UUID?
    @State private var style = RedactionStyle.solid
    @State private var saved: [RedactionRegion]
    @State private var error: String?

    init(url: URL, initialImage: CGImage? = nil, initialRegions: [RedactionRegion] = []) {
        self.url = url
        _image = State(initialValue: initialImage)
        _saved = State(initialValue: initialRegions)
        _regions = State(initialValue: initialRegions)
    }

    private var activeRegions: [RedactionRegion] { regions.filter(\.enabled) }

    var body: some View {
        ToolLayout {
            HStack(spacing: 0) {
                if let image {
                    RedactionCanvasView(image: image, regions: $regions, selectedID: $selectedRedactionID, defaultStyle: style)
                        .accessibilityLabel("Redaction editor")
                } else {
                    ImagePreview(image: nil, message: "Loading image…")
                }
                Divider()
                RedactionList(regions: $regions)
                    .frame(width: 245)
            }
        } controls: {
            VStack(alignment: .leading, spacing: 10) {
                FlowRow {
                    SlidingPicker(title: "New boxes", selection: $style, options: RedactionStyle.allCases.map { ($0, $0.title) })
                    Button("Add area") { addCentreRegion() }
                }
                Text("Drag to cover details, or drag a corner or edge to resize. Arrow keys move, Option+arrows resize, [ and ] select.").hint()
                if let error { Text(error).hint(.orange) }
            }
        } actions: {
            DoneButton("Copy redacted image") { try await copyOutput() }
                .keyboardShortcut("c", modifiers: .command)
                .disabled(activeRegions.isEmpty)
            Button("Save copy") { save() }
                .buttonStyle(.toolPrimary)
                .keyboardShortcut("s", modifiers: .command)
                .disabled(activeRegions.isEmpty)
        }
        .asksBeforeDiscarding(regions != saved)
        .task {
            guard image == nil else { return }
            do { image = try await loadImageAsync(url, fullSize: true) }
            catch { self.error = error.localizedDescription }
        }
    }

    private func addCentreRegion() {
        let region = RedactionRegion(rect: CGRect(x: 0.35, y: 0.35, width: 0.3, height: 0.3),
                                     kind: .manual, text: "Manual", style: style)
        regions.append(region)
        selectedRedactionID = region.id
    }

    private func renderFull() async throws -> CGImage {
        guard let image else { throw ToolError("The image is still loading.") }
        let active = activeRegions
        return try await Task.detached(priority: .userInitiated) {
            try RedactionEngine.apply(image, regions: active)
        }.value
    }

    private func copyOutput() async throws {
        let copied = regions
        try copyImage(try await renderFull())
        saved = copied
    }

    private func save() {
        guard let image else { return }
        let active = activeRegions
        saveTool("Redact image") { _ in
            let rendered = try RedactionEngine.apply(image, regions: active)
            let destination = try await saveEdited(rendered, source: url, suffix: "redacted", stripMetadata: true)
            return JobResult(message: "Redacted image saved", urls: [destination])
        }
    }
}

struct RedactionList: View {
    @Binding var regions: [RedactionRegion]

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Areas").font(.headline).padding(.top, 12)
            if regions.isEmpty {
                Text("No areas yet")
                    .foregroundStyle(.secondary)
                    .padding(.top, 8)
            } else {
                List {
                    ForEach($regions) { $region in
                        VStack(alignment: .leading, spacing: 5) {
                            HStack {
                                Toggle(region.kind.title, isOn: $region.enabled)
                                    .accessibilityLabel("Use \(region.kind.title) area")
                                Spacer()
                                Button("Delete") { regions.removeAll { $0.id == region.id } }
                            }
                            if !region.text.isEmpty, region.text != region.kind.title {
                                Text(region.text).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                            }
                            SlidingPicker(title: "Style", selection: $region.style, options: RedactionStyle.allCases.map { ($0, $0.title) }, showsTitle: false)
                        }
                        .padding(.vertical, 3)
                    }
                }
                .scrollContentBackground(.hidden)
                .buttonStyle(.tool)
                .controlSize(.small)
                if regions.contains(where: { $0.enabled && $0.style != .solid }) {
                    Text("Blurred or pixelated text can sometimes be worked out. Use \(RedactionStyle.solid.title) for anything private.")
                        .hint(.orange)
                        .padding(.bottom, 10)
                }
            }
        }
        .frame(maxHeight: .infinity, alignment: .top)
        .padding(.horizontal, 10)
        .glides(with: regions.map(\.id))
    }
}

struct ShareSafelyToolView: View {
    @Environment(\.saveTool) private var saveTool
    let url: URL
    @State private var image: CGImage?
    @State private var regions: [RedactionRegion]
    @State private var selectedRedactionID: UUID?
    @State private var style = RedactionStyle.solid
    @State private var analyzing = false
    @State private var didAnalyze = false
    @State private var scanFailed = false
    @State private var saved: [RedactionRegion]
    @State private var error: String?

    init(url: URL, initialImage: CGImage? = nil, initialRegions: [RedactionRegion] = []) {
        self.url = url
        _image = State(initialValue: initialImage)
        _saved = State(initialValue: initialRegions)
        _regions = State(initialValue: initialRegions)
        _didAnalyze = State(initialValue: !initialRegions.isEmpty)
    }

    private var activeRegions: [RedactionRegion] { regions.filter(\.enabled) }
    private var canExport: Bool { image != nil && !analyzing && (!scanFailed || !activeRegions.isEmpty) }

    var body: some View {
        ToolLayout {
            HStack(spacing: 0) {
                if let image {
                    RedactionCanvasView(image: image, regions: $regions, selectedID: $selectedRedactionID, defaultStyle: style)
                        .accessibilityLabel("Share Safely editor")
                } else {
                    ImagePreview(image: nil, message: "Loading image…")
                }
                Divider()
                RedactionList(regions: $regions)
                    .frame(width: 275)
            }
        } controls: {
            VStack(alignment: .leading, spacing: 10) {
                if analyzing {
                    HStack {
                        ProgressView().controlSize(.small)
                        Text("Looking for private details")
                    }
                } else if scanFailed {
                    Text(error ?? "The check failed, so nothing was verified.").hint(.orange)
                } else {
                    Text(Self.foundText(regions))
                        .fixedSize(horizontal: false, vertical: true)
                    Text("The check can miss things, so look over the image yourself.").hint()
                }
                FlowRow {
                    SlidingPicker(title: "New boxes", selection: $style, options: RedactionStyle.allCases.map { ($0, $0.title) })
                    Button("Add area") { addCentreRegion() }
                    DoneButton("Scan again", done: "Scanned") {
                        await analyze(force: true)
                        if scanFailed { throw CancellationError() } // the reason is already shown above
                    }
                }
                Text("Drag a corner or edge to resize. Arrow keys move, Option+arrows resize, [ and ] select.").hint()
                if let error, !scanFailed { Text(error).hint(.orange) }
            }
            .glides(with: analyzing)
        } actions: {
            DoneButton(scanFailed ? "Copy redacted image" : "Copy safe image") { try await copyOutput() }
                .keyboardShortcut("c", modifiers: .command)
                .disabled(!canExport)
            Button(scanFailed ? "Save redacted copy" : "Save safe copy") { save() }
                .buttonStyle(.toolPrimary)
                .keyboardShortcut("s", modifiers: .command)
                .disabled(!canExport)
        }
        .asksBeforeDiscarding(regions != saved)
        .task { await analyze() }
    }

    static func foundText(_ regions: [RedactionRegion]) -> String {
        let found = regions.filter { $0.kind != .manual }.count
        if found == 0 { return "No private details found. The copy still leaves out location and camera info." }
        return found == 1 ? "1 possible detail found" : "\(found) possible details found"
    }

    private func analyze(force: Bool = false) async {
        guard force || !didAnalyze else { return }
        analyzing = true
        didAnalyze = true
        do {
            let loaded: CGImage
            if let image { loaded = image } else { loaded = try await loadImageAsync(url, fullSize: true) }
            image = loaded
            let found = try await Task.detached(priority: .userInitiated) { try PrivacyAnalyzer.analyze(loaded) }.value
            let untouched = regions == saved
            regions.append(contentsOf: found.filter { incoming in
                !regions.contains(where: { $0.rect == incoming.rect && $0.kind == incoming.kind })
            })
            if untouched { saved = regions } // what the scan finds is not the person's own work
            scanFailed = false
            error = nil
        } catch {
            scanFailed = true
            self.error = "The check failed, so nothing was verified. \(error.localizedDescription)"
        }
        analyzing = false
    }

    private func addCentreRegion() {
        let region = RedactionRegion(rect: CGRect(x: 0.35, y: 0.35, width: 0.3, height: 0.3),
                                     kind: .manual, text: "Manual", style: style)
        regions.append(region)
        selectedRedactionID = region.id
    }

    private func renderFull() async throws -> CGImage {
        guard let image else { throw ToolError("The image is still loading.") }
        let active = activeRegions
        return try await Task.detached(priority: .userInitiated) {
            try RedactionEngine.apply(image, regions: active)
        }.value
    }

    private func copyOutput() async throws {
        let copied = regions
        try copyImage(try await renderFull())
        saved = copied
    }

    private func save() {
        guard let image else { return }
        let active = activeRegions
        let failed = scanFailed
        saveTool("Share safely") { _ in
            let rendered = try RedactionEngine.apply(image, regions: active)
            let destination = try await saveEdited(rendered, source: url, suffix: "safe", stripMetadata: true)
            return JobResult(message: failed ? "Redacted copy saved" : "Safe copy saved", urls: [destination])
        }
    }
}
