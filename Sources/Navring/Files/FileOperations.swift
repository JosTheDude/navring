import AVFoundation
import CryptoKit
import Foundation
import ImageIO
import PDFKit
import UniformTypeIdentifiers

struct FileIdentity: Hashable, Sendable {
    var system: UInt64
    var file: UInt64

    static func at(_ url: URL) -> FileIdentity? {
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: url.path),
              let system = attributes[.systemNumber] as? NSNumber,
              let file = attributes[.systemFileNumber] as? NSNumber else { return nil }
        return FileIdentity(system: system.uint64Value, file: file.uint64Value)
    }
}

struct UndoEntry: Sendable {
    enum Kind: Sendable { case move, copy, trash }
    var original: URL
    var result: URL
    var kind: Kind
    var identity: FileIdentity?
    var originalFolder: FileIdentity?
    var originalFolderPath: URL?

    init(original: URL, result: URL, kind: Kind) {
        self.original = original
        self.result = result
        self.kind = kind
        identity = FileIdentity.at(result)
        // The folder behind the path: when the path is a link, the link itself says nothing about where it leads
        originalFolderPath = FileSystem.realPathURL(for: original.deletingLastPathComponent())
        originalFolder = originalFolderPath.flatMap(FileIdentity.at)
    }

    /// False when the old folder, or a folder above it, was swapped for another one or for a link:
    /// putting the file back would send it somewhere unexpected.
    func originalFolderStillMatches() -> Bool {
        var folder = original.deletingLastPathComponent()
        guard var expected = originalFolderPath else { return false }
        if FileIdentity.at(folder) != nil {
            guard let now = FileSystem.realPathURL(for: folder) else { return false }
            return now.path == expected.path && FileIdentity.at(now) == originalFolder
        }
        while FileIdentity.at(folder) == nil, folder.pathComponents.count > 1, expected.pathComponents.count > 1 {
            folder.deleteLastPathComponent()
            expected.deleteLastPathComponent()
        }
        return FileSystem.realPathURL(for: folder)?.path == expected.path
    }

    func resultStillMatches() -> Bool {
        guard let identity else { return false }
        return FileIdentity.at(result) == identity
    }
}

struct TransferOutcome: Sendable {
    var outputs: [URL] = []
    var undoEntries: [UndoEntry] = []
    var failures: [String] = []
    var notes: [String] = []

    /// Cancelling keeps what is already done, so its Undo is still offered.
    mutating func stopIfCancelled() -> Bool {
        guard Task.isCancelled else { return false }
        notes.append("Stopped early.")
        return true
    }

    var detail: String? {
        let parts = failures + notes
        return parts.isEmpty ? nil : parts.joined(separator: " ")
    }
}

typealias Trasher = @Sendable (URL) throws -> URL

enum FileTransfer {
    static let systemTrasher: Trasher = { url in
        var object: NSURL?
        try FileManager.default.trashItem(at: url, resultingItemURL: &object)
        guard let trashed = object as URL? else { throw ToolError("The Trash did not say where the item went.") }
        return trashed
    }

    static func move(_ urls: [URL], to folder: URL) throws -> TransferOutcome {
        try transfer(urls, to: folder, kind: .move)
    }

    static func copy(_ urls: [URL], to folder: URL) throws -> TransferOutcome {
        try transfer(urls, to: folder, kind: .copy)
    }

    private static func transfer(_ urls: [URL], to folder: URL, kind: UndoEntry.Kind) throws -> TransferOutcome {
        guard !urls.isEmpty else { throw ToolError("Choose a file first.") }
        var outcome = TransferOutcome()
        let manager = FileManager.default
        var isFolder: ObjCBool = false
        guard manager.fileExists(atPath: folder.path, isDirectory: &isFolder), isFolder.boolValue else {
            throw ToolError("The destination folder does not exist.")
        }
        for source in urls {
            if outcome.stopIfCancelled() { break }
            if kind == .move && FileSystem.sameLocation(source.deletingLastPathComponent(), folder) {
                outcome.notes.append("\(source.lastPathComponent) is already in that folder.")
                continue
            }
            if FileSystem.isInsideOrSame(folder, root: source) {
                outcome.failures.append("\(source.lastPathComponent): a folder cannot be moved or copied into itself.")
                continue
            }
            let destination = freeDestination(for: source, in: folder)
            do {
                switch kind {
                case .move: try manager.moveItem(at: source, to: destination)
                case .copy: try manager.copyItem(at: source, to: destination)
                case .trash: throw ToolError("Trash does not use a folder transfer.")
                }
                outcome.outputs.append(destination)
                outcome.undoEntries.append(UndoEntry(original: source, result: destination, kind: kind))
            } catch {
                outcome.failures.append("\(source.lastPathComponent): \(error.localizedDescription)")
            }
        }
        return try checked(outcome, nothing: "Nothing was transferred.")
    }

