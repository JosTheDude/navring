import AppKit
import PDFKit
import SwiftUI
import UniformTypeIdentifiers

private struct ReorderDropDelegate<Item: Equatable>: DropDelegate {
    @Binding var items: [Item]
    @Binding var dragging: Item?
    let item: Item

    func dropEntered(_ info: DropInfo) {
        guard let dragging, dragging != item,
              let from = items.firstIndex(of: dragging), let to = items.firstIndex(of: item) else { return }
        let move = { items.move(fromOffsets: IndexSet(integer: from), toOffset: to > from ? to + 1 : to) }
        if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            move()
        } else {
            withAnimation(.easeOut(duration: 0.15), move)
        }
    }

    func performDrop(info: DropInfo) -> Bool {
        dragging = nil
        return true
    }
}

struct MergePDFView: View {
    @State var urls: [URL]
    let password: String?
    @Environment(\.closeTool) private var close
    @State private var selection: URL?
    @State private var dragging: URL?

    var body: some View {
        ToolLayout {
            List(selection: $selection) {
                ForEach(urls, id: \.self) { url in
                    HStack(spacing: 10) {
                        Image(systemName: "doc.text")
                            .foregroundStyle(.secondary)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(url.lastPathComponent).lineLimit(1)
                            Text(url.deletingLastPathComponent().path).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                        }
                        Spacer()
                        if selection == url {
                            HStack(spacing: 4) {
                                Button { move(url, by: -1) } label: { Image(systemName: "chevron.up") }
                                    .help("Move up").keyboardShortcut(.upArrow, modifiers: .command)
                                    .accessibilityLabel("Move \(url.lastPathComponent) up")
                                Button { move(url, by: 1) } label: { Image(systemName: "chevron.down") }
                                    .help("Move down").keyboardShortcut(.downArrow, modifiers: .command)
                                    .accessibilityLabel("Move \(url.lastPathComponent) down")
                            }
                            .controlSize(.small)
                        }
                    }
                    .padding(.vertical, 4)
                    .contentShape(Rectangle())
                    .onTapGesture { selection = url }
                    .onDrag {
                        dragging = url
                        return NSItemProvider(object: url.path as NSString)
                    }
                    .onDrop(of: [UTType.text], delegate: ReorderDropDelegate(items: $urls, dragging: $dragging, item: url))
                    .accessibilityLabel("PDF \(urls.firstIndex(of: url).map { $0 + 1 } ?? 1) of \(urls.count), \(url.lastPathComponent)")
                }
            }
            .scrollContentBackground(.hidden)
        } controls: {
            Text("Pages follow this order. Drag to change it, or select one and press Command-Up or Command-Down.")
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        } actions: {
            Button("Cancel", role: .cancel) { close() }
            Button("Merge copy") { merge() }.keyboardShortcut(.defaultAction)
        }
        .onExitCommand { close() }
    }

    private func move(_ url: URL, by offset: Int) {
        guard let index = urls.firstIndex(of: url) else { return }
        let target = index + offset
        guard target >= 0, target < urls.count else { return }
        urls.swapAt(index, target)
    }

    private func merge() {
        let destination = Output.sibling(of: urls[0], suffix: "merged")
        let ordered = urls
        Jobs.run("Merging PDFs") { progress in
            try PDFEngine.merge(ordered, destination: destination, password: password, progress: progress)
            return JobResult(message: "Merged \(ordered.count) PDFs", urls: [destination])
        }
        close()
    }
}

struct PDFOrganizePageModel: Identifiable, Equatable {
    let id = UUID()
    var sourceIndex: Int
    var rotation: Int
    var thumbnail: NSImage?

    static func == (lhs: Self, rhs: Self) -> Bool { lhs.id == rhs.id }
}

struct OrganizePDFView: View {
    let source: URL
    let password: String?
    @State var document: PDFDocument
    @Environment(\.closeTool) private var close
    @State private var pages: [PDFOrganizePageModel]
    @State private var selection: UUID?
    @State private var dragging: PDFOrganizePageModel?

