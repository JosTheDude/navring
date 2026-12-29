import Foundation

struct SupportCandidate: Identifiable, Hashable, Sendable {
    enum MatchKind: String, Sendable { case app, bundleID, groupContainer, exactName, leftover }
    var url: URL
    var reason: String
    var size: Int64
    var included: Bool
    var kind: MatchKind
    /// What was at `url` when the person saw it in the list.
    var identity: FileIdentity?
    var id: String { url.path }

    /// Something else may have taken the path since the list was made. That must not go to the Trash in its place.
    func requireUnchanged() throws {
        guard let identity, FileIdentity.at(url) == identity else {
            throw ToolError("It changed after the list was made. Scan again to see what is there now.")
        }
    }
}

struct AppIdentity: Sendable {
    var bundleID: String
    var name: String
    var url: URL?
}

struct UninstallScan: Sendable {
    var app: URL
    var identity: AppIdentity
    var candidates: [SupportCandidate]
}

enum AppIdentityReader {
    static func identity(for app: URL) throws -> AppIdentity {
        guard app.pathExtension.lowercased() == "app" else { throw ToolError("Uninstall works on applications.") }
        let infoURL = app.appendingPathComponent("Contents/Info.plist")
        guard let data = try? Data(contentsOf: infoURL),
              let info = try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
              let bundleID = info["CFBundleIdentifier"] as? String,
              !bundleID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw ToolError("The application's bundle id could not be read.")
        }
        let name = (info["CFBundleDisplayName"] as? String)
            ?? (info["CFBundleName"] as? String)
            ?? app.deletingPathExtension().lastPathComponent
        return AppIdentity(bundleID: bundleID, name: name, url: app)
    }
}

enum UninstallEngine {
    private static let libraryFolders = [
        "Application Support", "Application Scripts", "Caches", "Preferences", "Logs", "Containers", "Group Containers",
        "WebKit", "HTTPStorages", "Saved Application State", "LaunchAgents",
    ]