    static func trash(_ urls: [URL], trasher: Trasher = systemTrasher) throws -> TransferOutcome {
        guard !urls.isEmpty else { throw ToolError("Choose a file first.") }
        var outcome = TransferOutcome()
        for source in urls {
            if outcome.stopIfCancelled() { break }
            do {
                let result = try trasher(source)
                outcome.outputs.append(result)
                outcome.undoEntries.append(UndoEntry(original: source, result: result, kind: .trash))
            } catch {
                outcome.failures.append("\(source.lastPathComponent): \(error.localizedDescription)")
            }
        }
        return try checked(outcome, nothing: "Nothing was moved to the Trash.")
    }

    static func checked(_ outcome: TransferOutcome, nothing message: String) throws -> TransferOutcome {
        if outcome.outputs.isEmpty {
            try Task.checkCancellation()
            throw ToolError(outcome.failures.first ?? outcome.notes.first ?? message)
        }
        return outcome
    }

    static func freeDestination(for source: URL, in folder: URL) -> URL {
        let ext = source.pathExtension
        let base = source.deletingPathExtension().lastPathComponent
        return Output.free(in: folder, base: base, ext: ext)
    }
}

struct UndoReport: Sendable {
    var restored: [URL] = []
    var relocated: [URL] = []
    var failures: [String] = []
}

enum Undoer {
    static func closure(for entries: [UndoEntry], trasher: @escaping Trasher = FileTransfer.systemTrasher) -> @Sendable () throws -> JobResult {
        {
            let report = try perform(entries, trasher: trasher)
            let renamed = report.relocated.isEmpty ? nil
                : "Restored under a new name, because the old one was taken: " + report.relocated.map(\.lastPathComponent).joined(separator: ", ")
            if !report.failures.isEmpty {
                throw ToolError((["Some items could not be restored:"] + report.failures + [renamed].compactMap { $0 }).joined(separator: " "))
            }
            return JobResult(message: "Undone", detail: renamed, urls: report.relocated)
        }
    }

    static func perform(_ entries: [UndoEntry], trasher: Trasher = FileTransfer.systemTrasher) throws -> UndoReport {
        var report = UndoReport()
        let manager = FileManager.default
        for entry in entries.reversed() {
            switch entry.kind {
            case .copy:
                guard entry.resultStillMatches() else {
                    report.failures.append("\(entry.result.lastPathComponent) is no longer the file Navring made.")
                    continue
                }
                do { _ = try trasher(entry.result) }
                catch { report.failures.append("\(entry.result.lastPathComponent): \(error.localizedDescription)") }
            case .move, .trash:
                guard entry.resultStillMatches() else {
                    report.failures.append("\(entry.original.lastPathComponent) is no longer the file Navring moved.")
                    continue
                }
                let parent = entry.original.deletingLastPathComponent()
                guard entry.originalFolderStillMatches() else {
                    report.failures.append("\(entry.original.lastPathComponent): its old folder was replaced. The file is still at \(entry.result.path).")
                    continue
                }
                do {
                    try manager.createDirectory(at: parent, withIntermediateDirectories: true)
                    var target = entry.original
                    if manager.fileExists(atPath: target.path) {
                        target = Output.free(in: parent,
                                             base: entry.original.deletingPathExtension().lastPathComponent,
                                             ext: entry.original.pathExtension)
                    }
                    try manager.moveItem(at: entry.result, to: target)
                    report.restored.append(target)
                    if target != entry.original { report.relocated.append(target) }
                } catch {
                    report.failures.append("\(entry.original.lastPathComponent): \(error.localizedDescription)")
                }
            }
        }
        return report
    }
}

