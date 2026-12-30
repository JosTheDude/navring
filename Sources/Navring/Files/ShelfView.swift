import SwiftUI
import UniformTypeIdentifiers

@MainActor final class ShelfModel: ObservableObject {
    @Published private(set) var entries: [ShelfEntry]
    let store: ShelfStore?

    init(entries: [ShelfEntry] = [], store: ShelfStore? = nil) {
        self.entries = entries.sorted { $0.added < $1.added }
        self.store = store
    }

    func load() {
        guard let store else { return }
        entries = store.load()
    }

    func add(_ urls: [URL]) {
        guard let store else { return }
        do { entries = try store.add(urls) }
        catch { Jobs.fail(error.localizedDescription) }
    }

    func remove(_ entry: ShelfEntry) {
        guard let store else {
            entries.removeAll { $0.id == entry.id }
            return
        }
        do { try store.remove([entry.id]); entries = store.load() }
        catch { Jobs.fail(error.localizedDescription) }
    }
}

struct ShelfView: View {
    @ObservedObject var model: ShelfModel
    @Environment(\.closeTool) private var close
    @State private var dropping = false

    private let columns = [GridItem(.adaptive(minimum: 112, maximum: 140), spacing: 14)]

    var body: some View {
        VStack(spacing: 0) {
            if model.entries.isEmpty {
                ContentUnavailableView("Shelf is empty",
                                       systemImage: "tray.and.arrow.down",
                                       description: Text("Drop files here to park them. They stay on the shelf after Navring restarts."))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVGrid(columns: columns, spacing: 14) {
                        ForEach(model.entries) { entry in
                            ShelfCell(entry: entry, remove: { model.remove(entry) })
                        }
                    }
                    .padding(18)
                }
            }
            Divider()
            HStack {
                Image(systemName: "arrow.down.doc").foregroundStyle(.secondary)
                Text("Drop files here to add them").font(.caption).foregroundStyle(.secondary)
                Spacer()
                Text("\(model.entries.count) item\(model.entries.count == 1 ? "" : "s")").font(.caption).foregroundStyle(.secondary)
            }
            .padding(12)
        }
        .background(dropping ? Color.accentColor.opacity(0.12) : .clear)
        .onExitCommand { close() }
        .onDrop(of: [UTType.fileURL.identifier], isTargeted: $dropping) { providers in
            receive(providers)
            return true
        }
    }

    private func receive(_ providers: [NSItemProvider]) {
        for provider in providers where provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
            provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
                var url: URL?
                if let nsURL = item as? NSURL { url = nsURL as URL }
                else if let data = item as? Data { url = URL(dataRepresentation: data, relativeTo: nil) }
                guard let url else { return }
                Task { @MainActor in model.add([url]) }
            }
        }
    }
}

struct ShelfCell: View {
    let entry: ShelfEntry
    let remove: () -> Void

    var body: some View {
        VStack(spacing: 8) {
            FileThumbnailView(url: entry.url, size: 52)
            Text(entry.url.lastPathComponent)
                .font(.caption.weight(.medium))
                .lineLimit(2)
                .multilineTextAlignment(.center)
            HStack(spacing: 8) {
                Button { NSWorkspace.shared.open(entry.url) } label: {
                    Image(systemName: "arrow.up.right.square")
                }
                .buttonStyle(.borderless)
                .help("Open")
                .accessibilityLabel("Open")
                Button { NSWorkspace.shared.activateFileViewerSelecting([entry.url]) } label: {
                    Image(systemName: "folder")
                }
                .buttonStyle(.borderless)
                .help("Show in Finder")
                .accessibilityLabel("Show in Finder")
                Button(action: remove) {
                    Image(systemName: "xmark")
                }
                .buttonStyle(.borderless)
                .help("Remove from shelf")
                .accessibilityLabel("Remove from shelf")
            }
            .controlSize(.small)
        }
        .frame(maxWidth: .infinity)
        .padding(12)
        .background(.quaternary.opacity(0.35), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .onDrag { NSItemProvider(object: entry.url as NSURL) }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(entry.url.lastPathComponent)
    }
}

@MainActor enum ShelfOpener {
    private static var window: EscapableWindow?
    private static weak var model: ShelfModel?

    static func refresh() { model?.load() }

    static func open() {
        if let window {
            refresh()
            window.present()
            return
        }
        do {
            let store = try ShelfStore.production(home: FileManager.default.homeDirectoryForCurrentUser)
            let model = ShelfModel(store: store)
            model.load()
            self.model = model
            window = ToolWindow.show("Shelf", size: CGSize(width: 500, height: 440), onClose: { window = nil }) {
                ShelfView(model: model)
            }
            window?.level = .floating // files are dragged onto it from other apps
        } catch {
            Jobs.fail(error.localizedDescription)
        }
    }
}
