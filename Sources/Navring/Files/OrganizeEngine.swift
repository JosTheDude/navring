import Foundation
import UniformTypeIdentifiers

enum OrganizeCategory: String, CaseIterable, Sendable {
    case images = "Images"
    case documents = "Documents"
    case pdfs = "PDFs"
    case videos = "Videos"
    case audio = "Audio"
    case archives = "Archives"
    case apps = "Apps"
    case screenshots = "Screenshots"
    case other = "Other"
}

struct OrganizeListingItem: Equatable, Sendable {
    var url: URL
    var isDirectory: Bool
    var isHidden: Bool
}

struct OrganizeMove: Equatable, Sendable {
    var source: URL
    var target: URL
    var category: OrganizeCategory
    /// What was at `source` when the plan was shown.
    var identity: FileIdentity?
}

enum OrganizeEngine {
    /// Pure planner: a listing in, moves out. `existingNames` is keyed by category folder name.
    static func plan(items: [OrganizeListingItem], folder: URL, existingNames: [String: Set<String>] = [:]) -> [OrganizeMove] {
        var used = existingNames
        var moves: [OrganizeMove] = []
        for item in items where !item.isHidden {
            let ext = item.url.pathExtension.lowercased()
            let isApp = ext == "app"
            // A browser is still writing these
            guard !["crdownload", "part", "partial", "download", "opdownload"].contains(ext) else { continue }
            guard !item.isDirectory || isApp else { continue }
            guard item.url.deletingLastPathComponent().standardizedFileURL == folder.standardizedFileURL else { continue }
            let category = self.category(for: item.url)
            let categoryFolder = folder.appendingPathComponent(category.rawValue, isDirectory: true)
            let name = freeName(item.url.lastPathComponent, in: category.rawValue, used: &used)
            moves.append(OrganizeMove(source: item.url,
                                      target: categoryFolder.appendingPathComponent(name),
                                      category: category))
        }
        return moves
    }