struct RenamePlan: Equatable, Sendable {
    var source: URL
    var target: URL
}

enum RenameEngine {
    static func plan(_ urls: [URL], pattern: String) throws -> [RenamePlan] {
        let trimmed = pattern.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw ToolError("Type a new name or pattern.") }
        guard !trimmed.contains("/") && !trimmed.contains("\0") else { throw ToolError("Names cannot contain slashes.") }
        var plans: [RenamePlan] = []
        var plannedNames = Set<String>()
        // Where the search for a free number got to, so a thousand files with one name do not each start again at 2
        var numbers: [URL: Int] = [:]
        for (index, source) in urls.enumerated() {
            var rendered = trimmed
                .replacingOccurrences(of: "{name}", with: source.deletingPathExtension().lastPathComponent)
                .replacingOccurrences(of: source.pathExtension.isEmpty ? ".{ext}" : "{ext}", with: source.pathExtension)
                .replacingOccurrences(of: "{ext}", with: source.pathExtension)
                .replacingOccurrences(of: "{n}", with: String(index + 1))
            if !trimmed.contains("{ext}") {
                if trimmed.contains("{name}") || trimmed.contains("{n}") {
                    if !source.pathExtension.isEmpty { rendered += "." + source.pathExtension }
                } else if urls.count > 1 {
                    if !source.pathExtension.isEmpty { rendered += "." + source.pathExtension }
                }
            }
            guard rendered != "." && rendered != ".." && !rendered.isEmpty else {
                throw ToolError("The pattern makes an empty name.")
            }
            var target = source.deletingLastPathComponent().appendingPathComponent(rendered)
            if target != source && !isCaseOnlyRename(from: source, to: target) {
                target = freeTarget(target, plannedNames: plannedNames, number: &numbers[target, default: 2])
            }
            plannedNames.insert(target.standardizedFileURL.path)
            if target != source { plans.append(RenamePlan(source: source, target: target)) }
        }
        return plans
    }

    private static func isCaseOnlyRename(from source: URL, to target: URL) -> Bool {
        guard source.deletingLastPathComponent().standardizedFileURL == target.deletingLastPathComponent().standardizedFileURL,
              source.standardizedFileURL.path.caseInsensitiveCompare(target.standardizedFileURL.path) == .orderedSame else { return false }
        let values = try? source.deletingLastPathComponent().resourceValues(forKeys: [.volumeSupportsCaseSensitiveNamesKey])
        return values?.volumeSupportsCaseSensitiveNames == false
    }

    private static func freeTarget(_ desired: URL, plannedNames: Set<String>, number: inout Int) -> URL {
        let manager = FileManager.default
        guard manager.fileExists(atPath: desired.path) || plannedNames.contains(desired.standardizedFileURL.path) else { return desired }
        let folder = desired.deletingLastPathComponent()
        let base = desired.deletingPathExtension().lastPathComponent
        let ext = desired.pathExtension
        while true {
            let name = "\(base) \(number)" + (ext.isEmpty ? "" : ".\(ext)")
            let candidate = folder.appendingPathComponent(name)
            if !manager.fileExists(atPath: candidate.path) && !plannedNames.contains(candidate.standardizedFileURL.path) { return candidate }
            number += 1
        }
    }

    static func apply(_ plans: [RenamePlan]) throws -> TransferOutcome {
        guard !plans.isEmpty else { throw ToolError("Nothing needs renaming.") }
        var outcome = TransferOutcome()
        var plannedNames = Set<String>()
        for plan in plans {
            if outcome.stopIfCancelled() { break }
            var target = plan.target
            if FileManager.default.fileExists(atPath: target.path), !isCaseOnlyRename(from: plan.source, to: target) {
                var number = 2
                target = freeTarget(target, plannedNames: plannedNames, number: &number)
                outcome.notes.append("\(plan.source.lastPathComponent) was renamed to \(target.lastPathComponent) because the planned name was taken.")
            }
            do {
                try FileManager.default.moveItem(at: plan.source, to: target)
                plannedNames.insert(target.standardizedFileURL.path)
                outcome.outputs.append(target)
                outcome.undoEntries.append(UndoEntry(original: plan.source, result: target, kind: .move))
            } catch {
                outcome.failures.append("\(plan.source.lastPathComponent): \(error.localizedDescription)")
            }
        }
        return try FileTransfer.checked(outcome, nothing: "Nothing was renamed.")
    }
}

