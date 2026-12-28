import AppKit
import CryptoKit
import SwiftUI

enum FilesModule: Module {
    static var items: [RingItem] {
        let contentRings: Set<RingKind> = [.image, .video, .audio, .pdf]
        var result: [RingItem] = [
            RingItem(id: "file.menu",
                     title: "File tools",
                     symbol: "folder",
                     rings: contentRings,
                     children: fileOperations(prefix: "file.menu", rings: contentRings)),
        ]
        result.append(contentsOf: fileOperations(prefix: "file", rings: [.file]))
        result.append(RingItem(id: "file.leftovers", title: "App leftovers", symbol: "questionmark.folder", rings: [.starter], run: { _ in
            openLeftovers()
        }))
        result.append(RingItem(id: "file.organize", title: "Organize folder", symbol: "tray.full", rings: [.starter], run: { _ in
            openOrganize()
        }))
        result.append(RingItem(id: "file.openShelf", title: "Open shelf", symbol: "tray", rings: [.starter], run: { _ in
            ShelfOpener.open()
        }))
        return result
    }

    static var settings: [SettingsPane] {
        [SettingsPane(id: "files", title: "Files", symbol: "folder") { AnyView(FilesSettingsView()) }]
    }

    static var snapshots: [Snapshot] {
        let scanImage = snapshotImageFile()
        let renameURLs = [URL(fileURLWithPath: "/tmp/photo one.jpg"), URL(fileURLWithPath: "/tmp/photo two.jpg")]
        let sampleScan = UninstallScan(app: URL(fileURLWithPath: "/Applications/Nova Notes.app"),
                                       identity: AppIdentity(bundleID: "com.example.NovaNotes", name: "Nova Notes"),
                                       candidates: [
                                           SupportCandidate(url: URL(fileURLWithPath: "/Applications/Nova Notes.app"), reason: "Application", size: 48_300_000, included: true, kind: .app),
                                           SupportCandidate(url: URL(fileURLWithPath: "/tmp/home/Library/Caches/com.example.NovaNotes"), reason: "Bundle id in Caches", size: 12_400_000, included: true, kind: .bundleID),
                                           SupportCandidate(url: URL(fileURLWithPath: "/tmp/home/Library/Application Support/Nova Notes"), reason: "Exact name in Application Support — check before deleting", size: 4_200_000, included: false, kind: .exactName),
                                       ])
        let sampleLeftovers = [
            SupportCandidate(url: URL(fileURLWithPath: "/tmp/home/Library/Caches/com.old.Editor"), reason: "No matching app in Caches", size: 31_000_000, included: false, kind: .leftover),
            SupportCandidate(url: URL(fileURLWithPath: "/tmp/home/Library/Preferences/com.old.Editor.plist"), reason: "No matching app in Preferences", size: 12_000, included: false, kind: .leftover),
        ]
        let sampleMoves = [
            OrganizeMove(source: URL(fileURLWithPath: "/tmp/Desktop/photo.jpg"), target: URL(fileURLWithPath: "/tmp/Desktop/Images/photo.jpg"), category: .images),
            OrganizeMove(source: URL(fileURLWithPath: "/tmp/Desktop/report.pdf"), target: URL(fileURLWithPath: "/tmp/Desktop/PDFs/report.pdf"), category: .pdfs),
            OrganizeMove(source: URL(fileURLWithPath: "/tmp/Desktop/notes.txt"), target: URL(fileURLWithPath: "/tmp/Desktop/Documents/notes.txt"), category: .documents),
        ]
        let shelfEntries = [
            ShelfEntry(id: UUID(), url: URL(fileURLWithPath: "/tmp/contract.pdf"), added: Date().addingTimeInterval(-3600), bookmark: Data()),
            ShelfEntry(id: UUID(), url: scanImage, added: Date().addingTimeInterval(-7200), bookmark: Data()),
        ]
        let floatModel = FloatModel()
        floatModel.add([scanImage, URL(fileURLWithPath: "/tmp/contract.pdf")])
        floatModel.setExpanded(true)
        let collapsedFloat = FloatModel()
        collapsedFloat.add([scanImage, URL(fileURLWithPath: "/tmp/contract.pdf")])
        let info = FileInfo(url: scanImage,
                            size: 4_820_000,
                            kind: "PNG image",
                            created: Date().addingTimeInterval(-86400),
                            modified: Date().addingTimeInterval(-3600),
                            dimensions: CGSize(width: 3024, height: 4032),
                            sha256: "9f86d081884c7d659a2feaa0c55ad015a3bf4f1b2b0b822cd15d6c15b0f00a08")
        return [
            Snapshot(name: "files-rename", size: CGSize(width: 560, height: 420)) { AnyView(RenameView(urls: renameURLs, pattern: "scan {n}.{ext}")) },
            Snapshot(name: "files-organize", size: CGSize(width: 640, height: 500)) { AnyView(OrganizeView(folder: URL(fileURLWithPath: "/tmp/Desktop", isDirectory: true), previewMoves: sampleMoves)) },
            Snapshot(name: "files-uninstall", size: CGSize(width: 640, height: 500)) { AnyView(UninstallView(appURL: sampleScan.app, preview: sampleScan)) },
            Snapshot(name: "files-leftovers", size: CGSize(width: 620, height: 460)) { AnyView(LeftoversView(preview: sampleLeftovers)) },
            Snapshot(name: "files-shelf", size: CGSize(width: 500, height: 440)) { AnyView(ShelfView(model: ShelfModel(entries: shelfEntries))) },
            Snapshot(name: "files-float-expanded", size: CGSize(width: 360, height: 230)) { AnyView(FloatView(model: floatModel)) },
            Snapshot(name: "files-float-collapsed", size: CGSize(width: 118, height: 72)) { AnyView(FloatView(model: collapsedFloat)) },
            Snapshot(name: "files-info", size: CGSize(width: 500, height: 420)) { AnyView(FileInfoView(info: info)) },
            Snapshot(name: "files-settings", size: CGSize(width: 520, height: 380)) { AnyView(FilesSettingsView(previewFavorites: [])) },
        ]
    }

