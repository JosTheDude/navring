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
            let name = (n == 1 ? base : "\(base) \(n)") + (ext.isEmpty ? "" : ".\(ext)")
            let url = folder.appendingPathComponent(name)
            if !FileManager.default.fileExists(atPath: url.path) { return url }
            n += 1
        }
    }

    /// Next to the source, or Downloads when that folder is read-only (a disk image, another app's cache).
    static func folder(for source: URL) -> URL {
        let parent = source.deletingLastPathComponent()
        if FileManager.default.isWritableFile(atPath: parent.path) { return parent }
        return FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask)[0]
    }

    static func temporary(ext: String) -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("navring-\(UUID().uuidString)")
            .appendingPathExtension(ext)
    }

    /// Writes through a temporary file so a failed or cancelled job never leaves a partial result.
    static func write(to destination: URL, _ body: (URL) async throws -> Void) async throws {
        let temp = temporary(ext: destination.pathExtension)
        defer { try? FileManager.default.removeItem(at: temp) }
        try await body(temp)
        try FileManager.default.moveItem(at: temp, to: destination)
    }
}

struct ToolError: LocalizedError {
    let errorDescription: String?
    init(_ message: String) { errorDescription = message }
}