enum DuplicateEngine {
    static func duplicate(_ urls: [URL]) throws -> TransferOutcome {
        guard !urls.isEmpty else { throw ToolError("Choose a file first.") }
        var outcome = TransferOutcome()
        for source in urls {
            if outcome.stopIfCancelled() { break }
            let destination = Output.sibling(of: source, suffix: "copy")
            do {
                try FileManager.default.copyItem(at: source, to: destination)
                outcome.outputs.append(destination)
                outcome.undoEntries.append(UndoEntry(original: source, result: destination, kind: .copy))
            } catch {
                outcome.failures.append("\(source.lastPathComponent): \(error.localizedDescription)")
            }
        }
        return try FileTransfer.checked(outcome, nothing: "Nothing was duplicated.")
    }
}

struct FileInfo: Sendable {
    var url: URL
    var size: Int64
    var kind: String
    var created: Date?
    var modified: Date?
    var dimensions: CGSize?
    var sha256: String?
}

enum FileInfoEngine {
    static func info(for url: URL) async throws -> FileInfo {
        let values = try url.resourceValues(forKeys: [.contentTypeKey, .creationDateKey, .contentModificationDateKey, .isDirectoryKey])
        let size = try totalSize(of: url)
        var dimensions: CGSize?
        if values.isDirectory != true, let source = CGImageSourceCreateWithURL(url as CFURL, nil),
           let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
           let width = properties[kCGImagePropertyPixelWidth] as? CGFloat,
           let height = properties[kCGImagePropertyPixelHeight] as? CGFloat {
            // Orientations 5 to 8 lie on their side
            let isTurned = (properties[kCGImagePropertyOrientation] as? Int ?? 1) >= 5
            dimensions = isTurned ? CGSize(width: height, height: width) : CGSize(width: width, height: height)
        } else if values.isDirectory != true,
                  values.contentType?.conforms(to: .pdf) == true,
                  let document = PDFDocument(url: url),
                  let page = document.page(at: 0) {
            dimensions = PDFGeometry.displaySize(for: page)
        } else if values.isDirectory != true,
                  values.contentType?.conforms(to: .movie) == true || values.contentType?.conforms(to: .video) == true {
            let asset = AVURLAsset(url: url)
            if let track = try? await asset.loadTracks(withMediaType: .video).first {
                if let (size, transform) = try? await track.load(.naturalSize, .preferredTransform) {
                    let shown = CGRect(origin: .zero, size: size).applying(transform)
                    dimensions = CGSize(width: shown.width.rounded(), height: shown.height.rounded())
                }
            }
        }
        let typeDescription = values.contentType?.localizedDescription ?? values.contentType?.identifier ?? "File"
        return FileInfo(url: url,
                        size: size,
                        kind: typeDescription,
                        created: values.creationDate,
                        modified: values.contentModificationDate,
                        dimensions: dimensions,
                        sha256: values.isDirectory == true ? nil : try sha256(of: url))
    }

    private static func totalSize(of url: URL) throws -> Int64 {
        let values = try url.resourceValues(forKeys: [.isDirectoryKey, .fileSizeKey])
        if values.isDirectory != true { return Int64(values.fileSize ?? 0) }
        guard let enumerator = FileManager.default.enumerator(at: url,
                                                              includingPropertiesForKeys: [.fileSizeKey, .isRegularFileKey],
                                                              options: []) else { return 0 }
        var total: Int64 = 0
        for case let child as URL in enumerator {
            let childValues = try child.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey])
            if childValues.isRegularFile == true { total += Int64(childValues.fileSize ?? 0) }
        }
        return total
    }

    private static func sha256(of url: URL) throws -> String {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        var hash = SHA256()
        while true {
            try Task.checkCancellation()
            // Without a pool every block read stays in memory until the whole file is done
            let data = try autoreleasepool { try handle.read(upToCount: 1024 * 1024) } ?? Data()
            if data.isEmpty { break }
            hash.update(data: data)
        }
        return hash.finalize().map { String(format: "%02x", $0) }.joined()
    }
}