    private static func snapshotImageFile() -> URL {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("navring-files-snapshot-fixtures", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let file = folder.appendingPathComponent("scan.png")
        if FileManager.default.fileExists(atPath: file.path) { return file }
        let size = NSSize(width: 96, height: 96)
        guard let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil,
                                            pixelsWide: Int(size.width),
                                            pixelsHigh: Int(size.height),
                                            bitsPerSample: 8,
                                            samplesPerPixel: 4,
                                            hasAlpha: true,
                                            isPlanar: false,
                                            colorSpaceName: .deviceRGB,
                                            bytesPerRow: 0,
                                            bitsPerPixel: 0) else { return file }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
        let rect = NSRect(origin: .zero, size: size)
        NSGradient(colors: [NSColor.systemTeal, NSColor.systemBlue])?.draw(in: rect, angle: -35)
        NSColor.white.withAlphaComponent(0.3).setFill()
        NSBezierPath(ovalIn: NSRect(x: 12, y: 48, width: 50, height: 50)).fill()
        NSColor.white.withAlphaComponent(0.75).setFill()
        NSBezierPath(roundedRect: NSRect(x: 20, y: 18, width: 56, height: 34), xRadius: 8, yRadius: 8).fill()
        NSGraphicsContext.restoreGraphicsState()
        if let data = bitmap.representation(using: .png, properties: [:]) {
            try? data.write(to: file, options: .atomic)
        }
        return file
    }

    static func stop() {
        FloatController.shared.close()
    }

