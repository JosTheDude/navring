import Foundation

/// Originals are never overwritten. Every tool writes to a temporary file, then hands it here.
enum Output {
    /// A free name next to `source`: "photo.jpg", or "photo 2.jpg" when that exists.
    static func sibling(of source: URL, suffix: String = "", ext: String? = nil) -> URL {
        let base = source.deletingPathExtension().lastPathComponent + (suffix.isEmpty ? "" : " " + suffix)
        return free(in: folder(for: source), base: base, ext: ext ?? source.pathExtension)
    }

    static func free(in folder: URL, base: String, ext: String) -> URL {
        var n = 1
        while true {
            let ending = (n == 1 ? "" : " \(n)") + (ext.isEmpty ? "" : ".\(ext)")
            var base = base
            // The longest name macOS takes, measured in UTF-16 units
            while base.utf16.count + ending.utf16.count > 255, base.count > 1 { base.removeLast() }
            let name = base + ending
            let url = folder.appendingPathComponent(name)
            if !FileManager.default.fileExists(atPath: url.path) { return url }
            n += 1
        }
    }

    /// Images, links and promised files dragged from other apps are saved here first. Cleared after a day.
    static let drops = FileManager.default.temporaryDirectory.appendingPathComponent("Navring Drops", isDirectory: true)

    static func isDrop(_ url: URL) -> Bool {
        url.resolvingSymlinksInPath().path.hasPrefix(drops.resolvingSymlinksInPath().path + "/")
    }

    /// Next to the source, or Downloads when that folder is read-only (a disk image, another app's cache) or is `drops`.
    static func folder(for source: URL) -> URL {
        let parent = source.deletingLastPathComponent()
        if !isDrop(source), FileManager.default.isWritableFile(atPath: parent.path) { return parent }
        return FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask)[0]
    }

    static func temporary(ext: String) -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("navring-\(UUID().uuidString)")
            .appendingPathExtension(ext)
    }

    /// Builds a folder out of sight and moves it into place when complete. A failure never touches a folder the person can see.
    static func writeFolder(to folder: URL, _ body: (URL) throws -> Void) throws {
        let parent = folder.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: parent, withIntermediateDirectories: true)
        let scratch = try FileManager.default.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: parent, create: true)
        defer { try? FileManager.default.removeItem(at: scratch) }
        let staging = scratch.appendingPathComponent("contents", isDirectory: true)
        try FileManager.default.createDirectory(at: staging, withIntermediateDirectories: true)
        try body(staging)
        try Task.checkCancellation()
        // The move refuses to replace anything, even an empty folder someone else made meanwhile
        try FileManager.default.moveItem(at: staging, to: folder)
    }

    /// Writes through a temporary file so a failed or cancelled job never leaves a partial result.
    static func write(to destination: URL, _ body: (URL) async throws -> Void) async throws {
        let temp = temporary(ext: destination.pathExtension)
        defer { try? FileManager.default.removeItem(at: temp) }
        try await body(temp)
        try Task.checkCancellation()
        try FileManager.default.moveItem(at: temp, to: destination)
    }
}

struct ToolError: LocalizedError {
    let errorDescription: String?
    init(_ message: String) { errorDescription = message }
}