    static func scan(folder: URL, home: URL) throws -> [OrganizeMove] {
        try validateFolder(folder, home: home)
        try validateCategoryFolders(in: folder)
        let children = try FileManager.default.contentsOfDirectory(at: folder,
                                                                   includingPropertiesForKeys: [.isDirectoryKey, .isHiddenKey],
                                                                   options: [])
        var listing: [OrganizeListingItem] = []
        var existing: [String: Set<String>] = [:]
        for child in children.sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) {
            let values = try child.resourceValues(forKeys: [.isDirectoryKey, .isHiddenKey, .isSymbolicLinkKey])
            if values.isSymbolicLink == true { continue } // a relative link breaks when it moves
            listing.append(OrganizeListingItem(url: child,
                                               isDirectory: values.isDirectory == true,
                                               isHidden: values.isHidden == true))
        }
        for category in OrganizeCategory.allCases {
            let categoryFolder = folder.appendingPathComponent(category.rawValue, isDirectory: true)
            if let names = try? FileManager.default.contentsOfDirectory(atPath: categoryFolder.path) {
                existing[category.rawValue] = Set(names)
            }
        }
        return plan(items: listing, folder: folder, existingNames: existing).map { move in
            var move = move
            move.identity = FileIdentity.at(move.source)
            return move
        }
    }

    static func validateFolder(_ folder: URL, home: URL) throws {
        let folderReal = FileSystem.realPathURL(for: folder) ?? folder.resolvingSymlinksInPath().standardizedFileURL
        let homeReal = FileSystem.realPathURL(for: home) ?? home.resolvingSymlinksInPath().standardizedFileURL
        let paths = [folder.standardizedFileURL.path, folderReal.path].map { $0.lowercased() }
        let homePaths = [home.standardizedFileURL.path, homeReal.path].map { $0.lowercased() }
        for path in paths {
            if path == "/" { throw ToolError("The whole disk cannot be organized.") }
            if homePaths.contains(path) { throw ToolError("Your home folder cannot be organized.") }
            if path == "/users" { throw ToolError("The Users folder cannot be organized.") }
            let forbidden = ["/system", "/library", "/applications", "/usr", "/bin", "/sbin", "/etc", "/private/etc", "/opt"]
                + homePaths.flatMap { [$0 + "/library", $0 + "/applications"] }
            for root in forbidden where path == root || path.hasPrefix(root + "/") {
                throw ToolError("System, Library and Applications folders cannot be organized.")
            }
        }
    }

    private static func validateCategoryFolders(in folder: URL) throws {
        for category in OrganizeCategory.allCases {
            let categoryFolder = folder.appendingPathComponent(category.rawValue, isDirectory: true)
            guard FileManager.default.fileExists(atPath: categoryFolder.path) else { continue }
            let values = try categoryFolder.resourceValues(forKeys: [.isSymbolicLinkKey, .isDirectoryKey])
            if values.isSymbolicLink == true { throw ToolError("\(category.rawValue) is a link. Move it aside before organizing.") }
            if values.isDirectory != true { throw ToolError("\(category.rawValue) is not a folder.") }
        }
    }

    static func apply(_ moves: [OrganizeMove], folder: URL, home: URL) throws -> TransferOutcome {
        guard !moves.isEmpty else { throw ToolError("There is nothing to organize.") }
        try validateFolder(folder, home: home)
        try validateCategoryFolders(in: folder)
        var outcome = TransferOutcome()
        let manager = FileManager.default
        for move in moves {
            if outcome.stopIfCancelled() { break }
            do {
                guard move.source.deletingLastPathComponent().standardizedFileURL == folder.standardizedFileURL else {
                    throw ToolError("The file is no longer loose in the folder.")
                }
                let categoryFolder = folder.appendingPathComponent(move.category.rawValue, isDirectory: true)
                guard move.target.deletingLastPathComponent().standardizedFileURL == categoryFolder.standardizedFileURL else {
                    throw ToolError("The move does not stay in its category folder.")
                }
                guard let now = FileIdentity.at(move.source) else { throw ToolError("The file is no longer there.") }
                guard now == move.identity else { throw ToolError("It changed after the plan was made, so it stayed where it is.") }
                try manager.createDirectory(at: categoryFolder, withIntermediateDirectories: true)
                var target = move.target
                if manager.fileExists(atPath: target.path) {
                    target = Output.free(in: categoryFolder,
                                         base: move.target.deletingPathExtension().lastPathComponent,
                                         ext: move.target.pathExtension)
                    outcome.notes.append("\(move.source.lastPathComponent) went to \(target.lastPathComponent) because the planned name was taken.")
                }
                try manager.moveItem(at: move.source, to: target)
                outcome.outputs.append(target)
                outcome.undoEntries.append(UndoEntry(original: move.source, result: target, kind: .move))
            } catch {
                outcome.failures.append("\(move.source.lastPathComponent): \(error.localizedDescription)")
            }
        }
        return try FileTransfer.checked(outcome, nothing: "Nothing was organized.")
    }

    static func category(for url: URL) -> OrganizeCategory {
        let name = url.lastPathComponent.lowercased()
        let type = (try? url.resourceValues(forKeys: [.contentTypeKey]))?.contentType
            ?? UTType(filenameExtension: url.pathExtension.lowercased())
        if name.hasPrefix("screenshot") || name.hasPrefix("screen shot") { return .screenshots }
        if url.pathExtension.lowercased() == "app" { return .apps }
        if let type {
            if type.conforms(to: .pdf) { return .pdfs }
            if type.conforms(to: .image) { return .images }
            if type.conforms(to: .movie) || type.conforms(to: .video) { return .videos }
            if type.conforms(to: .audio) { return .audio }
            if type.conforms(to: .zip) || type.conforms(to: .archive) { return .archives }
            if type.conforms(to: .text) || type.conforms(to: .rtf) || type.conforms(to: .rtfd)
                || type.conforms(to: .spreadsheet) || type.conforms(to: .presentation)
                || type.identifier == "org.openxmlformats.wordprocessingml.document"
                || type.identifier == "com.microsoft.word.doc" { return .documents }
        }
        let archives: Set<String> = ["zip", "tar", "gz", "tgz", "bz2", "xz", "7z", "rar", "dmg", "pkg"]
        if archives.contains(url.pathExtension.lowercased()) { return .archives }
        let documents: Set<String> = ["doc", "docx", "rtf", "rtfd", "txt", "md", "markdown", "html", "htm", "pages", "numbers", "key", "xls", "xlsx", "ppt", "pptx", "csv"]
        return documents.contains(url.pathExtension.lowercased()) ? .documents : .other
    }

    private static func freeName(_ name: String, in category: String, used: inout [String: Set<String>]) -> String {
        var names = used[category] ?? []
        guard !names.contains(name) else {
            let ext = (name as NSString).pathExtension
            let base = ext.isEmpty ? name : String(name.dropLast(ext.count + 1))
            var number = 2
            while true {
                let candidate = "\(base) \(number)" + (ext.isEmpty ? "" : ".\(ext)")
                if !names.contains(candidate) {
                    names.insert(candidate)
                    used[category] = names
                    return candidate
                }
                number += 1
            }
        }
        names.insert(name)
        used[category] = names
        return name
    }
}

enum FinderBridge {
    /// Static script only: no paths or other values are interpolated into AppleScript source.
    static func frontFolder() throws -> URL {
        let source = """
        tell application "Finder"
            if (count of Finder windows) is 0 then return ""
            return POSIX path of (target of front Finder window as alias)
        end tell
        """
        var error: NSDictionary?
        guard let script = NSAppleScript(source: source), let result = script.executeAndReturnError(&error).stringValue else {
            throw ToolError(automationMessage(error: error))
        }
        if let error {
            throw ToolError(automationMessage(error: error))
        }
        guard !result.isEmpty else { throw ToolError("Open a Finder folder first.") }
        return URL(fileURLWithPath: result).standardizedFileURL
    }

    private static func automationMessage(error: NSDictionary?) -> String {
        let number = (error?[NSAppleScript.errorNumber] as? Int) ?? 0
        if number == -1743 || number == -1744 {
            return "Navring needs permission to control Finder. Allow it in Privacy & Security > Automation."
        }
        return (error?[NSAppleScript.errorMessage] as? String) ?? "Finder did not answer."
    }
}