    private static func fileOperations(prefix: String, rings: Set<RingKind>) -> [RingItem] {
        [
            convertItem(id: "\(prefix).convert", rings: rings),
            actionItem("\(prefix).uninstall", "Uninstall", "minus.circle", rings, accepts: { urls in
                urls.count == 1 && urls[0].pathExtension.lowercased() == "app"
            }) { context in openUninstall(context.urls) },
            actionItem("\(prefix).float", "Float", "pin", rings) { context in
                FloatController.shared.add(context.urls)
            },
            actionItem("\(prefix).airdrop", "AirDrop", "airplayaudio", rings) { context in
                shareByAirDrop(context.urls)
            },
            transferItem(id: "\(prefix).moveTo", title: "Move to", copy: false, rings: rings),
            transferItem(id: "\(prefix).copyTo", title: "Copy to", copy: true, rings: rings),
            actionItem("\(prefix).terminal", "Open in Terminal", "terminal", rings) { context in
                openTerminal(context.urls)
            },
            actionItem("\(prefix).copyPath", "Copy path", "link", rings) { context in
                copyText(context.urls.map(\.path).joined(separator: "\n"), message: "Path copied")
            },
            actionItem("\(prefix).copyName", "Copy name", "textformat", rings) { context in
                copyText(context.urls.map(\.lastPathComponent).joined(separator: "\n"), message: "Name copied")
            },
            actionItem("\(prefix).rename", "Rename", "pencil", rings) { context in
                openRename(context.urls)
            },
            actionItem("\(prefix).duplicate", "Duplicate", "plus.square.on.square", rings) { context in
                duplicate(context.urls)
            },
            actionItem("\(prefix).zip", "Zip", "archivebox", rings) { context in
                zip(context.urls)
            },
            actionItem("\(prefix).unzip", "Unzip", "archivebox.fill", rings, accepts: { urls in
                !urls.isEmpty && urls.allSatisfy { $0.pathExtension.lowercased() == "zip" }
            }) { context in unzip(context.urls) },
            actionItem("\(prefix).shelf", "Add to shelf", "tray.and.arrow.down", rings) { context in
                addToShelf(context.urls)
            },
            actionItem("\(prefix).info", "Info", "info.circle", rings) { context in
                openInfo(context.urls)
            },
            actionItem("\(prefix).trash", "Move to Trash", "trash", rings) { context in
                trash(context.urls)
            },
        ]
    }

    private static func actionItem(_ id: String,
                                   _ title: String,
                                   _ symbol: String,
                                   _ rings: Set<RingKind>,
                                   accepts: @escaping ([URL]) -> Bool = { _ in true },
                                   run: @escaping @MainActor (RingContext) -> Void) -> RingItem {
        RingItem(id: id, title: title, symbol: symbol, rings: rings, accepts: accepts, run: run)
    }

    private static func convertItem(id: String, rings: Set<RingKind>) -> RingItem {
        let children = DocumentTarget.allCases.map { target in
            actionItem("\(id).\(target.rawValue)", "To \(target.title)", target == .pdf ? "doc.richtext" : "doc", rings, accepts: { urls in
                urls.contains { DocumentConverter.supports($0, target: target) }
            }) { context in
                convert(context.urls, to: target)
            }
        }
        return RingItem(id: id, title: "Convert", symbol: "arrow.up.doc", rings: rings, children: children, accepts: { urls in
            urls.contains { url in
                DocumentTarget.allCases.contains { target in
                    DocumentConverter.supports(url, target: target)
                }
            }
        })
    }

    private static func transferItem(id: String, title: String, copy: Bool, rings: Set<RingKind>) -> RingItem {
        RingItem(id: id, title: title, symbol: copy ? "doc.on.doc" : "arrow.right.doc.on.clipboard", rings: rings, dynamicChildren: { _ in
            var folders: [URL] = []
            for folder in FolderMemory.favorites() + FolderMemory.recents() where !folders.contains(folder) { folders.append(folder) }
            var children = folders.map { folder in
                RingItem(id: "\(id).folder.\(folderToken(folder))", title: folder.lastPathComponent, symbol: "folder", rings: rings, run: { context in
                    transfer(context.urls, to: folder, copy: copy)
                })
            }
            children.append(RingItem(id: "\(id).choose", title: "Choose folder…", symbol: "folder.badge.plus", rings: rings, run: { context in
                chooseTransferFolder(urls: context.urls, copy: copy)
            }))
            return children
        })
    }

