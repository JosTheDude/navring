import AppKit
import QuickLookUI
import SwiftUI
import UniformTypeIdentifiers

@MainActor final class FloatModel: ObservableObject {
    @Published private(set) var urls: [URL] = []
    @Published private(set) var expanded = false
    var onExpandedChange: ((Bool) -> Void)?
    var onURLsChange: (([URL]) -> Void)?

    func add(_ newURLs: [URL]) {
        var known = Set(urls.map { $0.standardizedFileURL.path })
        for url in newURLs where known.insert(url.standardizedFileURL.path).inserted {
            urls.append(url)
        }
        onURLsChange?(urls)
    }

    func remove(_ url: URL) {
        urls.removeAll { $0 == url }
        onURLsChange?(urls)
    }

    /// Lets go of every file, which takes the panel away. The files themselves are not touched.
    func clear() {
        urls = []
        expanded = false
        onURLsChange?(urls)
    }

    func setExpanded(_ value: Bool) {
        expanded = value
        onExpandedChange?(value)
    }
}

@MainActor final class FloatController {
    static let shared = FloatController()
    private let model = FloatModel()
    private var panel: KeyPanel?

    private init() {
        model.onExpandedChange = { [weak self] expanded in
            self?.layout(expanded: expanded, animated: true)
        }
        model.onURLsChange = { [weak self] urls in
            guard let self else { return }
            if urls.isEmpty {
                panel?.orderOut(nil)
            } else if panel != nil {
                layout(expanded: model.expanded, animated: true)
            }
        }
    }

    func add(_ urls: [URL]) {
        model.add(urls)
        guard !model.urls.isEmpty else {
            Jobs.fail("Choose a file first.")
            return
        }
        show()
    }

    func show() {
        if panel == nil { panel = makePanel() }
        layout(expanded: model.expanded, animated: false)
        panel?.orderFrontRegardless()
    }

    var hasFiles: Bool { !model.urls.isEmpty }

    /// Opens the thumbnails with the keyboard on them. Escape folds them, then gives the keyboard back.
    func takeKeyboard() {
        guard hasFiles else { return }
        if panel == nil { panel = makePanel() }
        model.setExpanded(true)
        panel?.makeKeyAndOrderFront(nil)
    }

    func close() {
        panel?.close()
        panel = nil
    }

    private func makePanel() -> KeyPanel {
        let panel = KeyPanel(contentRect: .zero,
                            styleMask: [.borderless, .nonactivatingPanel],
                            backing: .buffered,
                            defer: false)
        panel.becomesKeyOnlyIfNeeded = true
        panel.onEscape = { [model] panel in
            if model.expanded { model.setExpanded(false) } else { panel.releaseKeyboard() }
        }
        panel.level = .statusBar
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hidesOnDeactivate = false
        panel.isMovableByWindowBackground = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        panel.contentView = NSHostingView(rootView: FloatView(model: model))
        return panel
    }

    private func expandedHeight(itemCount: Int) -> CGFloat {
        let rows = max(1, Int(ceil(Double(max(itemCount, 1)) / 3.0)))
        return min(520, 44 + CGFloat(rows) * 112 + 74)
    }

    private func layout(expanded: Bool, animated: Bool) {
        guard let panel, let screen = NSScreen.main ?? NSScreen.screens.first else { return }
        let visible = screen.visibleFrame
        let size = expanded ? CGSize(width: 360, height: expandedHeight(itemCount: model.urls.count)) : CGSize(width: 118, height: 72)
        // Stay where it was dragged; at first sit above the corner the result cards use
        let corner = panel.frame.isEmpty ? CGPoint(x: visible.maxX - 28, y: visible.midY) : CGPoint(x: panel.frame.maxX, y: panel.frame.minY)
        let area = (panel.frame.isEmpty ? nil : panel.screen?.visibleFrame) ?? visible
        let origin = CGPoint(x: max(area.minX, min(corner.x, area.maxX) - size.width), y: max(area.minY, min(corner.y, area.maxY - size.height)))
        panel.setFrame(NSRect(origin: origin, size: size), display: true, animate: animated && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)
    }
}

struct FloatView: View {
    @ObservedObject var model: FloatModel
    @State private var dropping = false
    private let columns = [GridItem(.adaptive(minimum: 92, maximum: 110), spacing: 12)]

