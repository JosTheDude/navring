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
            .buttonStyle(.tool)
            .glides(with: urls)
        } controls: {
            Text("Pages follow this order. Drag to change it, or select one and press Command-Up or Command-Down.")
                .hint()
        } actions: {
            Button("Merge copy") { merge() }.buttonStyle(.toolPrimary).keyboardShortcut(.defaultAction)
        }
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
    let opened: PDFInput?
    @State var document: PDFDocument
    @Environment(\.closeTool) private var close
    @State private var pages: [PDFOrganizePageModel]
    @State private var selection: UUID?
    @State private var dragging: PDFOrganizePageModel?
    @State private var gridWidth: CGFloat = 720
    @FocusState private var focusedPage: UUID?

    init(source: URL, password: String?, document: PDFDocument, opened: PDFInput? = nil) {
        self.source = source
        self.opened = opened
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
            GeometryReader { geometry in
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
                                .overlay(RoundedRectangle(cornerRadius: 8).stroke(
                                    selection == page.id ? Color.accentColor : focusedPage == page.id ? Color.secondary : .black.opacity(0.15),
                                    lineWidth: selection == page.id ? 3 : focusedPage == page.id ? 2 : 1
                                ))
                                Text("Page \(page.sourceIndex + 1)").font(.caption)
                            }
                            .contentShape(Rectangle())
                            .onTapGesture {
                                selection = page.id
                                focusedPage = page.id
                            }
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
                            .focusable(true)
                            .focused($focusedPage, equals: page.id)
                            .onKeyPress(.space) {
                                selection = page.id
                                return .handled
                            }
                            .onKeyPress(.leftArrow) { moveSelection(.left); return .handled }
                            .onKeyPress(.rightArrow) { moveSelection(.right); return .handled }
                            .onKeyPress(.upArrow) { moveSelection(.up); return .handled }
                            .onKeyPress(.downArrow) { moveSelection(.down); return .handled }
                            .accessibilityLabel("Page \(page.sourceIndex + 1)")
                            .accessibilityValue(accessibilityValue(for: page))
                            .accessibilityHint("Press Space to select. Use arrow keys to move through the pages.")
                        }
                    }
                    .padding(16)
                    .glides(with: pages.map(\.id))
                    .glides(with: pages.map(\.rotation))
                }
                .onAppear { gridWidth = geometry.size.width }
                .onChange(of: geometry.size.width) { _, newWidth in gridWidth = newWidth }
            }
        } controls: {
            VStack(alignment: .leading, spacing: 7) {
                FlowRow(spacing: 8) {
                    Text("\(pages.count) pages").monospacedDigit().rolls(with: pages.count)
                    Button("Move left") { moveSelected(by: -1) }.keyboardShortcut(.leftArrow, modifiers: .command).disabled(selection == nil)
                    Button("Move right") { moveSelected(by: 1) }.keyboardShortcut(.rightArrow, modifiers: .command).disabled(selection == nil)
                    Button("Rotate right") { rotateSelected() }.keyboardShortcut("r", modifiers: .command).disabled(selection == nil)
                    Button("Delete page", role: .destructive) { deleteSelected() }.keyboardShortcut(.delete, modifiers: []).disabled(selection == nil || pages.count <= 1)
                }
                Text("Select a thumbnail, then drag it or use the buttons. Arrow keys move through thumbnails; Command-Left and Command-Right reorder.")
                    .hint()
            }
        } actions: {
            Button("Save copy") { save() }.buttonStyle(.toolPrimary).keyboardShortcut(.defaultAction)
        }
        .asksBeforeDiscarding(pages.map { [$0.sourceIndex, $0.rotation] } != (0..<document.pageCount).map { [$0, 0] })
    }

    private static func thumbnail(_ document: PDFDocument, _ index: Int) -> NSImage? {
        document.page(at: index)?.thumbnail(of: CGSize(width: 144, height: 188), for: .cropBox)
    }

    private func accessibilityValue(for page: PDFOrganizePageModel) -> String {
        let selected = selection == page.id ? "Selected" : "Not selected"
        return page.rotation == 0 ? selected : "\(selected), rotated \(page.rotation) degrees"
    }

    private func selectedIndex() -> Int? {
        guard let selection else { return nil }
        return pages.firstIndex { $0.id == selection }
    }

    private func moveSelection(_ direction: MoveCommandDirection) {
        guard !pages.isEmpty else { return }
        let columns = max(1, Int((gridWidth - 32 + 14) / 146))
        let offset: Int
        switch direction {
        case .left: offset = -1
        case .right: offset = 1
        case .up: offset = -columns
        case .down: offset = columns
        default: return
        }
        guard let current = selectedIndex() ?? pages.firstIndex(where: { $0.id == focusedPage }) else {
            selection = pages[0].id
            focusedPage = pages[0].id
            return
        }
        let target = min(pages.count - 1, max(0, current + offset))
        guard target != current else { return }
        selection = pages[target].id
        focusedPage = pages[target].id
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
        focusedPage = selection
    }

    private func save() {
        let destination = Output.sibling(of: source, suffix: "organized")
        let edits = pages.map { PDFOrganizePage(sourceIndex: $0.sourceIndex, rotation: $0.rotation) }
        Jobs.run("Organizing PDF") { _ in
            try PDFEngine.organize(source, pages: edits, destination: destination, password: password, opened: opened)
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
    @State private var problem: String?

    var body: some View {
        ToolLayout {
            VStack(alignment: .leading, spacing: 18) {
                SlidingPicker(title: "Split by", selection: $mode, options: [(0, "Every page"), (1, "Every few pages"), (2, "Ranges"), (3, "Pages I choose")], showsTitle: false)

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
                .transition(.row)
                Spacer(minLength: 0)
            }
            .padding(20)
            .frame(maxWidth: .infinity, alignment: .leading)
            .glides(with: mode)
        } controls: {
            Text(problem ?? "The original stays untouched. Groups are written into a new folder next to it.")
                .hint(problem == nil ? .secondary : .orange)
        } actions: {
            Button("Split copy") { split() }.buttonStyle(.toolPrimary).keyboardShortcut(.defaultAction)
        }
    }

    private func split() {
        let splitMode: PDFSplitMode
        switch mode {
        case 0: splitMode = .everyPage
        case 1: splitMode = .everyN(everyN)
        case 2: splitMode = .ranges(ranges)
        default:
            do { splitMode = .choose(try PDFEngine.parseRanges(chosen, pageCount: pageCount).flatMap { $0.map { $0 + 1 } }) }
            catch { problem = "Use pages from 1 to \(pageCount), such as 1, 3, 5-8"; return }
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
                SlidingPicker(title: "Quality", selection: $quality, options: PDFCompressQuality.allCases.map { ($0, $0.title) })
                Text(qualityText).hint()
                Spacer(minLength: 0)
            }
            .padding(20)
            .frame(maxWidth: .infinity, alignment: .leading)
            .glides(with: quality)
        } controls: {
            Text("Text stays selectable. If a copy would be larger, nothing is saved.")
                .hint()
        } actions: {
            Button("Compress copy") { compress() }.buttonStyle(.toolPrimary).keyboardShortcut(.defaultAction)
        }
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
            try await Jobs.batch(sources, progress: progress, message: { "Compressed \($0) PDF\($0 == 1 ? "" : "s")" }) { source, step in
                let destination = Output.sibling(of: source, suffix: "compressed")
                try PDFEngine.compress(source, destination: destination, quality: selectedQuality, password: password, progress: step)
                return destination
            }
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
            .scrollContentBackground(.hidden)
        } controls: {
            Text("Numbers are flattened into the new copy.").hint()
        } actions: {
            Button("Add numbers") { save() }.buttonStyle(.toolPrimary).keyboardShortcut(.defaultAction)
        }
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
    let opened: PDFInput?
    @Environment(\.closeTool) private var close
    @Environment(\.checkEdits) private var checkEdits
    @StateObject private var controller = SignEditorController()
    @State private var ink: SignatureInk
    @State private var draft = SignatureInk(strokes: [])
    @State private var editingSignature: Bool
    @State private var customText = ""
    @State private var typedName = ""
    @State private var problem: String?
    @State private var saving = false
    @State private var untouched: [PDFFormFieldValue]?

    init(source: URL, password: String?, document: PDFDocument, initialInk: SignatureInk? = nil, useStaticPreview: Bool = false, opened: PDFInput? = nil) {
        self.opened = opened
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
                    FlowRow(spacing: 14) {
                        SignatureCapture(ink: $draft)
                            .frame(width: 280, height: 112)
                            .accessibilityLabel("Draw your signature")
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Draw or type your signature once").font(.headline)
                            Text("It is stored on this Mac with owner-only permissions.")
                                .font(.caption).foregroundStyle(.secondary)
                            FlowRow(spacing: 8) {
                                TextField("Or type your name", text: $typedName)
                                    .textFieldStyle(.roundedBorder).frame(width: 190)
                                    .onChange(of: typedName) { draft = PDFSignEngine.typedInk(typedName) }
                                Button("Clear") { typedName = ""; draft = SignatureInk(strokes: []) }
                                Button("Keep signature") { keepSignature() }.disabled(draft.isEmpty)
                                if !ink.isEmpty { Button("Keep the old one") { editingSignature = false } }
                            }
                        }
                    }
                    .transition(.row)
                }
                FlowRow(spacing: 8) {
                    if !editingSignature {
                        Image(nsImage: PDFSignEngine.image(of: ink, size: CGSize(width: 126, height: 50)))
                            .resizable().scaledToFit().frame(width: 126, height: 50)
                            .background(.white, in: RoundedRectangle(cornerRadius: 6))
                        Button("Add signature") { controller.add(.signature, ink: ink) }
                        Button("Redraw") { editingSignature = true; typedName = ""; draft = SignatureInk(strokes: []) }
                    }
                    TextField("Text to add", text: $customText)
                        .textFieldStyle(.roundedBorder).frame(width: 150)
                    Button("Add text") { controller.add(.text, ink: ink, text: customText) }.disabled(customText.trimmingCharacters(in: .whitespaces).isEmpty)
                    Button("Add date") { controller.add(.date, ink: ink, text: Date().formatted(date: .abbreviated, time: .omitted)) }
                    Button("Add tick") { controller.add(.tick, ink: ink) }
                }
                FlowRow(spacing: 8) {
                    Button { controller.movePage(by: -1) } label: { Image(systemName: "chevron.left") }
                        .accessibilityLabel("Previous page")
                        .disabled(!controller.canGoToPreviousPage)
                    Text(controller.pageLabel).font(.caption).monospacedDigit()
                    Button { controller.movePage(by: 1) } label: { Image(systemName: "chevron.right") }
                        .accessibilityLabel("Next page")
                        .disabled(!controller.canGoToNextPage)
                    Button("Smaller") { controller.resizeSelection(factor: 0.85) }.disabled(!controller.canDeleteSelection)
                    Button("Larger") { controller.resizeSelection(factor: 1.18) }.disabled(!controller.canDeleteSelection)
                    Button("Delete selected") { controller.deleteSelection() }.disabled(!controller.canDeleteSelection)
                }
                Text("Drag items to place them. Click form fields to fill them.").hint()
                if let problem { Text(problem).hint(.orange).transition(.row) }
            }
            .glides(with: editingSignature)
            .glides(with: problem)
        } actions: {
            Button("Save signed copy") { Task { await save() } }.buttonStyle(.toolPrimary).keyboardShortcut(.defaultAction).disabled(saving)
        }
        .task { await watchEdits() }
        .onAppear {
            if useStaticPreview {
                controller.pageLabel = document.pageCount > 0 ? "Page 1 of \(document.pageCount)" : "No pages"
                controller.canGoToPreviousPage = false
                controller.canGoToNextPage = document.pageCount > 1
            }
        }
    }

    /// PDFKit doesn't say when a form field changes, so the form is compared when the window closes.
    private func watchEdits() async {
        let controller = controller, document = document
        var original: [PDFFormFieldValue]?
        checkEdits {
            controller.finishTyping()
            return !controller.placements().isEmpty || original.map { $0 != PDFSignEngine.formValues(in: document) } ?? false
        }
        original = await formValues()
        untouched = original
    }

    /// Read on the main thread, which the open document belongs to, a page at a time to keep the window alive.
    private func formValues() async -> [PDFFormFieldValue] {
        var values: [PDFFormFieldValue] = []
        for page in 0..<document.pageCount {
            values += PDFSignEngine.formValues(in: document, pages: page..<page + 1)
            await Task.yield()
        }
        return values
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

    private func save() async {
        saving = true
        defer { saving = false }
        controller.finishTyping() // or the last field is saved without its new text
        let placements = controller.placements()
        let formValues = await formValues()
        guard !placements.isEmpty || (!formValues.isEmpty && formValues != untouched) else {
            problem = "Place a signature, text, date or tick, or fill in a field first."
            return
        }
        let destination = Output.sibling(of: source, suffix: "signed")
        let savedInk = ink, filled = formValues
        Jobs.run("Signing PDF") { _ in
            try PDFSignEngine.sign(source, destination: destination, placements: placements, ink: savedInk, password: password, formValues: filled, opened: opened)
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
            if let problem { Text(problem).hint(.orange).transition(.row) }
            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { close() }
                Button(buttonTitle) { submit() }.buttonStyle(.toolPrimary).keyboardShortcut(.defaultAction).disabled(password.isEmpty)
            }
        }
        .buttonStyle(.tool)
        .padding(24)
        .frame(width: 390)
        .glides(with: problem)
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
        case .lock: "The password encrypts a copy of \(fileName). It is never stored by Navring. Only its first 32 characters count."
        case .unlock: "Enter the password for \(fileName). An unlocked copy is saved next to it."
        case .openLocked: "\(fileName) is protected. Enter its password once for this action. If it restricts copying or editing, use the owner password."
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
