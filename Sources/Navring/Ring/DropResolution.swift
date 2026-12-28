import AppKit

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

    private(set) var state = State.running
    private var pendingReceivers = 0
    private var fallbackURLs: [URL] = []
    private var promisedURLs: [Int: URL] = [:]
    private var completed = false
    private let finish: @MainActor (DropResolution) -> Void

    init(pasteboard: NSPasteboard, folder: URL, finish: @escaping @MainActor (DropResolution) -> Void) {
        self.finish = finish
        let fileURLs = Self.fileURLs(from: pasteboard)
        if !fileURLs.isEmpty {
            complete(.finished(fileURLs))
            return
        }

        fallbackURLs = (try? Self.writeImmediatePasteboardData(pasteboard, to: folder)) ?? []
        let receivers = (pasteboard.readObjects(forClasses: [NSFilePromiseReceiver.self], options: nil) as? [NSFilePromiseReceiver]) ?? []
        if receivers.isEmpty {
            if fallbackURLs.isEmpty {
                complete(.failed("The drop did not contain a file, image or link."))
            } else {
                complete(.finished(fallbackURLs))
            }
            return
        }

        pendingReceivers = receivers.count
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(15))
            guard let self, !self.completed else { return }
            self.complete(.failed("The promised file took too long to arrive."))
        }
        var completedReceivers: Set<ObjectIdentifier> = []
        for (index, receiver) in receivers.enumerated() {
            let receiverID = ObjectIdentifier(receiver)
            receiver.receivePromisedFiles(atDestination: folder, options: [:], operationQueue: .main) { [weak self] url, error in
                Task { @MainActor in
                    guard let self, !self.completed else { return }
                    let id = receiverID
                    guard !completedReceivers.contains(id) else { return }
                    completedReceivers.insert(id)
                    if error == nil {
                        self.promisedURLs[index] = url
                    }
                    self.pendingReceivers -= 1
                    if self.pendingReceivers <= 0 {
                        let orderedPromises = self.promisedURLs.keys.sorted().compactMap { self.promisedURLs[$0] }
                        let urls = orderedPromises + self.fallbackURLs
                        if urls.isEmpty {
                            self.complete(.failed("The promised file could not be written."))
                        } else {
                            self.complete(.finished(urls))
                        }
                    }
                }
            }
        }
    }

    static func newDropFolder() -> URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("Navring Drops", isDirectory: true)
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
    }

    static func cleanStaleDropFolders(olderThan age: TimeInterval = 24 * 3600) {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("Navring Drops", isDirectory: true)
        guard let children = try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: [.creationDateKey]) else { return }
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
        var urls: [URL] = []
        for item in pasteboard.pasteboardItems ?? [] {
            guard let string = item.string(forType: .fileURL),
                  let url = URL(string: string),
                  url.isFileURL else { continue }
            urls.append(url)
        }
        return urls
    }

    private static func writeImmediatePasteboardData(_ pasteboard: NSPasteboard, to folder: URL) throws -> [URL] {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var urls: [URL] = []
        var imageIndex = 1
        var linkIndex = 1
        let promiseTypes = Set(NSFilePromiseReceiver.readableDraggedTypes)
        for item in pasteboard.pasteboardItems ?? [] {
            let itemIsPromised = item.types.contains { promiseTypes.contains($0.rawValue) }
            if itemIsPromised { continue }
            if let imageType = imagePasteboardTypes.first(where: { item.data(forType: $0.type) != nil }),
               let data = item.data(forType: imageType.type) {
                let url = Output.free(in: folder, base: imageIndex == 1 ? "Dragged image" : "Dragged image \(imageIndex)", ext: imageType.ext)
                try data.write(to: url)
                urls.append(url)
                imageIndex += 1
            } else if let link = linkString(from: item) {
                let data = try PropertyListSerialization.data(fromPropertyList: ["URL": link], format: .xml, options: 0)
                let url = Output.free(in: folder, base: linkIndex == 1 ? "Dragged link" : "Dragged link \(linkIndex)", ext: "webloc")
                try data.write(to: url)
                urls.append(url)
                linkIndex += 1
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