    var body: some View {
        Group {
            if model.expanded { expandedView } else { collapsedView }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: model.expanded ? 22 : 20, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: model.expanded ? 22 : 20, style: .continuous).strokeBorder(.white.opacity(0.16)))
        .shadow(color: .black.opacity(0.22), radius: 18, y: 8)
        .onDrop(of: [UTType.fileURL.identifier], isTargeted: $dropping) { providers in
            receive(providers)
            return true
        }
        .overlay {
            if dropping {
                RoundedRectangle(cornerRadius: model.expanded ? 22 : 20, style: .continuous)
                    .strokeBorder(Color.accentColor, lineWidth: 2)
            }
        }
        .contextMenu { Button("Close Floating Files", action: model.clear) }
    }

    private var collapsedView: some View {
        Button {
            model.setExpanded(true)
        } label: {
            ZStack {
                ForEach(Array(model.urls.prefix(3).enumerated()), id: \.element) { index, url in
                    FileThumbnailView(url: url, size: 32)
                        .offset(x: CGFloat(index - 1) * 18, y: CGFloat(index) * -2)
                        .rotationEffect(.degrees(Double(index - 1) * 7))
                }
                Text("\(model.urls.count)")
                    .font(.caption.weight(.bold))
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Color.accentColor, in: Capsule())
                    .offset(x: 37, y: -21)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Open floating files, \(model.urls.count) items")
    }

    private var expandedView: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Floating files").font(.headline)
                Spacer()
                Text("\(model.urls.count)").font(.caption).foregroundStyle(.secondary)
                Button {
                    model.setExpanded(false)
                } label: {
                    Image(systemName: "chevron.down")
                }
                .buttonStyle(.borderless)
                .help("Fold thumbnails")
                .accessibilityLabel("Fold thumbnails")
                Button(action: model.clear) {
                    Image(systemName: "xmark")
                }
                .buttonStyle(.borderless)
                .help("Close floating files. The files stay where they are.")
                .accessibilityLabel("Close floating files")
            }
            .padding(14)
            Divider()
            ScrollView {
                LazyVGrid(columns: columns, spacing: 12) {
                    ForEach(model.urls, id: \.path) { url in
                        FloatCell(url: url,
                                  quickLook: { QuickLookController.shared.show(urls: model.urls, initialURL: url) },
                                  remove: { model.remove(url) })
                    }
                }
                .padding(14)
            }
            Divider()
            Text("Click for Quick Look. Drag a file out, or drop more files here.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .padding(10)
        }
    }

    private func receive(_ providers: [NSItemProvider]) {
        for provider in providers where provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
            provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
                var url: URL?
                if let nsURL = item as? NSURL { url = nsURL as URL }
                else if let data = item as? Data { url = URL(dataRepresentation: data, relativeTo: nil) }
                guard let url else { return }
                Task { @MainActor in
                    model.add([url])
                    FloatController.shared.show()
                }
            }
        }
    }
}

struct FloatCell: View {
    let url: URL
    let quickLook: () -> Void
    let remove: () -> Void

    var body: some View {
        VStack(spacing: 6) {
            Button(action: quickLook) {
                FileThumbnailView(url: url, size: 46)
            }
            .buttonStyle(.plain)
            .help("Quick Look \(url.lastPathComponent)")
            .accessibilityLabel("Quick Look \(url.lastPathComponent)")
            Text(url.lastPathComponent)
                .font(.caption2)
                .lineLimit(2)
                .multilineTextAlignment(.center)
            Button(action: remove) {
                Image(systemName: "xmark.circle.fill")
            }
            .buttonStyle(.borderless)
            .controlSize(.small)
            .help("Remove from floating files")
            .accessibilityLabel("Remove from floating files")
        }
        .frame(maxWidth: .infinity)
        .padding(8)
        .background(.quaternary.opacity(0.3), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .onDrag { NSItemProvider(object: url as NSURL) }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(url.lastPathComponent)
    }
}

final class QuickLookItem: NSObject, QLPreviewItem {
    let url: URL
    init(_ url: URL) { self.url = url }
    var previewItemURL: URL? { url }
}

final class QuickLookController: NSObject, QLPreviewPanelDataSource, QLPreviewPanelDelegate {
    static let shared = QuickLookController()
    private var items: [QuickLookItem] = []
    private var initialIndex = 0

    func show(urls: [URL], initialURL: URL) {
        items = urls.map(QuickLookItem.init)
        initialIndex = urls.firstIndex(of: initialURL) ?? 0
        guard let panel = QLPreviewPanel.shared() else { return }
        panel.dataSource = self
        panel.delegate = self
        panel.reloadData()
        panel.currentPreviewItemIndex = initialIndex
        NSApp.activate(ignoringOtherApps: true)
        panel.makeKeyAndOrderFront(nil)
    }

    override func acceptsPreviewPanelControl(_ panel: QLPreviewPanel!) -> Bool {
        true
    }

    override func beginPreviewPanelControl(_ panel: QLPreviewPanel!) {
        panel.dataSource = self
        panel.delegate = self
        panel.reloadData()
    }

    override func endPreviewPanelControl(_ panel: QLPreviewPanel!) {
        panel.dataSource = nil
        panel.delegate = nil
    }

    func numberOfPreviewItems(in panel: QLPreviewPanel!) -> Int {
        items.count
    }

    func previewPanel(_ panel: QLPreviewPanel!, previewItemAt index: Int) -> (any QLPreviewItem)! {
        items[index]
    }
}
