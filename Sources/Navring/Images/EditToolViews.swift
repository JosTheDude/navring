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

private func cropTransformed(_ image: CGImage, rotation: Int, flipHorizontal: Bool, flipVertical: Bool) throws -> CGImage {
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
    @Environment(\.closeTool) private var closeTool
    let url: URL
    @State private var baseImage: CGImage?
    @State private var displayImage: CGImage?
    @StateObject private var document = CropDocument()
    @State private var aspect = CropAspect.free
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
                HStack {
                    Picker("Ratio", selection: $aspect) {
                        ForEach(CropAspect.allCases) { Text($0.title).tag($0) }
                    }
                    .frame(width: 250)
                    Button("Rotate right") { rotate() }
                    Button("Flip horizontal") { flip(horizontal: true) }
                    Button("Flip vertical") { flip(horizontal: false) }
                    Button("Reset crop") { document.resetCrop() }
                }
                if let error { Text(error).foregroundStyle(.orange) }
                Text("Drag inside the picture to move the crop, or drag a corner to resize it.")
                    .foregroundStyle(.secondary)
            }
        } actions: {
            Button("Copy cropped image") { copyOutput() }
                .keyboardShortcut("c", modifiers: .command)
            Button("Save copy") { save() }
                .keyboardShortcut("s", modifiers: .command)
        }
        .task { await load() }
        .onExitCommand { closeTool() }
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
        Task {
            displayImage = try? await transformed(baseImage)
            document.resetCrop()
        }
    }

    private func rotate() {
        document.rotation = (document.rotation + 1) % 4
        refreshTransform()
    }

    private func flip(horizontal: Bool) {
        if horizontal { document.flipHorizontal.toggle() } else { document.flipVertical.toggle() }
        refreshTransform()
    }

    private func renderFull() async throws -> CGImage {
        let rotation = document.rotation, horizontal = document.flipHorizontal, vertical = document.flipVertical, crop = document.cropRect
        return try await Task.detached(priority: .userInitiated) {
            var image = try ImageEngine.load(url)
            image = try cropTransformed(image, rotation: rotation, flipHorizontal: horizontal, flipVertical: vertical)
            return try ImageEngine.cropped(image, normalizedTopLeftRect: crop)
        }.value
    }

    private func copyOutput() {
        Task {
            do { copyImage(try await renderFull()) }
            catch { Jobs.fail(error.localizedDescription) }
        }
    }

    private func save() {
        let rotation = document.rotation, horizontal = document.flipHorizontal, vertical = document.flipVertical, crop = document.cropRect
        Jobs.run("Crop image") { _ in
            var image = try ImageEngine.load(url)
            image = try cropTransformed(image, rotation: rotation, flipHorizontal: horizontal, flipVertical: vertical)
            let cropped = try ImageEngine.cropped(image, normalizedTopLeftRect: crop)
            let destination = try await saveEdited(cropped, source: url, suffix: "cropped", stripMetadata: false)
            return JobResult(message: "Crop saved", urls: [destination])
        }
        closeTool()
    }
}

struct AnnotateToolView: View {
    @Environment(\.closeTool) private var closeTool
    let url: URL
    @State private var image: CGImage?
    @StateObject private var document: AnnotationDocument
    @State private var tool = AnnotationKind.arrow
    @State private var color = Color.red
    @State private var lineWidth = 5.0
    @State private var textToPlace = "Text"
    @State private var error: String?

    init(url: URL, initialImage: CGImage? = nil, initialAnnotations: [Annotation] = []) {
        self.url = url
        _image = State(initialValue: initialImage)
        _document = StateObject(wrappedValue: AnnotationDocument(annotations: initialAnnotations))
    }

