import Foundation

enum FileSystem {
    static func realPathURL(for url: URL) -> URL? {
        guard let resolved = realpath(url.path, nil) else { return nil }
        defer { free(resolved) }
        return URL(fileURLWithPath: String(cString: resolved)).standardizedFileURL
    }

    static func sameLocation(_ first: URL, _ second: URL) -> Bool {
        if first.standardizedFileURL == second.standardizedFileURL { return true }
        guard let firstReal = realPathURL(for: first), let secondReal = realPathURL(for: second) else { return false }
        return firstReal == secondReal
    }

    static func isInsideOrSame(_ url: URL, root: URL) -> Bool {
        let urlPaths = [url.standardizedFileURL.path] + (realPathURL(for: url).map { [$0.path] } ?? [])
        let rootPaths = [root.standardizedFileURL.path] + (realPathURL(for: root).map { [$0.path] } ?? [])
        for path in urlPaths {
            for rootPath in rootPaths where path == rootPath || path.hasPrefix(rootPath + "/") {
                return true
            }
        }
        return false
    }
}

enum FolderMemory {
    private static let recentsKey = "files.recentFolders"
    private static let favoritesKey = "files.favoriteFolders"

    static func recents() -> [URL] {
        folders(for: recentsKey)
    }

    static func note(_ folder: URL) {
        var paths = [folder.standardizedFileURL.path] + (UserDefaults.standard.stringArray(forKey: recentsKey) ?? []).filter { $0 != folder.standardizedFileURL.path }
        paths = Array(paths.prefix(8))
        UserDefaults.standard.set(paths, forKey: recentsKey)
    }

    static func favorites() -> [URL] {
        folders(for: favoritesKey)
    }

    static func setFavorites(_ folders: [URL]) {
        UserDefaults.standard.set(folders.map { $0.standardizedFileURL.path }, forKey: favoritesKey)
    }

    private static func folders(for key: String) -> [URL] {
        (UserDefaults.standard.stringArray(forKey: key) ?? [])
            .map { URL(fileURLWithPath: $0, isDirectory: true) }
            .filter { url in
                var isDirectory: ObjCBool = false
                return FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory) && isDirectory.boolValue
            }
    }
}

extension Int64 {
    var byteCountString: String {
        ByteCountFormatter.string(fromByteCount: self, countStyle: .file)
    }
}
