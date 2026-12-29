import Foundation

struct ShelfEntry: Identifiable, Equatable, Sendable {
    var id: UUID
    var url: URL
    var added: Date
    var bookmark: Data
    /// The file number of a copy Navring made for the shelf. Nil for the person's own files, which are never moved to the Trash.
    var keptFile: UInt64?
}

private struct StoredShelfEntry: Codable {
    var id: UUID
    var added: Date
    var bookmark: Data
    var keptFile: UInt64?
}

struct ShelfStore: Sendable {
    var folder: URL
    var fileURL: URL

    init(folder: URL) throws {
        self.folder = folder
        fileURL = folder.appendingPathComponent("shelf.json")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: folder.path)
    }

    static func production(home: URL) throws -> ShelfStore {
        try ShelfStore(folder: home.appendingPathComponent("Library/Application Support/Navring", isDirectory: true))
    }

    func load() -> [ShelfEntry] {
        guard let data = try? Data(contentsOf: fileURL),
              let stored = try? JSONDecoder().decode([StoredShelfEntry].self, from: data) else { return [] }
        var entries: [ShelfEntry] = []
        var dropped = false
        for item in stored {
            var stale = false
            guard let url = try? URL(resolvingBookmarkData: item.bookmark,
                                     options: [.withSecurityScope],
                                     relativeTo: nil,
                                     bookmarkDataIsStale: &stale),
                  FileManager.default.fileExists(atPath: url.path) else {
                dropped = true
                continue
            }
            entries.append(ShelfEntry(id: item.id, url: url, added: item.added, bookmark: stale ? (try? makeBookmark(for: url)) ?? item.bookmark : item.bookmark, keptFile: item.keptFile))
            if stale { dropped = true } // it moved: save the fresh bookmark
        }
        if dropped { try? save(entries) }
        return entries.sorted { $0.added < $1.added }
    }

    @discardableResult
    func add(_ urls: [URL]) throws -> [ShelfEntry] {
        // Before anything is copied, so it is all of them or none
        if let missing = urls.first(where: { !FileManager.default.fileExists(atPath: $0.path) }) {
            throw ToolError("“\(missing.lastPathComponent)” is no longer there, so nothing was added.")
        }
        var entries = load()
        var known = Set(entries.map { $0.url.standardizedFileURL.path })
        for var url in urls {
            // Dropped images and links only exist in a folder that is cleared after a day, so keep a copy.
            var keptFile: UInt64?
            if Output.isDrop(url) {
                url = try keep(url)
                keptFile = FileIdentity.at(url)?.file
            }
            let path = url.standardizedFileURL.path
            guard !known.contains(path) else { continue }
            let bookmark = try makeBookmark(for: url)
            let entry = ShelfEntry(id: UUID(), url: url, added: Date(), bookmark: bookmark, keptFile: keptFile)
            entries.append(entry)
            known.insert(path)
        }
        try save(entries)
        return entries
    }

    func remove(_ ids: Set<UUID>) throws {
        let entries = load()
        try save(entries.filter { !ids.contains($0.id) })
        for entry in entries where ids.contains(entry.id) { trashIfKept(entry) }
    }

    func clear() throws {
        try remove(Set(load().map(\.id)))
    }

    private var keptFolder: URL { folder.appendingPathComponent("Shelf", isDirectory: true) }

    private func keep(_ url: URL) throws -> URL {
        try FileManager.default.createDirectory(at: keptFolder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let copy = Output.free(in: keptFolder, base: url.deletingPathExtension().lastPathComponent, ext: url.pathExtension)
        try FileManager.default.copyItem(at: url, to: copy)
        return copy
    }

    private func trashIfKept(_ entry: ShelfEntry) {
        // A bookmark can lead to another file that took the name, so the file itself has to match
        guard let keptFile = entry.keptFile, FileIdentity.at(entry.url)?.file == keptFile, entry.url.resolvingSymlinksInPath().path.hasPrefix(keptFolder.resolvingSymlinksInPath().path + "/") else { return }
        try? FileManager.default.trashItem(at: entry.url, resultingItemURL: nil)
    }

    private func makeBookmark(for url: URL) throws -> Data {
        do {
            return try url.bookmarkData(options: [.withSecurityScope, .securityScopeAllowOnlyReadAccess],
                                        includingResourceValuesForKeys: nil,
                                        relativeTo: nil)
        } catch {
            return try url.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil)
        }
    }

    private func save(_ entries: [ShelfEntry]) throws {
        let stored = entries.map { StoredShelfEntry(id: $0.id, added: $0.added, bookmark: $0.bookmark, keptFile: $0.keptFile) }
        let data = try JSONEncoder().encode(stored)
        let temporary = folder.appendingPathComponent("shelf.json.\(UUID().uuidString).tmp")
        defer { try? FileManager.default.removeItem(at: temporary) }
        guard FileManager.default.createFile(atPath: temporary.path, contents: data, attributes: [.posixPermissions: 0o600]) else {
            throw ToolError("The shelf could not be saved.")
        }
        if FileManager.default.fileExists(atPath: fileURL.path) {
            _ = try FileManager.default.replaceItemAt(fileURL, withItemAt: temporary)
        } else {
            try FileManager.default.moveItem(at: temporary, to: fileURL)
        }
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: fileURL.path)
    }
}