    var body: some View {
        ToolLayout {
            if let image {
                AnnotationCanvasView(image: image, document: document, tool: $tool,
                                     colorHex: hexString(for: color), lineWidth: lineWidth, textToPlace: textToPlace)
                    .accessibilityLabel("Annotation editor")
            } else {
                ImagePreview(image: nil, message: "Loading image…")
            }
        } controls: {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 12) {
                    Picker("Tool", selection: $tool) {
                        ForEach(AnnotationKind.allCases) { kind in
                            Label(kind.title, systemImage: kind.symbol).tag(kind)
                        }
                    }
                    .frame(width: 185)
                    ColorPicker("Colour", selection: $color)
                    HStack {
                        Text("Width")
                        Slider(value: $lineWidth, in: 2...20).frame(width: 120).accessibilityLabel("Annotation width")
                    }
                    if tool == .text {
                        TextField("Text", text: $textToPlace)
                            .frame(width: 170)
                            .accessibilityLabel("Text to place")
                    }
                }
                HStack {
                    Button("Undo") { document.undo() }
                        .keyboardShortcut("z", modifiers: .command)
                        .disabled(!document.canUndo)
                    Button("Redo") { document.redo() }
                        .keyboardShortcut("z", modifiers: [.command, .shift])
                        .disabled(!document.canRedo)
                    Button("Delete selected") { document.deleteSelected() }
                        .disabled(document.selectedID == nil)
                    Spacer()
                    Text("Choose Select to move or delete annotations.")
                        .foregroundStyle(.secondary)
                }
                if let error { Text(error).foregroundStyle(.orange) }
            }
        } actions: {
            Button("Copy image") { copyOutput() }
                .keyboardShortcut("c", modifiers: .command)
                .disabled(image == nil)
            Button("Save copy") { save() }
                .keyboardShortcut("s", modifiers: .command)
                .disabled(image == nil)
        }
        .task {
            guard image == nil else { return }
            do { image = try await loadImageAsync(url) }
            catch { self.error = error.localizedDescription }
        }
        .onExitCommand { closeTool() }
    }

    private func renderFull() async throws -> CGImage {
        let annotations = document.annotations
        return try await Task.detached(priority: .userInitiated) {
            let source = try ImageEngine.load(url)
            return try AnnotationRenderer.render(source, annotations: annotations)
        }.value
    }

    private func copyOutput() {
        Task {
            do { copyImage(try await renderFull()) }
            catch { Jobs.fail(error.localizedDescription) }
        }
    }

    private func save() {
        let annotations = document.annotations
        Jobs.run("Save annotations") { _ in
            let source = try ImageEngine.load(url)
            let rendered = try AnnotationRenderer.render(source, annotations: annotations)
            let strip = annotations.contains { $0.kind == .redact }
            let destination = try await saveEdited(rendered, source: url, suffix: "annotated", stripMetadata: strip)
            return JobResult(message: "Annotated image saved", urls: [destination])
        }
        closeTool()
    }
}

struct RedactToolView: View {
    @Environment(\.closeTool) private var closeTool
    let url: URL
    @State private var image: CGImage?
    @State private var regions: [RedactionRegion]
    @State private var style = RedactionStyle.solid
    @State private var error: String?

    init(url: URL, initialImage: CGImage? = nil, initialRegions: [RedactionRegion] = []) {
        self.url = url
        _image = State(initialValue: initialImage)
        _regions = State(initialValue: initialRegions)
    }

    private var activeRegions: [RedactionRegion] { regions.filter(\.enabled) }

    var body: some View {
        ToolLayout {
            HStack(spacing: 0) {
                if let image {
                    RedactionCanvasView(image: image, regions: $regions, defaultStyle: style)
                        .accessibilityLabel("Redaction editor")
                } else {
                    ImagePreview(image: nil, message: "Loading image…")
                }
                Divider()
                RedactionList(regions: $regions)
                    .frame(width: 245)
            }
        } controls: {
            HStack {
                Picker("New boxes", selection: $style) {
                    ForEach(RedactionStyle.allCases) { Text($0.title).tag($0) }
                }
                .frame(width: 210)
                Text("Drag over anything that must not survive. Solid is safest.")
                    .foregroundStyle(.secondary)
                if let error { Text(error).foregroundStyle(.orange) }
            }
        } actions: {
            Button("Copy redacted image") { copyOutput() }
                .keyboardShortcut("c", modifiers: .command)
                .disabled(activeRegions.isEmpty)
            Button("Save copy") { save() }
                .keyboardShortcut("s", modifiers: .command)
                .disabled(activeRegions.isEmpty)
        }
        .task {
            guard image == nil else { return }
            do { image = try await loadImageAsync(url) }
            catch { self.error = error.localizedDescription }
        }
        .onExitCommand { closeTool() }
    }