    // MARK: Actions

    private static func convert(_ urls: [URL], to target: DocumentTarget) {
        Jobs.run("Convert to \(target.title)") { progress in
            var outputs: [URL] = []
            var failures: [String] = []
            for (index, url) in urls.enumerated() {
                try Task.checkCancellation()
                do {
                    outputs.append(try await DocumentConverter.convert(url, to: target))
                } catch {
                    failures.append("\(url.lastPathComponent): \(error.localizedDescription)")
                }
                progress(Double(index + 1) / Double(urls.count))
            }
            if outputs.isEmpty { throw ToolError(failures.first ?? "Nothing was converted.") }
            return JobResult(message: outputs.count == 1 ? "Converted 1 file" : "Converted \(outputs.count) files",
                             detail: failures.isEmpty ? nil : failures.joined(separator: " "),
                             urls: outputs)
        }
    }

    private static func shareByAirDrop(_ urls: [URL]) {
        guard let service = NSSharingService(named: .sendViaAirDrop), service.canPerform(withItems: urls) else {
            Jobs.fail("AirDrop cannot share these files.")
            return
        }
        service.perform(withItems: urls)
    }

    private static func chooseTransferFolder(urls: [URL], copy: Bool) {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.prompt = copy ? "Copy here" : "Move here"
        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK, let folder = panel.url else { return }
        transfer(urls, to: folder, copy: copy)
    }

    private static func transfer(_ urls: [URL], to folder: URL, copy: Bool) {
        guard !urls.isEmpty else { Jobs.fail("Choose a file first."); return }
        FolderMemory.note(folder)
        Jobs.run(copy ? "Copy files" : "Move files") { progress in
            let outcome = copy ? try FileTransfer.copy(urls, to: folder) : try FileTransfer.move(urls, to: folder)
            progress(1)
            let verb = copy ? "Copied" : "Moved"
            return JobResult(message: outcome.outputs.count == 1 ? "\(verb) 1 item" : "\(verb) \(outcome.outputs.count) items",
                             detail: outcome.detail,
                             urls: outcome.outputs,
                             undo: Undoer.closure(for: outcome.undoEntries))
        }
    }