    static func inspect(appAt chosen: URL,
                        home: URL,
                        runningBundleIDs: Set<String>,
                        installedBundleIDs: Set<String> = [],
                        installedCopies: [URL] = [],
                        groupIDs explicitGroupIDs: Set<String>? = nil) throws -> UninstallScan {
        // Through a link, only the link would go to the Trash while the app stays without its data
        let isLink = (try? FileManager.default.destinationOfSymbolicLink(atPath: chosen.path)) != nil
        let app = isLink ? chosen.resolvingSymlinksInPath() : chosen
        let identity = try AppIdentityReader.identity(for: app)
        if let refusal = refusal(for: app, identity: identity) { throw ToolError(refusal) }
        if runningBundleIDs.contains(identity.bundleID) {
            throw ToolError("Quit \(identity.name) before uninstalling it.")
        }
        let groupIDs = explicitGroupIDs ?? entitlementGroupIDs(for: app)
        // "com.maker.App.beta" may be an app of its own, with its own data
        let otherApps = installedBundleIDs.union(runningBundleIDs).filter { $0.hasPrefix(identity.bundleID + ".") }
        // A second copy of the same app reads the same data, so removing one copy must not take it away
        let otherCopy = installedCopies.first { !FileSystem.sameLocation($0, app) }
        // "com.maker" would claim everything that maker ships
        let isSpecific = identity.bundleID.split(separator: ".").count >= 3
        var candidates = [SupportCandidate(url: app,
                                           reason: "Application",
                                           size: diskSize(at: app),
                                           included: true,
                                           kind: .app,
                                           identity: FileIdentity.at(app))]
        let library = home.appendingPathComponent("Library", isDirectory: true)
        let scanFolders = libraryFolders.map { ($0, library.appendingPathComponent($0, isDirectory: true)) }
            + [("Preferences", library.appendingPathComponent("Preferences/ByHost", isDirectory: true))]
        for (folderName, folder) in scanFolders {
            guard let children = try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]) else { continue }
            for child in children.sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) {
                let fileName = child.lastPathComponent
                if otherApps.contains(where: { matchesBundleID(fileName, bundleID: $0) }) { continue }
                // Group data may belong to several apps, so it counts as shared even when it is named after this one
                let groupMatch = ["Group Containers", "Application Scripts"].contains(folderName) && groupIDs.contains(fileName)
                if folderName == "Group Containers", !groupMatch { continue }
                let bundleMatch = !groupMatch && matchesBundleID(fileName, bundleID: identity.bundleID)
                let nameMatch = allowsNameMatching(identity.name) && matchesExactName(fileName, appName: identity.name)
                guard bundleMatch || groupMatch || nameMatch else { continue }
                let kind: SupportCandidate.MatchKind = bundleMatch ? .bundleID : groupMatch ? .groupContainer : .exactName
                var reason: String
                switch kind {
                case .bundleID: reason = "Bundle id in \(folderName)"
                case .groupContainer: reason = "May be shared with other apps by this maker — check before deleting"
                case .exactName: reason = "Exact name in \(folderName) — check before deleting"
                case .app, .leftover: reason = folderName
                }
                if let otherCopy { reason = "Also used by the copy at \(otherCopy.path)" }
                candidates.append(SupportCandidate(url: child,
                                                   reason: reason,
                                                   size: diskSize(at: child),
                                                   included: otherCopy == nil && bundleMatch && (isSpecific || fileName == identity.bundleID),
                                                   kind: kind,
                                                   identity: FileIdentity.at(child)))
            }
        }
        return UninstallScan(app: app, identity: identity, candidates: candidates)
    }

    static func trash(_ scan: UninstallScan,
                      candidates: [SupportCandidate],
                      home: URL,
                      runningBundleIDs: () -> Set<String> = { [] },
                      trasher: Trasher = FileTransfer.systemTrasher) throws -> TransferOutcome {
        if runningBundleIDs().contains(scan.identity.bundleID) { throw ToolError("Quit \(scan.identity.name) before uninstalling it.") }
        let selected = candidates.filter { $0.included && $0.kind == .app } + candidates.filter { $0.included && $0.kind != .app }
        guard !selected.isEmpty else { throw ToolError("Tick at least one item first.") }
        var outcome = TransferOutcome()
        for candidate in selected {
            if outcome.stopIfCancelled() { break }
            do {
                if candidate.kind == .app {
                    try validateApplicationStillSafe(candidate.url, expected: scan.identity)
                } else {
                    try validateSupportPath(candidate.url, home: home)
                    // Asked again for every item: the app, or a helper that shares its data, may have started meanwhile
                    let inUse = runningBundleIDs().contains { id in
                        id == scan.identity.bundleID
                            || id.hasPrefix(scan.identity.bundleID + ".") && matchesBundleID(candidate.url.lastPathComponent, bundleID: id)
                    }
                    if inUse { throw ToolError("\(scan.identity.name) is running, so its data was left alone.") }
                }
                try candidate.requireUnchanged()
                let result = try trasher(candidate.url)
                outcome.outputs.append(result)
                outcome.undoEntries.append(UndoEntry(original: candidate.url, result: result, kind: .trash))
            } catch {
                // Keep the data of an app that would not go
                if candidate.kind == .app { throw error }
                outcome.failures.append("\(candidate.url.lastPathComponent): \(error.localizedDescription)")
            }
        }
        return try FileTransfer.checked(outcome, nothing: "Nothing was moved to the Trash.")
    }

    static func refusal(for app: URL, identity: AppIdentity) -> String? {
        let paths = [app.standardizedFileURL.path, app.resolvingSymlinksInPath().standardizedFileURL.path]
        if paths.contains(where: { $0 == "/System" || $0.hasPrefix("/System/") }) { return "System applications cannot be uninstalled." }
        if identity.bundleID.lowercased().hasPrefix("com.apple.") { return "Apple applications cannot be uninstalled." }
        if identity.name.caseInsensitiveCompare("Navring") == .orderedSame
            || identity.bundleID.caseInsensitiveCompare("io.github.josthedude.Navring") == .orderedSame
            || identity.bundleID.caseInsensitiveCompare(Bundle.main.bundleIdentifier ?? "") == .orderedSame {
            return "Navring cannot uninstall itself."
        }
        return nil
    }

    static func matchesBundleID(_ fileName: String, bundleID: String) -> Bool {
        fileName == bundleID || fileName.hasPrefix(bundleID + ".")
    }

    static func matchesExactName(_ fileName: String, appName: String) -> Bool {
        fileName == appName || fileName == appName + ".plist"
    }

    static func allowsNameMatching(_ appName: String) -> Bool {
        let folded = appName.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard folded.count >= 5 else { return false }
        let generic: Set<String> = [
            "notes", "mail", "data", "files", "photos", "music", "library", "caches", "helper", "backup",
            "documents", "desktop", "downloads", "preferences", "settings", "system", "application",
        ]
        return !generic.contains(folded)
    }

    static func validateSupportPath(_ url: URL, home: URL) throws {
        let lexicalRoot = home.appendingPathComponent("Library", isDirectory: true).standardizedFileURL
        let resolvedRoot = FileSystem.realPathURL(for: lexicalRoot) ?? lexicalRoot.resolvingSymlinksInPath().standardizedFileURL
        let lexical = url.standardizedFileURL
        let resolved = FileSystem.realPathURL(for: lexical) ?? url.resolvingSymlinksInPath().standardizedFileURL
        let allowed = libraryFolders.map { folder in
            (lexical: lexicalRoot.appendingPathComponent(folder, isDirectory: true).standardizedFileURL,
             resolved: resolvedRoot.appendingPathComponent(folder, isDirectory: true).standardizedFileURL)
        }
        func insideAllowedRoot(_ path: URL) -> Bool {
            allowed.contains { roots in
                isInside(path, root: roots.lexical) || isInside(path, root: roots.resolved)
            }
        }
        let allowedRootPaths = Set(allowed.flatMap { [$0.lexical.path, $0.resolved.path] })
        guard insideAllowedRoot(lexical), insideAllowedRoot(resolved),
              !allowedRootPaths.contains(lexical.path), !allowedRootPaths.contains(resolved.path) else {
            throw ToolError("The path is not safely inside an allowed Library folder.")
        }
    }

    static func validateApplicationStillSafe(_ app: URL, expected: AppIdentity) throws {
        let identity = try AppIdentityReader.identity(for: app)
        guard identity.bundleID == expected.bundleID else { throw ToolError("The application changed since it was scanned.") }
        if let refusal = refusal(for: app, identity: identity) { throw ToolError(refusal) }
    }

    static func isInside(_ url: URL, root: URL) -> Bool {
        let path = url.standardizedFileURL.path
        let rootPath = root.standardizedFileURL.path
        return path == rootPath || path.hasPrefix(rootPath + "/")
    }

    static func entitlementGroupIDs(for app: URL) -> Set<String> {
        let outputURL = Output.temporary(ext: "plist")
        defer { try? FileManager.default.removeItem(at: outputURL) }
        do {
            guard FileManager.default.createFile(atPath: outputURL.path, contents: nil) else { return [] }
            let output = try FileHandle(forWritingTo: outputURL)
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/codesign")
            process.arguments = ["-d", "--xml", "--entitlements", "-", app.path]
            process.standardOutput = output
            process.standardError = FileHandle.nullDevice
            try process.run()
            process.waitUntilExit()
            try output.close()
            guard process.terminationStatus == 0 else { return [] }
            let data = try Data(contentsOf: outputURL)
            guard let plist = try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any] else { return [] }
            let groups = (plist["com.apple.security.application-groups"] as? [String]) ?? []
            return Set(groups)
        } catch {
            return []
        }
    }

    static func diskSize(at url: URL) -> Int64 {
        let values = try? url.resourceValues(forKeys: [.isDirectoryKey, .fileSizeKey, .isSymbolicLinkKey])
        if values?.isSymbolicLink == true || values?.isDirectory != true { return Int64(values?.fileSize ?? 0) }
        guard let enumerator = FileManager.default.enumerator(at: url,
                                                              includingPropertiesForKeys: [.fileSizeKey, .isRegularFileKey],
                                                              options: []) else { return 0 }
        var total: Int64 = 0
        for case let child as URL in enumerator {
            if let childValues = try? child.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey]),
               childValues.isRegularFile == true {
                total += Int64(childValues.fileSize ?? 0)
            }
        }
        return total
    }
}

