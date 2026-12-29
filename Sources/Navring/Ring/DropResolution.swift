import AppKit
import UniformTypeIdentifiers

@MainActor final class DropResolution {
    static let imagePasteboardTypes: [(type: NSPasteboard.PasteboardType, ext: String)] = [
        (NSPasteboard.PasteboardType("public.png"), "png"),
        (NSPasteboard.PasteboardType("public.tiff"), "tiff"),
        (NSPasteboard.PasteboardType("public.jpeg"), "jpg"),
        (NSPasteboard.PasteboardType("public.heic"), "heic"),
        (NSPasteboard.PasteboardType("com.compuserve.gif"), "gif"),
    ]

    enum State {
        case running
        case finished([URL])
        case failed(String)
    }

    private static let unreadableItem = "One of the dropped items could not be read, so nothing was done."
    private(set) var state = State.running
    private var pendingFiles = 0
    private var expectedFiles = 0
    private var immediateURLs: [URL] = []
    private var promisedURLs: [(receiver: Int, url: URL)] = []
    private var completed = false
    private let finish: @MainActor (DropResolution) -> Void

    init(pasteboard: NSPasteboard, folder: URL, finish: @escaping @MainActor (DropResolution) -> Void) {
        self.finish = finish
        let items = pasteboard.pasteboardItems ?? []
        let promised = items.filter(Self.isPromised)
        do { immediateURLs = try Self.immediateURLs(items, folder: folder) }
        catch {
            complete(.failed("The dropped content could not be saved. \(error.localizedDescription)"))
            return
        }
        var receivers: [NSFilePromiseReceiver] = []
        if promised.contains(where: { Self.fileURL(of: $0) == nil }) {
            receivers = (pasteboard.readObjects(forClasses: [NSFilePromiseReceiver.self], options: nil) as? [NSFilePromiseReceiver]) ?? []
            // Items that already have a file need no promise.
            let promisesOnly = promised.filter { Self.fileURL(of: $0) == nil }.count
            if receivers.count == promised.count {
                receivers = zip(receivers, promised).filter { Self.fileURL(of: $0.1) == nil }.map(\.0)
            }
            if receivers.count < promisesOnly {
                complete(.failed(Self.unreadableItem))
                return
            }
        }
        if receivers.isEmpty {
            complete(immediateURLs.isEmpty ? .failed("The drop did not contain a file, image or link.") : .finished(immediateURLs))
            return
        }

        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        Task { @MainActor [weak self] in
            // Photos may first have to download the original from iCloud.
            try? await Task.sleep(for: .seconds(120))
            self?.finishPromises(otherwise: "The promised file took too long to arrive.")
        }
        for (index, receiver) in receivers.enumerated() {
            // Called once for each file, and one receiver can promise several.
            receiver.receivePromisedFiles(atDestination: folder, options: [:], operationQueue: .main) { [weak self] url, error in
                Task { @MainActor in
                    guard let self else { return }
                    if error == nil { self.promisedURLs.append((index, url)) }
                    self.pendingFiles -= 1
                    if self.pendingFiles <= 0 { self.finishPromises(otherwise: "The promised file could not be written.") }
                }
            }
        }
        // File names are only known once the receiver has been asked for its files.
        expectedFiles = receivers.reduce(0) { $0 + max(1, $1.fileNames.count) }
        pendingFiles += expectedFiles
    }

    private func finishPromises(otherwise message: String) {
        if promisedURLs.isEmpty {
            complete(.failed(message))
        } else if promisedURLs.count < expectedFiles {
            // Merging or zipping only some of them would look like it worked.
            complete(.failed("Only \(promisedURLs.count) of \(expectedFiles) files arrived, so nothing was done."))
        } else {
            complete(.finished(promisedURLs.sorted { $0.receiver < $1.receiver }.map(\.url) + immediateURLs))
        }
    }

    static func newDropFolder() -> URL {
        Output.drops.appendingPathComponent(UUID().uuidString, isDirectory: true)
    }

    static func cleanStaleDropFolders(olderThan age: TimeInterval = 24 * 3600) {
        guard let children = try? FileManager.default.contentsOfDirectory(at: Output.drops, includingPropertiesForKeys: [.creationDateKey]) else { return }
        let cutoff = Date().addingTimeInterval(-age)
        for child in children {
            let created = (try? child.resourceValues(forKeys: [.creationDateKey]))?.creationDate
            if let created, created < cutoff { try? FileManager.default.removeItem(at: child) }
        }
    }