    private func renderFull() async throws -> CGImage {
        let active = activeRegions
        return try await Task.detached(priority: .userInitiated) {
            let source = try ImageEngine.load(url)
            return try RedactionEngine.apply(source, regions: active)
        }.value
    }

    private func copyOutput() {
        Task {
            do { copyImage(try await renderFull()) }
            catch { Jobs.fail(error.localizedDescription) }
        }
    }

    private func save() {
        let active = activeRegions
        Jobs.run("Redact image") { _ in
            let source = try ImageEngine.load(url)
            let rendered = try RedactionEngine.apply(source, regions: active)
            let destination = try await saveEdited(rendered, source: url, suffix: "redacted", stripMetadata: true)
            return JobResult(message: "Redacted image saved", urls: [destination])
        }
        closeTool()
    }
}

struct RedactionList: View {
    @Binding var regions: [RedactionRegion]

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Areas").font(.headline).padding(.top, 30)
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
                            Picker("Style", selection: $region.style) {
                                ForEach(RedactionStyle.allCases) { Text($0.title).tag($0) }
                            }
                            .pickerStyle(.segmented)
                            .labelsHidden()
                        }
                        .padding(.vertical, 3)
                    }
                }
            }
        }
        .padding(.horizontal, 10)
    }
}

struct ShareSafelyToolView: View {
    @Environment(\.closeTool) private var closeTool
    let url: URL
    @State private var image: CGImage?
    @State private var regions: [RedactionRegion]
    @State private var style = RedactionStyle.solid
    @State private var analyzing = false
    @State private var didAnalyze = false
    @State private var error: String?

    init(url: URL, initialImage: CGImage? = nil, initialRegions: [RedactionRegion] = []) {
        self.url = url
        _image = State(initialValue: initialImage)
        _regions = State(initialValue: initialRegions)
        _didAnalyze = State(initialValue: !initialRegions.isEmpty)
    }

    private var activeRegions: [RedactionRegion] { regions.filter(\.enabled) }

    var body: some View {
        ToolLayout {
            HStack(spacing: 0) {
                if let image {
                    RedactionCanvasView(image: image, regions: $regions, defaultStyle: style)
                        .accessibilityLabel("Share Safely editor")
                } else {
                    ImagePreview(image: nil, message: "Loading image…")
                }
                Divider()
                RedactionList(regions: $regions)
                    .frame(width: 275)
            }
        } controls: {
            HStack(spacing: 14) {
                if analyzing {
                    ProgressView().controlSize(.small)
                    Text("Looking for private details")
                } else {
                    Text(regions.isEmpty ? "No private details found. The copy still leaves out location and camera info." : "\(regions.count) possible details found")
                        .foregroundStyle(.secondary)
                }
                Picker("New boxes", selection: $style) {
                    ForEach(RedactionStyle.allCases) { Text($0.title).tag($0) }
                }
                .frame(width: 210)
                Button("Scan again") { Task { await analyze(force: true) } }
                if let error { Text(error).foregroundStyle(.orange) }
            }
        } actions: {
            Button("Copy safe image") { copyOutput() }
                .keyboardShortcut("c", modifiers: .command)
                .disabled(image == nil || analyzing)
            Button("Save safe copy") { save() }
                .keyboardShortcut("s", modifiers: .command)
                .disabled(image == nil || analyzing)
        }
        .task { await analyze() }
        .onExitCommand { closeTool() }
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
            if force { regions.append(contentsOf: found.filter { incoming in !regions.contains(where: { $0.rect == incoming.rect && $0.kind == incoming.kind }) }) }
            else { regions = found }
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
        analyzing = false
    }

    private func renderFull() async throws -> CGImage {
        let active = activeRegions
        return try await Task.detached(priority: .userInitiated) {
            let source = try ImageEngine.load(url)
            return try RedactionEngine.apply(source, regions: active)
        }.value
    }

    private func copyOutput() {
        Task {
            do { copyImage(try await renderFull()) }
            catch { Jobs.fail(error.localizedDescription) }
        }
    }

    private func save() {
        let active = activeRegions
        Jobs.run("Share safely") { _ in
            let source = try ImageEngine.load(url)
            let rendered = try RedactionEngine.apply(source, regions: active)
            let destination = try await saveEdited(rendered, source: url, suffix: "safe", stripMetadata: true)
            return JobResult(message: "Safe copy saved", urls: [destination])
        }
        closeTool()
    }
}