enum LeftoversEngine {
    private static let libraryFolders = [
        "Application Support", "Application Scripts", "Caches", "Preferences", "Logs", "Containers", "WebKit", "HTTPStorages",
        "Saved Application State", "LaunchAgents",
    ]

    static func scan(home: URL, applicationsRoots: [URL]) throws -> [SupportCandidate] {
        let installed = installedIdentities(applicationsRoots: applicationsRoots)
        let bundleIDs = Set(installed.map { $0.bundleID.lowercased() })
        let names = Set(installed.map(\.name))
        var candidates: [SupportCandidate] = []
        let library = home.appendingPathComponent("Library", isDirectory: true)
        let scanFolders = libraryFolders.map { ($0, library.appendingPathComponent($0, isDirectory: true)) }
            + [("Preferences", library.appendingPathComponent("Preferences/ByHost", isDirectory: true))]
        for (folderName, folder) in scanFolders {
            guard let children = try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]) else { continue }
            for child in children.sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) {
                let fileName = child.lastPathComponent
                if folder.lastPathComponent == "Preferences" && fileName == "ByHost" { continue }
                if isReverseDomainNamed(fileName) {
                    if fileName.lowercased().hasPrefix("com.apple.") { continue }
                    if bundleIDs.contains(where: { UninstallEngine.matchesBundleID(fileName.lowercased(), bundleID: $0) }) { continue }
                } else {
                    let baseName = (fileName as NSString).deletingPathExtension
                    let matchesInstalledName = names.contains { installed in
                        installed.caseInsensitiveCompare(fileName) == .orderedSame || installed.caseInsensitiveCompare(baseName) == .orderedSame
                    }
                    guard UninstallEngine.allowsNameMatching(baseName), !matchesInstalledName else { continue }
                }
                candidates.append(SupportCandidate(url: child,
                                                   reason: "No matching app in \(folderName)",
                                                   size: UninstallEngine.diskSize(at: child),
                                                   included: false,
                                                   kind: .leftover,
                                                   identity: FileIdentity.at(child)))
            }
        }
        return candidates
    }

    static func trash(_ candidates: [SupportCandidate], home: URL, trasher: Trasher = FileTransfer.systemTrasher) throws -> TransferOutcome {
        let selected = candidates.filter(\.included)
        guard !selected.isEmpty else { throw ToolError("Tick at least one item first.") }
        var outcome = TransferOutcome()
        for candidate in selected {
            if outcome.stopIfCancelled() { break }
            do {
                try UninstallEngine.validateSupportPath(candidate.url, home: home)
                try candidate.requireUnchanged()
                let result = try trasher(candidate.url)
                outcome.outputs.append(result)
                outcome.undoEntries.append(UndoEntry(original: candidate.url, result: result, kind: .trash))
            } catch {
                outcome.failures.append("\(candidate.url.lastPathComponent): \(error.localizedDescription)")
            }
        }
        return try FileTransfer.checked(outcome, nothing: "Nothing was moved to the Trash.")
    }

    static func applicationsRoots(home: URL) -> [URL] {
        ["/Applications", "/System/Applications", "/System/Library/CoreServices"].map { URL(fileURLWithPath: $0, isDirectory: true) }
            + [home.appendingPathComponent("Applications", isDirectory: true)]
    }

    static func installedIdentities(applicationsRoots: [URL]) -> [AppIdentity] {
        var identities: [AppIdentity] = []
        for root in applicationsRoots {
            collectApplications(in: root, depth: 2, into: &identities)
        }
        return identities
    }

    private static func collectApplications(in folder: URL, depth: Int, into identities: inout [AppIdentity]) {
        guard depth >= 0,
              let children = try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles]) else { return }
        for child in children {
            if child.pathExtension.lowercased() == "app" {
                if let identity = try? AppIdentityReader.identity(for: child) { identities.append(identity) }
            } else if depth > 0,
                      (try? child.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true,
                      !child.lastPathComponent.hasSuffix(".lproj") {
                collectApplications(in: child, depth: depth - 1, into: &identities)
            }
        }
    }

    private static func isReverseDomainNamed(_ fileName: String) -> Bool {
        var base = fileName
        if base.lowercased().hasSuffix(".plist") { base = String(base.dropLast(".plist".count)) }
        let parts = base.split(separator: ".", omittingEmptySubsequences: true)
        guard parts.count >= 3 else { return false }
        return parts.allSatisfy { part in part.allSatisfy { $0.isLetter || $0.isNumber || $0 == "-" } }
    }
}