    private func complete(_ state: State) {
        guard !completed else { return }
        completed = true
        self.state = state
        // performDragOperation must finish before the action runs. Even immediate resolutions
        // report back on the next main-queue turn so the controller can store its pending drop first.
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            Task { @MainActor in self.finish(self) }
        }
    }

    static func fileURLs(from pasteboard: NSPasteboard) -> [URL] {
        (pasteboard.pasteboardItems ?? []).compactMap(fileURL)
    }

    /// Stand-ins for what a drop will bring, one for each item, to choose the ring before anything is received.
    static func announcedURLs(from pasteboard: NSPasteboard) -> [URL] {
        func standIn(_ name: String, _ ext: String?) -> URL { URL(fileURLWithPath: "/tmp/\(name)" + (ext.map { ".\($0)" } ?? "")) }
        let items = pasteboard.pasteboardItems ?? []
        let promised = items.filter(isPromised)
        var receivers: [NSFilePromiseReceiver] = []
        if promised.contains(where: { fileURL(of: $0) == nil }) {
            receivers = (pasteboard.readObjects(forClasses: [NSFilePromiseReceiver.self], options: nil) as? [NSFilePromiseReceiver]) ?? []
        }
        let matched = receivers.count == promised.count
        var urls: [URL] = []
        var promiseIndex = 0
        for item in items {
            var promisedExtension: String?
            if isPromised(item) {
                if matched { promisedExtension = receivers[promiseIndex].fileTypes.first.flatMap { UTType($0)?.preferredFilenameExtension } }
                promiseIndex += 1
            }
            if let url = fileURL(of: item) {
                urls.append(url)
            } else if let promisedExtension {
                // The promised file is what will arrive. The image next to it may only be a preview.
                urls.append(standIn("promised-file", promisedExtension))
            } else if let image = imagePasteboardTypes.first(where: { item.types.contains($0.type) }) {
                urls.append(standIn("dragged-image", image.ext))
            } else if linkString(from: item) != nil {
                urls.append(standIn("dragged-link", "webloc"))
            } else if isPromised(item) {
                urls.append(standIn("promised-file", nil))
            }
        }
        return urls
    }

    private static func fileURL(of item: NSPasteboardItem) -> URL? {
        guard let string = item.string(forType: .fileURL), let url = URL(string: string), url.isFileURL else { return nil }
        // Finder can hand over a reference URL (file:///.file/id=…).
        return (url as NSURL).filePathURL ?? url
    }

    private static func isPromised(_ item: NSPasteboardItem) -> Bool {
        item.types.contains { NSFilePromiseReceiver.readableDraggedTypes.contains($0.rawValue) }
    }

    /// Files as they are. Images and links with no file behind them are written to `folder`.
    private static func immediateURLs(_ items: [NSPasteboardItem], folder: URL) throws -> [URL] {
        var urls: [URL] = []
        func save(_ data: Data, base: String, ext: String) throws {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let url = Output.free(in: folder, base: base, ext: ext)
            try data.write(to: url)
            urls.append(url)
        }
        for item in items {
            if let url = fileURL(of: item) {
                // Does not follow links, so a link whose target is gone can still be used itself.
                guard (try? FileManager.default.attributesOfItem(atPath: url.path)) != nil else {
                    throw ToolError("“\(url.lastPathComponent)” is no longer there.")
                }
                urls.append(url)
            } else if isPromised(item) {
                continue
            } else if let (data, ext) = imagePasteboardTypes.lazy.compactMap({ type in item.data(forType: type.type).map { ($0, type.ext) } }).first {
                try save(data, base: "Dragged image", ext: ext)
            } else if let link = linkString(from: item) {
                try save(PropertyListSerialization.data(fromPropertyList: ["URL": link], format: .xml, options: 0), base: "Dragged link", ext: "webloc")
            } else if items.count > 1 {
                // Going on with the rest would look like everything was used
                throw ToolError(unreadableItem)
            }
        }
        return urls
    }

    static func linkString(from item: NSPasteboardItem) -> String? {
        for type in [NSPasteboard.PasteboardType.URL, .string] {
            guard let value = item.string(forType: type)?.trimmingCharacters(in: .whitespacesAndNewlines),
                  let url = URL(string: value),
                  ["http", "https"].contains(url.scheme?.lowercased() ?? "") else { continue }
            return value
        }
        return nil
    }
}
