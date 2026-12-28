import Foundation

struct ShelfEntry: Identifiable, Equatable, Sendable {
    var id: UUID
    var url: URL
    var added: Date
    var bookmark: Data
}

private struct StoredShelfEntry: Codable {
    var id: UUID
    var added: Date
    var bookmark: Data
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
            entries.append(ShelfEntry(id: item.id, url: url, added: item.added, bookmark: stale ? (try? makeBookmark(for: url)) ?? item.bookmark : item.bookmark))
            if stale { dropped = true } // it moved: save the fresh bookmark
        }
        if dropped { try? save(entries) }
        return entries.sorted { $0.added < $1.added }
    }

    @discardableResult
    func add(_ urls: [URL]) throws -> [ShelfEntry] {
        var entries = load()
        var known = Set(entries.map { $0.url.standardizedFileURL.path })
        for url in urls {
            guard FileManager.default.fileExists(atPath: url.path) else { continue }
            let path = url.standardizedFileURL.path
            guard !known.contains(path) else { continue }
            let bookmark = try makeBookmark(for: url)
            let entry = ShelfEntry(id: UUID(), url: url, added: Date(), bookmark: bookmark)
            entries.append(entry)
            known.insert(path)
        }
        try save(entries)
        return entries
    }

    func remove(_ ids: Set<UUID>) throws {
        try save(load().filter { !ids.contains($0.id) })
    }

    func clear() throws {
        try save([])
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
        let stored = entries.map { StoredShelfEntry(id: $0.id, added: $0.added, bookmark: $0.bookmark) }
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