    private static func openTerminal(_ urls: [URL]) {
        guard !urls.isEmpty else { Jobs.fail("Choose a file first."); return }
        guard let terminal = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.Terminal")
            ?? Optional(URL(fileURLWithPath: "/System/Applications/Utilities/Terminal.app")),
            FileManager.default.fileExists(atPath: terminal.path) else {
            Jobs.fail("Terminal could not be found.")
            return
        }
        var targets: [URL] = []
        for url in urls {
            let isDirectory = (try? url.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true
            let target = isDirectory ? url : url.deletingLastPathComponent()
            if !targets.contains(target) { targets.append(target) }
        }
        NSWorkspace.shared.open(targets, withApplicationAt: terminal, configuration: NSWorkspace.OpenConfiguration()) { _, error in
            if let error {
                Task { @MainActor in Jobs.fail(error.localizedDescription) }
            }
        }
    }

    private static func copyText(_ text: String, message: String) {
        guard !text.isEmpty else { Jobs.fail("Choose a file first."); return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        Jobs.note(message)
    }

    private static func openRename(_ urls: [URL]) {
        guard !urls.isEmpty else { Jobs.fail("Choose a file first."); return }
        ToolWindow.show("Rename files", size: CGSize(width: 560, height: 420)) {
            RenameView(urls: urls)
        }
    }

    private static func duplicate(_ urls: [URL]) {
        Jobs.run("Duplicate files") { progress in
            let outcome = try DuplicateEngine.duplicate(urls)
            progress(1)
            return JobResult(message: outcome.outputs.count == 1 ? "Duplicated 1 item" : "Duplicated \(outcome.outputs.count) items",
                             detail: outcome.detail,
                             urls: outcome.outputs,
                             undo: Undoer.closure(for: outcome.undoEntries))
        }
    }

    private static func zip(_ urls: [URL]) {
        guard let first = urls.first else { Jobs.fail("Choose a file first."); return }
        let base = urls.count == 1 ? first.deletingPathExtension().lastPathComponent : "Archive"
        let destination = Output.free(in: first.deletingLastPathComponent(), base: base, ext: "zip")
        Jobs.run("Zip files") { progress in
            try ZipArchive.zip(urls, to: destination)
            progress(1)
            return JobResult(message: "Saved \(destination.lastPathComponent)", urls: [destination])
        }
    }

    private static func unzip(_ urls: [URL]) {
        Jobs.run("Unzip files") { progress in
            var outputs: [URL] = []
            var failures: [String] = []
            for (index, archive) in urls.enumerated() {
                try Task.checkCancellation()
                do {
                    let folder = Output.free(in: archive.deletingLastPathComponent(),
                                             base: archive.deletingPathExtension().lastPathComponent,
                                             ext: "")
                    _ = try ZipArchive.unzip(archive, to: folder)
                    outputs.append(folder)
                } catch {
                    failures.append("\(archive.lastPathComponent): \(error.localizedDescription)")
                }
                progress(Double(index + 1) / Double(urls.count))
            }
            if outputs.isEmpty { throw ToolError(failures.first ?? "Nothing was unzipped.") }
            return JobResult(message: urls.count == 1 ? "Unzipped archive" : "Unzipped \(urls.count) archives",
                             detail: failures.isEmpty ? nil : failures.joined(separator: " "),
                             urls: outputs)
        }
    }

    private static func addToShelf(_ urls: [URL]) {
        let home = FileManager.default.homeDirectoryForCurrentUser
        Jobs.run("Add to shelf") { progress in
            let store = try ShelfStore.production(home: home)
            let entries = try store.add(urls)
            progress(1)
            await ShelfOpener.refresh()
            return JobResult(message: entries.count == 1 ? "1 item on the shelf" : "\(entries.count) items on the shelf")
        }
    }

    private static func openInfo(_ urls: [URL]) {
        guard !urls.isEmpty else { Jobs.fail("Choose a file first."); return }
        ToolWindow.show(urls.count == 1 ? "File info" : "File information", size: CGSize(width: 520, height: 430)) {
            InfoWindowView(urls: urls)
        }
    }

    private static func trash(_ urls: [URL]) {
        Jobs.run("Move to Trash") { progress in
            let outcome = try FileTransfer.trash(urls)
            progress(1)
            return JobResult(message: outcome.outputs.count == 1 ? "Moved 1 item to the Trash" : "Moved \(outcome.outputs.count) items to the Trash",
                             detail: outcome.detail,
                             urls: outcome.outputs,
                             undo: Undoer.closure(for: outcome.undoEntries))
        }
    }

    private static func openUninstall(_ urls: [URL]) {
        guard urls.count == 1, urls[0].pathExtension.lowercased() == "app" else { Jobs.fail("Choose one application first."); return }
        ToolWindow.show("Uninstall \(urls[0].deletingPathExtension().lastPathComponent)", size: CGSize(width: 650, height: 510)) {
            UninstallView(appURL: urls[0])
        }
    }

    private static func openLeftovers() {
        ToolWindow.show("App leftovers", size: CGSize(width: 630, height: 480)) {
            LeftoversView()
        }
    }

    private static func openOrganize() {
        do {
            let folder = try FinderBridge.frontFolder()
            try OrganizeEngine.validateFolder(folder, home: FileManager.default.homeDirectoryForCurrentUser)
            ToolWindow.show("Organize \(folder.lastPathComponent)", size: CGSize(width: 650, height: 510)) {
                OrganizeView(folder: folder)
            }
        } catch {
            Jobs.fail(error.localizedDescription)
        }
    }

    private static func folderToken(_ folder: URL) -> String {
        let digest = SHA256.hash(data: Data(folder.standardizedFileURL.path.utf8))
        return digest.prefix(8).map { String(format: "%02x", $0) }.joined()
    }
}