    init(source: URL, password: String?, document: PDFDocument) {
        self.source = source
        self.password = password
        self.document = document
        _pages = State(initialValue: (0..<document.pageCount).map { index in
            PDFOrganizePageModel(sourceIndex: index, rotation: 0,
                                 // The rest are drawn as they scroll into view, so a long PDF opens at once
                                 thumbnail: index < 24 ? Self.thumbnail(document, index) : nil)
        })
    }

    var body: some View {
        ToolLayout {
            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 132), spacing: 14)], spacing: 14) {
                    ForEach(pages) { page in
                        VStack(spacing: 7) {
                            ZStack {
                                RoundedRectangle(cornerRadius: 8).fill(.white)
                                if let image = page.thumbnail {
                                    Image(nsImage: image)
                                        .resizable()
                                        .scaledToFit()
                                        .rotationEffect(.degrees(Double(page.rotation)))
                                        .padding(4)
                                }
                                if page.rotation != 0 {
                                    Text("rotated").font(.caption2.weight(.medium)).padding(4)
                                        .background(.black.opacity(0.62), in: Capsule()).foregroundStyle(.white)
                                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                                        .padding(5)
                                }
                            }
                            .frame(width: 124, height: 168)
                            .overlay(RoundedRectangle(cornerRadius: 8).stroke(selection == page.id ? Color.accentColor : .black.opacity(0.15), lineWidth: selection == page.id ? 3 : 1))
                            Text("Page \(page.sourceIndex + 1)").font(.caption)
                        }
                        .contentShape(Rectangle())
                        .onTapGesture { selection = page.id }
                        .onAppear {
                            if page.thumbnail == nil, let index = pages.firstIndex(of: page) {
                                pages[index].thumbnail = Self.thumbnail(document, page.sourceIndex)
                            }
                        }
                        .onDrag {
                            dragging = page
                            return NSItemProvider(object: page.id.uuidString as NSString)
                        }
                        .onDrop(of: [UTType.text], delegate: ReorderDropDelegate(items: $pages, dragging: $dragging, item: page))
                        .accessibilityLabel("Page \(page.sourceIndex + 1)")
                        .accessibilityHint("Drag to reorder, or select and use the controls below")
                    }
                }
                .padding(16)
            }
        } controls: {
            VStack(alignment: .leading, spacing: 7) {
                HStack(spacing: 10) {
                    Text("\(pages.count) pages")
                    Spacer()
                    Button("Move left") { moveSelected(by: -1) }.keyboardShortcut(.leftArrow, modifiers: .command).disabled(selection == nil)
                    Button("Move right") { moveSelected(by: 1) }.keyboardShortcut(.rightArrow, modifiers: .command).disabled(selection == nil)
                    Button("Rotate right") { rotateSelected() }.keyboardShortcut("r", modifiers: .command).disabled(selection == nil)
                    Button("Delete page", role: .destructive) { deleteSelected() }.keyboardShortcut(.delete, modifiers: []).disabled(selection == nil || pages.count <= 1)
                }
                Text("Select a thumbnail, then drag it or use the buttons. Command-Left and Command-Right also reorder.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        } actions: {
            Button("Cancel", role: .cancel) { close() }
            Button("Save copy") { save() }.keyboardShortcut(.defaultAction)
        }
        .onExitCommand { close() }
    }

    private static func thumbnail(_ document: PDFDocument, _ index: Int) -> NSImage? {
        document.page(at: index)?.thumbnail(of: CGSize(width: 144, height: 188), for: .cropBox)
    }

    private func selectedIndex() -> Int? {
        guard let selection else { return nil }
        return pages.firstIndex { $0.id == selection }
    }

    private func moveSelected(by offset: Int) {
        guard let index = selectedIndex() else { return }
        let target = index + offset
        guard target >= 0, target < pages.count else { return }
        pages.swapAt(index, target)
    }

    private func rotateSelected() {
        guard let index = selectedIndex() else { return }
        pages[index].rotation = PDFGeometry.normalizedRotation(pages[index].rotation + 90)
    }

    private func deleteSelected() {
        guard pages.count > 1, let index = selectedIndex() else { return }
        pages.remove(at: index)
        selection = pages.indices.contains(index) ? pages[index].id : pages.last?.id
    }

    private func save() {
        let destination = Output.sibling(of: source, suffix: "organized")
        let edits = pages.map { PDFOrganizePage(sourceIndex: $0.sourceIndex, rotation: $0.rotation) }
        Jobs.run("Organizing PDF") { _ in
            try PDFEngine.organize(source, pages: edits, destination: destination, password: password)
            return JobResult(message: "Saved organized copy", urls: [destination])
        }
        close()
    }
}

struct SplitPDFView: View {
    let source: URL
    let password: String?
    let pageCount: Int
    @Environment(\.closeTool) private var close
    @State private var mode = 0
    @State private var everyN = 2
    @State private var ranges = ""
    @State private var chosen = ""

    var body: some View {
        ToolLayout {
            VStack(alignment: .leading, spacing: 18) {
                Picker("Split by", selection: $mode) {
                    Text("Every page").tag(0)
                    Text("Every few pages").tag(1)
                    Text("Ranges").tag(2)
                    Text("Pages I choose").tag(3)
                }
                .pickerStyle(.segmented)

                Group {
                    switch mode {
                    case 0:
                        Text("Makes one PDF for each of the \(pageCount) pages.")
                    case 1:
                        Stepper("Every \(everyN) pages", value: $everyN, in: 1...max(1, pageCount))
                    case 2:
                        VStack(alignment: .leading, spacing: 6) {
                            TextField("1-3, 5, 7-9", text: $ranges).textFieldStyle(.roundedBorder)
                            Text("Use commas between ranges. Page numbers start at 1.").font(.caption).foregroundStyle(.secondary)
                        }
                    default:
                        VStack(alignment: .leading, spacing: 6) {
                            TextField("1, 3, 8", text: $chosen).textFieldStyle(.roundedBorder)
                            Text("Extracts the pages into one PDF.").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
                .frame(maxWidth: 430, alignment: .leading)
                Spacer()
            }
            .padding(28)
        } controls: {
            Text("The original stays untouched. Groups are written into a new folder next to it.")
                .font(.callout).foregroundStyle(.secondary)
        } actions: {
            Button("Cancel", role: .cancel) { close() }
            Button("Split copy") { split() }.keyboardShortcut(.defaultAction)
        }
        .onExitCommand { close() }
    }

    private func split() {
        let splitMode: PDFSplitMode
        switch mode {
        case 0: splitMode = .everyPage
        case 1: splitMode = .everyN(everyN)
        case 2: splitMode = .ranges(ranges)
        default: splitMode = .choose(chosen.split(separator: ",").compactMap { Int($0.trimmingCharacters(in: .whitespaces)) })
        }
        Jobs.run("Splitting PDF") { progress in
            let urls = try PDFEngine.split(source, mode: splitMode, password: password, progress: progress)
            return JobResult(message: urls.count == 1 ? "Saved extracted pages" : "Split into \(urls.count) PDFs", urls: urls)
        }
        close()
    }
}

struct CompressPDFView: View {
    let sources: [URL]
    let password: String?
    @Environment(\.closeTool) private var close
    @State private var quality = PDFCompressQuality.balanced

    var body: some View {
        ToolLayout {
            VStack(alignment: .leading, spacing: 14) {
                Picker("Quality", selection: $quality) {
                    ForEach(PDFCompressQuality.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                .pickerStyle(.radioGroup)
                Text(qualityText).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                Spacer()
            }
            .padding(28)
        } controls: {
            Text("Text stays selectable. If a copy would be larger, nothing is saved.")
                .font(.callout).foregroundStyle(.secondary)
        } actions: {
            Button("Cancel", role: .cancel) { close() }
            Button("Compress copy") { compress() }.keyboardShortcut(.defaultAction)
        }
        .onExitCommand { close() }
    }

    private var qualityText: String {
        switch quality {
        case .high: "Recompresses pictures while keeping the most detail."
        case .balanced: "Recompresses pictures and limits them to a screen-friendly resolution."
        case .smallest: "Uses the strongest compression. Pages that are only scans may be rasterised at a lower resolution."
        }
    }

    private func compress() {
        let selectedQuality = quality
        Jobs.run("Compressing PDFs") { progress in
            var outputs: [URL] = []
            var skipped: [String] = []
            for (index, source) in sources.enumerated() {
                let destination = Output.sibling(of: source, suffix: "compressed")
                do {
                    try PDFEngine.compress(source, destination: destination, quality: selectedQuality, password: password) { value in
                        progress((Double(index) + value) / Double(sources.count))
                    }
                    outputs.append(destination)
                } catch let error as ToolError where error.errorDescription?.contains("already as small") == true {
                    skipped.append(source.lastPathComponent)
                }
            }
            if outputs.isEmpty, !skipped.isEmpty { throw ToolError("Already as small as this tool can make it") }
            let detail = skipped.isEmpty ? nil : "Already small: \(skipped.joined(separator: ", "))"
            return JobResult(message: "Compressed \(outputs.count) PDF\(outputs.count == 1 ? "" : "s")", detail: detail, urls: outputs)
        }
        close()
    }
}

struct PageNumbersPDFView: View {
    let source: URL
    let password: String?
    @Environment(\.closeTool) private var close
    @State private var position = PDFPageNumberPosition.bottomRight
    @State private var startAt = 1

    var body: some View {
        ToolLayout {
            Form {
                Picker("Position", selection: $position) {
                    ForEach(PDFPageNumberPosition.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                Stepper("Start at \(startAt)", value: $startAt, in: 0...9999)
            }
            .formStyle(.grouped)
            .padding(10)
        } controls: {
            Text("Numbers are flattened into the new copy.").font(.callout).foregroundStyle(.secondary)
        } actions: {
            Button("Cancel", role: .cancel) { close() }
            Button("Add numbers") { save() }.keyboardShortcut(.defaultAction)
        }
        .onExitCommand { close() }
    }

    private func save() {
        let destination = Output.sibling(of: source, suffix: "numbered")
        let selectedPosition = position
        let firstNumber = startAt
        Jobs.run("Adding page numbers") { _ in
            try PDFEngine.addPageNumbers(source, destination: destination, position: selectedPosition, startAt: firstNumber, password: password)
            return JobResult(message: "Added page numbers", urls: [destination])
        }
        close()
    }
}


struct PDFStaticSignPreview: View {
    let document: PDFDocument

    var body: some View {
        ZStack {
            Color(white: 0.18)
            if let image = document.page(at: 0).flatMap({ PDFRenderer.image(of: $0, dpi: 144) }) {
                Image(nsImage: image)
                    .resizable()
                    .scaledToFit()
                    .padding(18)
                    .shadow(color: .black.opacity(0.35), radius: 12, x: 0, y: 5)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct SignPDFView: View {
    let source: URL
    let password: String?
    let document: PDFDocument
    let useStaticPreview: Bool
    @Environment(\.closeTool) private var close
    @StateObject private var controller = SignEditorController()
    @State private var ink: SignatureInk
    @State private var draft = SignatureInk(strokes: [])
    @State private var editingSignature: Bool
    @State private var customText = ""
    @State private var problem: String?

    init(source: URL, password: String?, document: PDFDocument, initialInk: SignatureInk? = nil, useStaticPreview: Bool = false) {
        self.source = source
        self.password = password
        self.document = document
        self.useStaticPreview = useStaticPreview
        let stored = initialInk ?? (useStaticPreview ? SignatureInk(strokes: []) : SignatureStore.load() ?? SignatureInk(strokes: []))
        _ink = State(initialValue: stored)
        _editingSignature = State(initialValue: stored.isEmpty)
    }

    var body: some View {
        ToolLayout {
            if useStaticPreview {
                PDFStaticSignPreview(document: document)
            } else {
                PDFPlacementEditor(document: document, controller: controller)
            }
        } controls: {
            VStack(alignment: .leading, spacing: 10) {
                if editingSignature {
                    HStack(alignment: .top, spacing: 14) {
                        SignatureCapture(ink: $draft)
                            .frame(width: 280, height: 112)
                            .accessibilityLabel("Draw your signature")
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Draw your signature once").font(.headline)
                            Text("It is stored on this Mac with owner-only permissions.")
                                .font(.caption).foregroundStyle(.secondary)
                            HStack {
                                Button("Clear") { draft = SignatureInk(strokes: []) }
                                Button("Keep signature") { keepSignature() }.disabled(draft.isEmpty)
                            }
                        }
                        Spacer()
                    }
                } else {
                    HStack(spacing: 12) {
                        Image(nsImage: PDFSignEngine.image(of: ink, size: CGSize(width: 126, height: 50)))
                            .resizable().scaledToFit().frame(width: 126, height: 50)
                            .background(.white, in: RoundedRectangle(cornerRadius: 6))
                        Button("Add signature") { controller.add(.signature, ink: ink) }
                        Button("Redraw") { editingSignature = true; draft = SignatureInk(strokes: []) }
                        Divider().frame(height: 22)
                        TextField("Text to add", text: $customText)
                            .textFieldStyle(.roundedBorder).frame(width: 150)
                        Button("Add text") { controller.add(.text, ink: ink, text: customText) }.disabled(customText.trimmingCharacters(in: .whitespaces).isEmpty)
                        Button("Add date") { controller.add(.date, ink: ink, text: Date().formatted(date: .abbreviated, time: .omitted)) }
                        Button("Add tick") { controller.add(.tick, ink: ink) }
                    }
                    HStack(spacing: 10) {
                        Button { controller.movePage(by: -1) } label: { Image(systemName: "chevron.left") }
                            .accessibilityLabel("Previous page")
                            .disabled(!controller.canGoToPreviousPage)
                        Text(controller.pageLabel).font(.caption).monospacedDigit()
                        Button { controller.movePage(by: 1) } label: { Image(systemName: "chevron.right") }
                            .accessibilityLabel("Next page")
                            .disabled(!controller.canGoToNextPage)
                        Divider().frame(height: 18)
                        Button("Smaller") { controller.resizeSelection(factor: 0.85) }.disabled(!controller.canDeleteSelection)
                        Button("Larger") { controller.resizeSelection(factor: 1.18) }.disabled(!controller.canDeleteSelection)
                        Button("Delete selected") { controller.deleteSelection() }.disabled(!controller.canDeleteSelection)
                        Text("Drag items to place them. Click form fields to fill them.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                if let problem { Text(problem).font(.caption).foregroundStyle(.orange) }
            }
        } actions: {
            Button("Cancel", role: .cancel) { close() }
            Button("Save signed copy") { save() }.keyboardShortcut(.defaultAction)
        }
        .onExitCommand { close() }
        .onAppear {
            if useStaticPreview {
                controller.pageLabel = document.pageCount > 0 ? "Page 1 of \(document.pageCount)" : "No pages"
                controller.canGoToPreviousPage = false
                controller.canGoToNextPage = document.pageCount > 1
            }
        }
    }

    private func keepSignature() {
        do {
            try SignatureStore.save(draft)
            ink = draft
            editingSignature = false
            problem = nil
        } catch {
            problem = "The signature could not be stored."
        }
    }

    private func save() {
        let placements = controller.placements()
        let hasForm = (0..<document.pageCount).contains { index in
            document.page(at: index)?.annotations.contains { $0.type == "Widget" } == true
        }
        guard !placements.isEmpty || hasForm else {
            problem = "Place a signature, text, date or tick first."
            return
        }
        guard let editedData = document.dataRepresentation() else {
            problem = "The edited PDF could not be prepared."
            return
        }
        let destination = Output.sibling(of: source, suffix: "signed")
        let savedInk = ink
        Jobs.run("Signing PDF") { _ in
            let editedDocument = PDFDocument(data: editedData)
            try PDFSignEngine.sign(source, destination: destination, placements: placements, ink: savedInk, password: password, liveDocument: editedDocument)
            return JobResult(message: "Saved signed copy", urls: [destination])
        }
        close()
    }
}

struct PasswordPDFView: View {
    enum Mode { case lock, unlock, openLocked }
    let mode: Mode
    let fileName: String
    let action: (String) -> Void
    @Environment(\.closeTool) private var close
    @State private var password = ""
    @State private var confirmation = ""
    @State private var problem: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(title).font(.title2.weight(.semibold))
            Text(message).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            SecureField("Password", text: $password).textFieldStyle(.roundedBorder).accessibilityLabel("Password")
            if mode == .lock {
                SecureField("Repeat password", text: $confirmation).textFieldStyle(.roundedBorder).accessibilityLabel("Repeat password")
            }
            if let problem { Text(problem).font(.caption).foregroundStyle(.orange) }
            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { close() }
                Button(buttonTitle) { submit() }.keyboardShortcut(.defaultAction).disabled(password.isEmpty)
            }
        }
        .padding(24)
        .frame(width: 390)
        .onExitCommand { close() }
    }

    private var title: String {
        switch mode {
        case .lock: "Password protect PDF"
        case .unlock: "Unlock PDF"
        case .openLocked: "PDF password needed"
        }
    }

    private var message: String {
        switch mode {
        case .lock: "The password encrypts a copy of \(fileName). It is never stored by Navring."
        case .unlock: "Enter the password for \(fileName). An unlocked copy is saved next to it."
        case .openLocked: "\(fileName) is locked. Enter its password once for this action."
        }
    }

    private var buttonTitle: String {
        switch mode {
        case .lock: "Protect copy"
        case .unlock: "Unlock copy"
        case .openLocked: "Continue"
        }
    }

    private func submit() {
        if mode == .lock, password != confirmation {
            problem = "The passwords do not match."
            return
        }
        let value = password
        password = ""
        confirmation = ""
        action(value)
        close()
    }
}

enum PDFSnapshotFixture {
    static func document(pages: Int = 2) -> PDFDocument {
        let document = PDFDocument()
        for index in 0..<pages {
            let image = NSImage(size: CGSize(width: 612, height: 792), flipped: false) { rect in
                NSColor.white.setFill(); rect.fill()
                NSColor(calibratedRed: 0.18, green: 0.34, blue: 0.62, alpha: 1).setFill()
                NSRect(x: 54, y: 650 - CGFloat(index * 30), width: 330, height: 24).fill()
                NSColor(white: 0.82, alpha: 1).setFill()
                for line in 0..<9 { NSRect(x: 54, y: 560 - CGFloat(line * 34), width: line == 8 ? 330 : 490, height: 8).fill() }
                NSColor(calibratedRed: 0.8, green: 0.36, blue: 0.28, alpha: 1).setFill()
                NSRect(x: 420, y: 640, width: 92, height: 68).fill()
                return true
            }
            if let page = PDFPage(image: image) { document.insert(page, at: document.pageCount) }
        }
        return document
    }

    static var sampleInk: SignatureInk {
        SignatureInk(strokes: [
            SignatureStroke(points: [CGPoint(x: 0.08, y: 0.25), CGPoint(x: 0.28, y: 0.72), CGPoint(x: 0.43, y: 0.22), CGPoint(x: 0.62, y: 0.62), CGPoint(x: 0.88, y: 0.34)], width: 0.012),
        ])
    }
}
