import AppKit
import Foundation
import PDFKit
import Testing
@testable import Navring

private func inTemp<T>(_ body: (URL) throws -> T) throws -> T {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("navring-files-tests-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    return try body(folder)
}

private func inTempAsync<T>(_ body: (URL) async throws -> T) async throws -> T {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("navring-files-tests-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    return try await body(folder)
}

private func expectThrows(_ message: String, _ body: () throws -> Void) {
    do {
        try body()
        Issue.record("Expected an error: \(message)")
    } catch {}
}

private func fakeTrasher(home: URL) -> Trasher {
    { url in
        let trash = home.appendingPathComponent(".Trash", isDirectory: true)
        try FileManager.default.createDirectory(at: trash, withIntermediateDirectories: true)
        let destination = Output.free(in: trash,
                                      base: url.deletingPathExtension().lastPathComponent,
                                      ext: url.pathExtension)
        try FileManager.default.moveItem(at: url, to: destination)
        return destination
    }
}

private func makeFakeApp(in root: URL, name: String, bundleID: String) throws -> URL {
    let app = root.appendingPathComponent(name).appendingPathExtension("app")
    let contents = app.appendingPathComponent("Contents", isDirectory: true)
    try FileManager.default.createDirectory(at: contents, withIntermediateDirectories: true)
    let plist: [String: Any] = [
        "CFBundleIdentifier": bundleID,
        "CFBundleName": name,
        "CFBundleDisplayName": name,
        "CFBundlePackageType": "APPL",
    ]
    let data = try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
    try data.write(to: contents.appendingPathComponent("Info.plist"))
    return app
}

private func makeFakeHome(_ root: URL) throws -> URL {
    let home = root.appendingPathComponent("home", isDirectory: true)
    for folder in ["Library/Application Support", "Library/Caches", "Library/Preferences", "Library/Logs", "Library/Containers", "Library/Group Containers", "Library/LaunchAgents"] {
        try FileManager.default.createDirectory(at: home.appendingPathComponent(folder, isDirectory: true), withIntermediateDirectories: true)
    }
    return home
}

private func write(_ text: String, to url: URL) throws {
    try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    try Data(text.utf8).write(to: url)
}

@Suite struct FilesTests {
    @MainActor @Test func ringItemContracts() {
        func flatten(_ items: [RingItem]) -> [RingItem] { items + items.flatMap { flatten($0.children) } }
        let all = flatten(Registry.items)
        let ids = Set(all.map(\.id))
        let expected: Set<String> = [
            "file.menu", "file.convert", "file.uninstall", "file.float", "file.airdrop", "file.upload", "file.moveTo", "file.copyTo",
            "file.terminal", "file.copyPath", "file.copyName", "file.rename", "file.duplicate", "file.zip", "file.unzip",
            "file.shelf", "file.info", "file.trash", "file.leftovers", "file.organize", "file.openShelf",
        ]
        #expect(expected.isSubset(of: ids))
        #expect(ids.contains("file.menu.float"))
        #expect(ids.contains("file.menu.trash"))
        #expect(ids.contains("file.convert.pdf"))
        #expect(ids.contains("file.menu.convert.pdf"))
        #expect(!ids.contains("file.menu.menu"))
        let menu = all.first { $0.id == "file.menu" }
        #expect(menu?.rings == [.image, .video, .audio, .pdf])
        #expect(all.first { $0.id == "file.organize" }?.rings == [.starter])
        #expect(all.first { $0.id == "file.leftovers" }?.rings == [.starter])
        #expect(all.first { $0.id == "file.openShelf" }?.rings == [.starter])
        #expect(Set(all.map(\.id)).count == all.map(\.id).count)
    }

    @MainActor @Test func floatModelReportsEmptyAfterRemovals() {
        let model = FloatModel()
        var states: [Int] = []
        model.onURLsChange = { states.append($0.count) }
        let url = URL(fileURLWithPath: "/tmp/example.txt")
        model.add([url, url])
        model.remove(url)
        #expect(states == [1, 0])
    }

    @Test func moveCopyAndUndoNeverOverwrite() throws {
        try inTemp { root in
            let source = root.appendingPathComponent("a.txt")
            let destinationFolder = root.appendingPathComponent("destination", isDirectory: true)
            let home = root.appendingPathComponent("home", isDirectory: true)
            try FileManager.default.createDirectory(at: destinationFolder, withIntermediateDirectories: true)
            try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
            try write("original", to: source)

            let copied = try FileTransfer.copy([source], to: destinationFolder)
            #expect(copied.outputs.count == 1)
            #expect(FileManager.default.fileExists(atPath: source.path))
            let copyReport = try Undoer.perform(copied.undoEntries, trasher: fakeTrasher(home: home))
            #expect(copyReport.failures.isEmpty)
            #expect(!FileManager.default.fileExists(atPath: copied.outputs[0].path))

            expectThrows("moving onto the same folder") { _ = try FileTransfer.move([source], to: root) }
            #expect(!FileManager.default.fileExists(atPath: root.appendingPathComponent("a 2.txt").path))

            let folderSource = root.appendingPathComponent("folder-source", isDirectory: true)
            let nestedDestination = folderSource.appendingPathComponent("nested", isDirectory: true)
            try write("inside", to: folderSource.appendingPathComponent("inside.txt"))
            try FileManager.default.createDirectory(at: nestedDestination, withIntermediateDirectories: true)
            expectThrows("copying a folder into itself") { _ = try FileTransfer.copy([folderSource], to: nestedDestination) }
            #expect(!FileManager.default.fileExists(atPath: nestedDestination.appendingPathComponent("folder-source/inside.txt").path))

            let moved = try FileTransfer.move([source], to: destinationFolder)
            #expect(!FileManager.default.fileExists(atPath: source.path))
            try write("someone else", to: source)
            let moveReport = try Undoer.perform(moved.undoEntries, trasher: fakeTrasher(home: home))
            #expect(moveReport.failures.isEmpty)
            #expect(moveReport.relocated.count == 1)
            #expect(try String(contentsOf: source, encoding: .utf8) == "someone else")
            #expect(try String(contentsOf: moveReport.restored[0], encoding: .utf8) == "original")

            let first = root.appendingPathComponent("first-move.txt")
            let second = root.appendingPathComponent("second-move.txt")
            try write("first", to: first)
            try write("second", to: second)
            let pair = try FileTransfer.move([first, second], to: destinationFolder)
            try FileManager.default.removeItem(at: pair.outputs[0])
            let partial = try Undoer.perform(pair.undoEntries, trasher: fakeTrasher(home: home))
            #expect(partial.failures.count == 1)
            #expect(partial.restored.count == 1)
            #expect(FileManager.default.fileExists(atPath: second.path))

            let trashSource = root.appendingPathComponent("trash-me.txt")
            try write("trash", to: trashSource)
            let trashed = try FileTransfer.trash([trashSource], trasher: fakeTrasher(home: home))
            #expect(!FileManager.default.fileExists(atPath: trashSource.path))
            #expect(FileManager.default.fileExists(atPath: trashed.outputs[0].path))
            let trashReport = try Undoer.perform(trashed.undoEntries, trasher: fakeTrasher(home: home))
            #expect(trashReport.failures.isEmpty)
            #expect(try String(contentsOf: trashSource, encoding: .utf8) == "trash")

            let subject = root.appendingPathComponent("subject.txt")
            try write("real file", to: subject)
            let substitutionMove = try FileTransfer.move([subject], to: destinationFolder)
            let substitutedPath = substitutionMove.outputs[0]
            let realElsewhere = root.appendingPathComponent("real-elsewhere.txt")
            try FileManager.default.moveItem(at: substitutedPath, to: realElsewhere)
            try write("imposter", to: substitutedPath)
            let substitutionReport = try Undoer.perform(substitutionMove.undoEntries, trasher: fakeTrasher(home: home))
            #expect(substitutionReport.failures.count == 1)
            #expect(substitutionReport.restored.isEmpty)
            #expect(try String(contentsOf: substitutedPath, encoding: .utf8) == "imposter")
            #expect(try String(contentsOf: realElsewhere, encoding: .utf8) == "real file")
        }
    }

    @Test func manyFilesWithOneNameAreNumberedAroundTakenNames() throws {
        try inTemp { root in
            try write("taken", to: root.appendingPathComponent("Trip 3.txt"))
            let urls = (1...5).map { root.appendingPathComponent("\($0).txt") } + [root.appendingPathComponent("6.md")]
            let plans = try RenameEngine.plan(urls, pattern: "Trip")
            #expect(plans.map(\.target.lastPathComponent) == ["Trip.txt", "Trip 2.txt", "Trip 4.txt", "Trip 5.txt", "Trip 6.txt", "Trip.md"])
        }
    }

    @Test func renamePatternsAndCollisions() throws {
        try inTemp { root in
            let first = root.appendingPathComponent("first.txt")
            let second = root.appendingPathComponent("second.txt")
            try write("one", to: first)
            try write("two", to: second)
            let plans = try RenameEngine.plan([first, second], pattern: "scan {n} {name}.{ext}")
            #expect(plans.map(\.target.lastPathComponent) == ["scan 1 first.txt", "scan 2 second.txt"])
            let outcome = try RenameEngine.apply(plans)
            #expect(outcome.outputs.count == 2)
            #expect(FileManager.default.fileExists(atPath: root.appendingPathComponent("scan 1 first.txt").path))

            let taken = root.appendingPathComponent("taken.txt")
            let other = root.appendingPathComponent("other.txt")
            try write("taken", to: taken)
            try write("other", to: other)
            let collision = try RenameEngine.plan([other], pattern: "taken.txt")
            #expect(collision[0].target.lastPathComponent == "taken 2.txt")
            _ = try RenameEngine.apply(collision)
            #expect(try String(contentsOf: taken, encoding: .utf8) == "taken")
            #expect(try String(contentsOf: root.appendingPathComponent("taken 2.txt"), encoding: .utf8) == "other")

            let lower = root.appendingPathComponent("casefile.txt")
            try write("case", to: lower)
            let casePlan = try RenameEngine.plan([lower], pattern: "CASEFILE.txt")
            #expect(casePlan.count == 1)
            #expect(casePlan[0].target.lastPathComponent == "CASEFILE.txt")
            _ = try RenameEngine.apply(casePlan)
            #expect(try String(contentsOf: root.appendingPathComponent("CASEFILE.txt"), encoding: .utf8) == "case")
        }
    }

    @Test func duplicateAndInfo() async throws {
        try await inTempAsync { root in
            let source = root.appendingPathComponent("abc.txt")
            try write("abc", to: source)
            let outcome = try DuplicateEngine.duplicate([source])
            #expect(outcome.outputs[0].lastPathComponent == "abc copy.txt")
            let info = try await FileInfoEngine.info(for: source)
            #expect(info.size == 3)
            #expect(info.sha256 == "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")
            #expect(info.dimensions == nil)
            let folder = root.appendingPathComponent("folder", isDirectory: true)
            try write("visible", to: folder.appendingPathComponent("visible.txt"))
            try write("hidden", to: folder.appendingPathComponent(".hidden.txt"))
            #expect(try await FileInfoEngine.info(for: folder).size == 13)
        }
    }

    @Test func zipRoundTripPreservesFoldersFilesAndSafeLinks() throws {
        try inTemp { root in
            let folder = root.appendingPathComponent("Folder", isDirectory: true)
            let nested = folder.appendingPathComponent("sub/file.txt")
            try write("zip contents", to: nested)
            try write("top", to: folder.appendingPathComponent("top.txt"))
            try FileManager.default.createSymbolicLink(atPath: folder.appendingPathComponent("link").path,
                                                       withDestinationPath: "sub/file.txt")
            let loose = root.appendingPathComponent("loose.txt")
            try write("loose", to: loose)
            let empty = folder.appendingPathComponent("empty.bin")
            try Data().write(to: empty)
            var binary = Data()
            for index in 0..<80_000 { binary.append(UInt8((index * 37 + index / 11) % 251)) }
            try binary.write(to: folder.appendingPathComponent("sub/binary.bin"))
            let script = folder.appendingPathComponent("run.sh")
            try write("#!/bin/sh\nexit 0\n", to: script)
            try FileManager.default.setAttributes([.posixPermissions: 0o750], ofItemAtPath: script.path)
            let archive = root.appendingPathComponent("archive.zip")
            try ZipArchive.zip([folder, loose], to: archive)
            #expect(FileManager.default.fileExists(atPath: archive.path))

            let out = root.appendingPathComponent("out", isDirectory: true)
            let records = try ZipArchive.centralDirectory(of: archive)
            #expect(!records.contains { $0.name.hasPrefix("__MACOSX/") || $0.name.contains("/._") })
            let outputs = try ZipArchive.unzip(archive, to: out)
            #expect(!outputs.isEmpty)
            #expect(try String(contentsOf: out.appendingPathComponent("Folder/sub/file.txt"), encoding: .utf8) == "zip contents")
            #expect(try String(contentsOf: out.appendingPathComponent("Folder/top.txt"), encoding: .utf8) == "top")
            #expect(try String(contentsOf: out.appendingPathComponent("loose.txt"), encoding: .utf8) == "loose")
            #expect((try? Data(contentsOf: out.appendingPathComponent("Folder/empty.bin")).count) == 0)
            #expect((try? Data(contentsOf: out.appendingPathComponent("Folder/sub/binary.bin"))) == binary)
            let linkTarget = try FileManager.default.destinationOfSymbolicLink(atPath: out.appendingPathComponent("Folder/link").path)
            #expect(linkTarget == "sub/file.txt")
            let scriptAttributes = try FileManager.default.attributesOfItem(atPath: out.appendingPathComponent("Folder/run.sh").path)
            #expect((scriptAttributes[.posixPermissions] as? Int) == 0o750)
        }
    }

    @Test func unzipRejectsEscapingPathsAndLinks() throws {
        try inTemp { root in
            let traversal = root.appendingPathComponent("traversal.zip")
            try makeStoredZip(at: traversal, entries: [TestZipEntry(name: "../evil.txt", data: Data("bad".utf8))])
            expectThrows("path traversal") {
                _ = try ZipArchive.unzip(traversal, to: root.appendingPathComponent("one", isDirectory: true))
            }
            #expect(!FileManager.default.fileExists(atPath: root.appendingPathComponent("evil.txt").path))

            let link = root.appendingPathComponent("link.zip")
            try makeStoredZip(at: link, entries: [TestZipEntry(name: "link", data: Data("../outside".utf8), unixFileType: 0o120000)])
            expectThrows("escaping symlink") {
                _ = try ZipArchive.unzip(link, to: root.appendingPathComponent("two", isDirectory: true))
            }
            #expect(!FileManager.default.fileExists(atPath: root.appendingPathComponent("outside").path))

            let chained = root.appendingPathComponent("chained.zip")
            try makeStoredZip(at: chained, entries: [
                TestZipEntry(name: "a", data: Data(".".utf8), unixFileType: 0o120000),
                TestZipEntry(name: "a/b", data: Data("../outside".utf8), unixFileType: 0o120000),
            ])
            expectThrows("chained escaping symlink") {
                _ = try ZipArchive.unzip(chained, to: root.appendingPathComponent("three", isDirectory: true))
            }
            #expect(!FileManager.default.fileExists(atPath: root.appendingPathComponent("outside").path))

            let plain = root.appendingPathComponent("plain.zip")
            try makeStoredZip(at: plain, entries: [TestZipEntry(name: "a/evil.txt", data: Data("bad".utf8))])
            let occupied = root.appendingPathComponent("occupied", isDirectory: true)
            try FileManager.default.createDirectory(at: occupied, withIntermediateDirectories: true)
            try FileManager.default.createSymbolicLink(atPath: occupied.appendingPathComponent("a").path,
                                                       withDestinationPath: root.path)
            expectThrows("preexisting links in the unzip folder") {
                _ = try ZipArchive.unzip(plain, to: occupied)
            }

            let empty = root.appendingPathComponent("empty", isDirectory: true)
            try FileManager.default.createDirectory(at: empty, withIntermediateDirectories: true)
            try write("occupied", to: empty.appendingPathComponent("a"))
            expectThrows("a file in the unzip folder") {
                _ = try ZipArchive.unzip(plain, to: empty)
            }
        }
    }

    @Test func organizePlansPurelyAndAppliesOnlyPlannedMoves() throws {
        try inTemp { root in
            let folder = root.appendingPathComponent("Downloads", isDirectory: true)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let image = folder.appendingPathComponent("photo.jpg")
            let pdf = folder.appendingPathComponent("paper.pdf")
            let text = folder.appendingPathComponent("notes.txt")
            let hidden = folder.appendingPathComponent(".hidden.jpg")
            let childFolder = folder.appendingPathComponent("Keep", isDirectory: true)
            let looseApp = folder.appendingPathComponent("Loose.app", isDirectory: true)
            for url in [image, pdf, text, hidden] { try write("x", to: url) }
            try FileManager.default.createDirectory(at: childFolder, withIntermediateDirectories: true)
            try FileManager.default.createDirectory(at: looseApp, withIntermediateDirectories: true)
            try write("already", to: folder.appendingPathComponent("Images/photo.jpg"))

            let scanMoves = try OrganizeEngine.scan(folder: folder, home: root)
            #expect(scanMoves.count == 4)
            #expect(scanMoves.contains { $0.target.lastPathComponent == "photo 2.jpg" })
            #expect(!scanMoves.contains { $0.source == hidden })
            #expect(!scanMoves.contains { $0.source == childFolder })

            let late = folder.appendingPathComponent("late.txt")
            try write("late", to: late)
            let outcome = try OrganizeEngine.apply(scanMoves, folder: folder, home: root)
            #expect(outcome.outputs.count == 4)
            #expect(FileManager.default.fileExists(atPath: folder.appendingPathComponent("Images/photo 2.jpg").path))
            #expect(FileManager.default.fileExists(atPath: folder.appendingPathComponent("PDFs/paper.pdf").path))
            #expect(FileManager.default.fileExists(atPath: folder.appendingPathComponent("Apps/Loose.app").path))
            #expect(FileManager.default.fileExists(atPath: hidden.path))
            #expect(FileManager.default.fileExists(atPath: childFolder.path))
            #expect(FileManager.default.fileExists(atPath: late.path))

            let report = try Undoer.perform(outcome.undoEntries, trasher: fakeTrasher(home: root))
            #expect(report.failures.isEmpty)
            #expect(FileManager.default.fileExists(atPath: image.path))
            #expect(FileManager.default.fileExists(atPath: pdf.path))
            #expect(FileManager.default.fileExists(atPath: text.path))
        }
    }

    @Test func organizeRefusesDangerousFolders() throws {
        try inTemp { root in
            let home = root.appendingPathComponent("home", isDirectory: true)
            try FileManager.default.createDirectory(at: home.appendingPathComponent("Library", isDirectory: true), withIntermediateDirectories: true)
            expectThrows("home") { try OrganizeEngine.validateFolder(home, home: home) }
            expectThrows("library") { try OrganizeEngine.validateFolder(home.appendingPathComponent("Library"), home: home) }
            expectThrows("system") { try OrganizeEngine.validateFolder(URL(fileURLWithPath: "/System"), home: home) }
            let homeLink = root.appendingPathComponent("home-link")
            try FileManager.default.createSymbolicLink(atPath: homeLink.path, withDestinationPath: home.path)
            expectThrows("linked home") { try OrganizeEngine.validateFolder(homeLink, home: home) }
            var caseVariant = home
            caseVariant.deleteLastPathComponent()
            caseVariant.appendPathComponent(home.lastPathComponent.uppercased(), isDirectory: true)
            expectThrows("case-variant home") { try OrganizeEngine.validateFolder(caseVariant, home: home) }

            let folder = root.appendingPathComponent("Downloads", isDirectory: true)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let outside = root.appendingPathComponent("outside", isDirectory: true)
            try FileManager.default.createDirectory(at: outside, withIntermediateDirectories: true)
            try FileManager.default.createSymbolicLink(atPath: folder.appendingPathComponent("Images").path, withDestinationPath: outside.path)
            expectThrows("linked category folder") { _ = try OrganizeEngine.scan(folder: folder, home: root) }
        }
    }

    @Test func uninstallMatchingUsesExactBundleBoundariesAndSafeNames() throws {
        try inTemp { root in
            let apps = root.appendingPathComponent("Applications", isDirectory: true)
            try FileManager.default.createDirectory(at: apps, withIntermediateDirectories: true)
            let home = try makeFakeHome(root)
            let app = try makeFakeApp(in: apps, name: "FooEditor", bundleID: "com.foo.App")
            try write("x", to: home.appendingPathComponent("Library/Preferences/com.foo.App.plist"))
            try write("x", to: home.appendingPathComponent("Library/Preferences/ByHost/com.foo.App.plist.host"))
            try write("x", to: home.appendingPathComponent("Library/Application Scripts/com.foo.App"))
            try write("x", to: home.appendingPathComponent("Library/Preferences/com.foo.App.helper.plist"))
            try write("x", to: home.appendingPathComponent("Library/Preferences/com.foo.AppPro.plist"))
            try write("x", to: home.appendingPathComponent("Library/Caches/com.foo.App"))
            try write("x", to: home.appendingPathComponent("Library/Application Support/FooEditor"))
            try write("x", to: home.appendingPathComponent("Library/Application Support/FooEditor.backup"))
            try write("x", to: home.appendingPathComponent("Library/Group Containers/team.shared"))
            try write("x", to: home.appendingPathComponent("Library/Group Containers/team.other"))

            let scan = try UninstallEngine.inspect(appAt: app,
                                                   home: home,
                                                   runningBundleIDs: [],
                                                   groupIDs: ["team.shared"])
            let paths = scan.candidates.map { $0.url.lastPathComponent }
            let fullPaths = scan.candidates.map { $0.url.path }
            #expect(paths.contains("com.foo.App.plist"))
            #expect(fullPaths.contains { $0.hasSuffix("/Library/Preferences/ByHost/com.foo.App.plist.host") })
            #expect(fullPaths.contains { $0.hasSuffix("/Library/Application Scripts/com.foo.App") })
            #expect(paths.contains("com.foo.App.helper.plist"))
            #expect(paths.contains("com.foo.App"))
            #expect(paths.contains("team.shared"))
            #expect(!paths.contains("com.foo.AppPro.plist"))
            #expect(!paths.contains("team.other"))
            #expect(!paths.contains("FooEditor.backup"))
            #expect(scan.candidates.first { $0.url.lastPathComponent == "FooEditor" }?.included == false)
            #expect(scan.candidates.first { $0.url.lastPathComponent == "com.foo.App.plist" }?.included == true)
            if let support = scan.candidates.first(where: { $0.kind == .bundleID }) {
                try UninstallEngine.validateSupportPath(support.url, home: home)
            } else {
                Issue.record("Expected a bundle-id support candidate")
            }

            let dataApp = try makeFakeApp(in: apps, name: "Data", bundleID: "com.foo.Data")
            try write("x", to: home.appendingPathComponent("Library/Application Support/Data"))
            let dataScan = try UninstallEngine.inspect(appAt: dataApp,
                                                       home: home,
                                                       runningBundleIDs: [],
                                                       groupIDs: [])
            #expect(!dataScan.candidates.contains { $0.kind == .exactName })
        }
    }

    @Test func uninstallLeavesOtherAppsAlone() throws {
        try inTemp { root in
            let apps = root.appendingPathComponent("Applications", isDirectory: true)
            try FileManager.default.createDirectory(at: apps, withIntermediateDirectories: true)
            let home = try makeFakeHome(root)
            let app = try makeFakeApp(in: apps, name: "Browser", bundleID: "com.foo.Browser")
            _ = try makeFakeApp(in: apps, name: "Browser Beta", bundleID: "com.foo.Browser.beta")
            for name in ["com.foo.Browser", "com.foo.Browser.beta", "com.foo.Browser.beta.helper", "com.foo.Browser.helper"] {
                try write("x", to: home.appendingPathComponent("Library/Caches/\(name)"))
            }
            try write("x", to: home.appendingPathComponent("Library/Group Containers/TEAM.Office"))
            let installed = Set(LeftoversEngine.installedIdentities(applicationsRoots: [apps]).map(\.bundleID))
            let scan = try UninstallEngine.inspect(appAt: app, home: home, runningBundleIDs: [], installedBundleIDs: installed, groupIDs: ["TEAM.Office"])
            #expect(Set(scan.candidates.filter(\.included).map(\.url.lastPathComponent)) == ["Browser.app", "com.foo.Browser", "com.foo.Browser.helper"])
            #expect(scan.candidates.first { $0.kind == .groupContainer }?.included == false)

            // If the app itself will not go, its data stays
            expectThrows("app that cannot be trashed") {
                _ = try UninstallEngine.trash(scan, candidates: scan.candidates.reversed(), home: home) { _ in throw ToolError("no permission") }
            }
            #expect(FileManager.default.fileExists(atPath: home.appendingPathComponent("Library/Caches/com.foo.Browser").path))
        }
    }

    @Test func cancelledMoveStillOffersUndo() async throws {
        try await inTempAsync { root in
            let from = root.appendingPathComponent("from", isDirectory: true), to = root.appendingPathComponent("to", isDirectory: true)
            try FileManager.default.createDirectory(at: to, withIntermediateDirectories: true)
            let files = (1...3).map { from.appendingPathComponent("\($0).txt") }
            for file in files { try write("x", to: file) }
            let outcome = try await Task {
                try FileTransfer.trash(files) { url in
                    withUnsafeCurrentTask { $0?.cancel() }
                    let target = to.appendingPathComponent(url.lastPathComponent)
                    try FileManager.default.moveItem(at: url, to: target)
                    return target
                }
            }.value
            #expect(outcome.outputs.count == 1 && outcome.undoEntries.count == 1)
            #expect(try Undoer.perform(outcome.undoEntries).failures.isEmpty)
            #expect(files.allSatisfy { FileManager.default.fileExists(atPath: $0.path) })
        }
    }

    @Test func unzipKeepsTheDownloadMarkAndCleansUpAfterDamage() throws {
        try inTemp { root in
            let archive = root.appendingPathComponent("a.zip"), out = root.appendingPathComponent("a", isDirectory: true)
            try makeStoredZip(at: archive, entries: [
                TestZipEntry(name: "Tool.app/Contents/MacOS/tool", data: Data("run".utf8)),
                TestZipEntry(name: "__MACOSX/._Tool.app", data: Data("x".utf8)),
            ])
            let mark = Data("0083;00000000;Test;".utf8)
            #expect(mark.withUnsafeBytes { setxattr(archive.path, "com.apple.quarantine", $0.baseAddress, $0.count, 0, 0) } == 0)
            let files = try ZipArchive.unzip(archive, to: out)
            #expect(files.count == 1)
            #expect(files.allSatisfy { getxattr($0.path, "com.apple.quarantine", nil, 0, 0, 0) > 0 })
            // The archive does not list these folders, yet macOS checks the mark on the app itself
            for folder in ["Tool.app", "Tool.app/Contents", "Tool.app/Contents/MacOS"] {
                #expect(getxattr(out.appendingPathComponent(folder).path, "com.apple.quarantine", nil, 0, 0, 0) > 0, "\(folder)")
            }

            var bytes = try Data(contentsOf: archive)
            let spot = try #require(bytes.range(of: Data("run".utf8))).lowerBound
            bytes[spot] = 0x7a
            let bad = root.appendingPathComponent("bad.zip"), badOut = root.appendingPathComponent("bad", isDirectory: true)
            try bytes.write(to: bad)
            expectThrows("damaged") { _ = try ZipArchive.unzip(bad, to: badOut) }
            #expect(!FileManager.default.fileExists(atPath: badOut.path))
        }
    }

    @Test func failedUnzipLeavesTheVisibleFolderAlone() async throws {
        try await inTempAsync { root in
            let source = root.appendingPathComponent("note.txt")
            try write("hello", to: source)
            let archive = root.appendingPathComponent("note.zip")
            try ZipArchive.zip([source], to: archive)
            // Damage the stored checksum in the central directory, so it fails after extraction has begun
            var data = try Data(contentsOf: archive)
            let header = try #require(data.range(of: Data([0x50, 0x4b, 0x01, 0x02])))
            data[header.lowerBound + 16] ^= 0xff
            let bad = root.appendingPathComponent("bad.zip")
            try data.write(to: bad)
            let folder = root.appendingPathComponent("existing", isDirectory: true)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let before = FileIdentity.at(folder)
            expectThrows("damaged") { _ = try ZipArchive.unzip(bad, to: folder) }
            #expect(FileIdentity.at(folder) == before)
            #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path).isEmpty)

            let good = try await Jobs.batch([bad, archive], progress: { _ in }, message: { "\($0)" }) { url, _ in
                let target = root.appendingPathComponent("out-" + url.lastPathComponent, isDirectory: true)
                _ = try ZipArchive.unzip(url, to: target)
                return target
            }
            #expect(good.message == "1")
            #expect(good.detail?.contains("bad.zip") == true)
            #expect(!FileManager.default.fileExists(atPath: root.appendingPathComponent("out-bad.zip").path))
        }
    }

    @Test func cancelledBatchKeepsFinishedResults() async throws {
        let urls = ["a", "b"].map { URL(fileURLWithPath: "/nowhere/\($0)") }
        let result = try await Task {
            try await Jobs.batch(urls, progress: { _ in }, message: { "\($0) done" }) { url, _ in
                if url.lastPathComponent == "b" { try Task.checkCancellation() }
                withUnsafeCurrentTask { $0?.cancel() }
                return url
            }
        }.value
        #expect(result.message == "1 done")
        #expect(result.detail == "Stopped early.")
        await #expect(throws: CancellationError.self) {
            try await Task {
                try await Jobs.batch(urls, progress: { _ in }, message: { "\($0)" }) { _, _ in
                    withUnsafeCurrentTask { $0?.cancel() }
                    throw CancellationError()
                }
            }.value
        }
    }

    @Test func undoRefusesAReplacedFolderAndReportsNewNames() throws {
        try inTemp { root in
            let old = root.appendingPathComponent("old", isDirectory: true)
            let elsewhere = root.appendingPathComponent("elsewhere", isDirectory: true)
            let target = root.appendingPathComponent("target", isDirectory: true)
            for folder in [elsewhere, target] { try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true) }
            let source = old.appendingPathComponent("a.txt")
            try write("original", to: source)
            let moved = try FileTransfer.move([source], to: target)
            try FileManager.default.moveItem(at: old, to: root.appendingPathComponent("renamed"))
            try FileManager.default.createSymbolicLink(at: old, withDestinationURL: elsewhere)
            expectThrows("replaced folder") { _ = try Undoer.closure(for: moved.undoEntries)() }
            #expect(try FileManager.default.contentsOfDirectory(atPath: elsewhere.path).isEmpty)
            #expect(FileManager.default.fileExists(atPath: moved.outputs[0].path))

            try FileManager.default.removeItem(at: old)
            try FileManager.default.moveItem(at: root.appendingPathComponent("renamed"), to: old)
            try write("someone else", to: source)
            let result = try Undoer.closure(for: moved.undoEntries)()
            #expect(result.urls.map(\.lastPathComponent) == ["a 2.txt"])
            #expect(result.detail?.contains("a 2.txt") == true)
        }
    }

    @Test func groupContainersNamedAfterTheAppStayUnticked() throws {
        try inTemp { root in
            let app = try makeFakeApp(in: root, name: "Browser", bundleID: "com.foo.Browser")
            let home = try makeFakeHome(root)
            for name in ["com.foo.Browser.shared", "com.foo.Browser.other"] {
                try write("x", to: home.appendingPathComponent("Library/Group Containers/\(name)"))
            }
            let scan = try UninstallEngine.inspect(appAt: app, home: home, runningBundleIDs: [], groupIDs: ["com.foo.Browser.shared"])
            let support = scan.candidates.filter { $0.kind != .app }
            #expect(support.map(\.url.lastPathComponent) == ["com.foo.Browser.shared"])
            #expect(support.first?.kind == .groupContainer)
            #expect(support.first?.included == false)
        }
    }

    @Test func organizeSkipsAppsFolderLinksAndUnfinishedDownloads() throws {
        try inTemp { root in
            for path in ["/Applications", "/Users", "/usr/local", "/opt/homebrew"] {
                expectThrows(path) { try OrganizeEngine.validateFolder(URL(fileURLWithPath: path), home: root) }
            }
            let folder = root.appendingPathComponent("Downloads", isDirectory: true)
            for name in ["a.txt", "movie.mp4.crdownload", "b.part"] { try write("x", to: folder.appendingPathComponent(name)) }
            try FileManager.default.createSymbolicLink(atPath: folder.appendingPathComponent("link.txt").path, withDestinationPath: "a.txt")
            #expect(try OrganizeEngine.scan(folder: folder, home: root).map(\.source.lastPathComponent) == ["a.txt"])
        }
    }

    @Test func uninstallRefusesSystemAppleNavringAndRunningApps() throws {
        try inTemp { root in
            let apps = root.appendingPathComponent("Applications", isDirectory: true)
            try FileManager.default.createDirectory(at: apps, withIntermediateDirectories: true)
            let home = try makeFakeHome(root)
            let apple = try makeFakeApp(in: apps, name: "AppleThing", bundleID: "com.apple.example")
            let navring = try makeFakeApp(in: apps, name: "Navring", bundleID: "com.example.Navring")
            let normal = try makeFakeApp(in: apps, name: "NormalApp", bundleID: "com.example.Normal")
            expectThrows("Apple app") {
                _ = try UninstallEngine.inspect(appAt: apple, home: home, runningBundleIDs: [], groupIDs: [])
            }
            expectThrows("Navring") {
                _ = try UninstallEngine.inspect(appAt: navring, home: home, runningBundleIDs: [], groupIDs: [])
            }
            expectThrows("running app") {
                _ = try UninstallEngine.inspect(appAt: normal, home: home, runningBundleIDs: ["com.example.Normal"], groupIDs: [])
            }
        }
    }

    @Test func uninstallTrashRejectsSymlinkEscapingLibrary() throws {
        try inTemp { root in
            let apps = root.appendingPathComponent("Applications", isDirectory: true)
            try FileManager.default.createDirectory(at: apps, withIntermediateDirectories: true)
            let home = try makeFakeHome(root)
            let app = try makeFakeApp(in: apps, name: "FooEditor", bundleID: "com.foo.App")
            let outside = root.appendingPathComponent("outside.txt")
            try write("do not touch", to: outside)
            let link = home.appendingPathComponent("Library/Caches/com.foo.App")
            try FileManager.default.createSymbolicLink(atPath: link.path, withDestinationPath: outside.path)
            let scan = try UninstallEngine.inspect(appAt: app, home: home, runningBundleIDs: [], groupIDs: [])
            let supportOnly = scan.candidates.filter { $0.kind != .app }
            expectThrows("escaping symlink") {
                _ = try UninstallEngine.trash(scan, candidates: supportOnly, home: home, trasher: fakeTrasher(home: home))
            }
            #expect(FileManager.default.fileExists(atPath: outside.path))
            #expect(FileManager.default.fileExists(atPath: link.path))

            try FileManager.default.removeItem(at: link)
            try write("cache", to: home.appendingPathComponent("Library/Caches/com.foo.App"))
            let safeScan = try UninstallEngine.inspect(appAt: app, home: home, runningBundleIDs: [], groupIDs: [])
            let safeSupport = safeScan.candidates.filter { $0.kind != .app }
            let trashed = try UninstallEngine.trash(safeScan, candidates: safeSupport, home: home, trasher: fakeTrasher(home: home))
            #expect(trashed.outputs.count == 1)
            #expect(!FileManager.default.fileExists(atPath: home.appendingPathComponent("Library/Caches/com.foo.App").path))
            let undoReport = try Undoer.perform(trashed.undoEntries, trasher: fakeTrasher(home: home))
            #expect(undoReport.failures.isEmpty)
            #expect(FileManager.default.fileExists(atPath: home.appendingPathComponent("Library/Caches/com.foo.App").path))

            let realHome = root.appendingPathComponent("real-home", isDirectory: true)
            try FileManager.default.createDirectory(at: realHome.appendingPathComponent("Library/Caches", isDirectory: true), withIntermediateDirectories: true)
            let linkedHome = root.appendingPathComponent("linked-home")
            try FileManager.default.createSymbolicLink(atPath: linkedHome.path, withDestinationPath: realHome.path)
            let inside = realHome.appendingPathComponent("Library/Caches/com.example.Cache")
            try write("cache", to: inside)
            try UninstallEngine.validateSupportPath(inside, home: linkedHome)

            try write("do not offer", to: realHome.appendingPathComponent("Library/com.example.Direct.plist"))
            expectThrows("file directly in Library") {
                try UninstallEngine.validateSupportPath(realHome.appendingPathComponent("Library/com.example.Direct.plist"), home: realHome)
            }
            expectThrows("whole scan root") {
                try UninstallEngine.validateSupportPath(realHome.appendingPathComponent("Library/Caches"), home: realHome)
            }
        }
    }

    @Test func leftoversAreUntickedAndDoNotIncludeInstalledOrAppleItems() throws {
        try inTemp { root in
            let apps = root.appendingPathComponent("Applications", isDirectory: true)
            try FileManager.default.createDirectory(at: apps, withIntermediateDirectories: true)
            let home = try makeFakeHome(root)
            _ = try makeFakeApp(in: apps, name: "LiveApp", bundleID: "com.live.App")
            let utilities = apps.appendingPathComponent("Utilities", isDirectory: true)
            try FileManager.default.createDirectory(at: utilities, withIntermediateDirectories: true)
            _ = try makeFakeApp(in: utilities, name: "TextEdit", bundleID: "com.apple.TextEdit")
            try write("x", to: home.appendingPathComponent("Library/Preferences/com.live.App.plist"))
            try write("x", to: home.appendingPathComponent("Library/Preferences/com.gone.App.plist"))
            try write("x", to: home.appendingPathComponent("Library/Preferences/com.apple.finder.plist"))
            try write("x", to: home.appendingPathComponent("Library/Caches/com.live.App"))
            try write("x", to: home.appendingPathComponent("Library/Caches/com.gone.App"))
            try write("x", to: home.appendingPathComponent("Library/Caches/com.apple.finder"))
            try write("x", to: home.appendingPathComponent("Library/Application Support/Ghostly"))
            try write("x", to: home.appendingPathComponent("Library/Application Support/Data"))
            try write("x", to: home.appendingPathComponent("Library/Preferences/Data.plist"))
            try write("x", to: home.appendingPathComponent("Library/Application Support/TextEdit"))
            let leftovers = try LeftoversEngine.scan(home: home, applicationsRoots: [apps])
            let names = leftovers.map { $0.url.lastPathComponent }
            #expect(names.contains("com.gone.App.plist"))
            #expect(names.contains("com.gone.App"))
            #expect(names.contains("Ghostly"))
            #expect(!names.contains("com.live.App.plist"))
            #expect(!names.contains("com.live.App"))
            #expect(!names.contains("com.apple.finder.plist"))
            #expect(!names.contains("com.apple.finder"))
            #expect(!names.contains("ByHost"))
            #expect(!names.contains("Data"))
            #expect(!names.contains("Data.plist"))
            #expect(!names.contains("TextEdit"))
            #expect(leftovers.allSatisfy { !$0.included })
        }
    }

    @Test func shelfBookmarksPersistOwnerOnlyAndDropMissingFiles() throws {
        try inTemp { root in
            let storeFolder = root.appendingPathComponent("store", isDirectory: true)
            let store = try ShelfStore(folder: storeFolder)
            let file = root.appendingPathComponent("kept.txt")
            try write("kept", to: file)
            let entries = try store.add([file])
            #expect(entries.count == 1)
            #expect(store.load().count == 1)
            _ = try store.add([file])
            #expect(store.load().count == 1)
            let attributes = try FileManager.default.attributesOfItem(atPath: store.fileURL.path)
            #expect((attributes[.posixPermissions] as? Int) == 0o600)
            let folderAttributes = try FileManager.default.attributesOfItem(atPath: storeFolder.path)
            #expect((folderAttributes[.posixPermissions] as? Int) == 0o700)
            try FileManager.default.removeItem(at: file)
            #expect(store.load().isEmpty)
        }
    }

    @MainActor @Test func documentConversionBetweenOfficeFormats() async throws {
        try await inTempAsync { root in
            let source = root.appendingPathComponent("note.txt")
            try write("Hello conversion", to: source)
            let html = try await DocumentConverter.convert(source, to: .html)
            let rtf = try await DocumentConverter.convert(source, to: .rtf)
            let word = try await DocumentConverter.convert(source, to: .word)
            let text = try await DocumentConverter.convert(source, to: .text)
            for output in [html, rtf, word, text] {
                #expect(FileManager.default.fileExists(atPath: output.path))
                #expect((try? Data(contentsOf: output).count) ?? 0 > 0)
            }
            #expect(html.pathExtension == "html")
            #expect(rtf.pathExtension == "rtf")
            #expect(word.pathExtension == "docx")
            #expect(text.lastPathComponent == "note 2.txt")

            let htmlSource = root.appendingPathComponent("remote.html")
            try write("<html><body><img src=\"https://example.test/tracker.png\"><p>Visible copy</p></body></html>", to: htmlSource)
            let htmlText = try await DocumentConverter.convert(htmlSource, to: .text)
            #expect((try String(contentsOf: htmlText, encoding: .utf8)).contains("Visible copy"))

            let blocker = HTMLResourceLoadBlocker()
            let remote = URLRequest(url: try #require(URL(string: "https://example.test/tracker.png")))
            #expect(blocker.willSend(NSObject(), resource: NSObject(), willSend: remote, redirectResponse: nil, from: NSObject()) == nil)
            let local = URLRequest(url: htmlSource)
            #expect(blocker.willSend(NSObject(), resource: NSObject(), willSend: local, redirectResponse: nil, from: NSObject())?.url == htmlSource)
            #expect(HTMLResourceLoadBlocker.preferences()?.value(forKey: "javaScriptEnabled") as? Bool == false)
        }
    }

    @MainActor @Test func markdownAndWebArchivePrepareSafeHTML() throws {
        let html = DocumentConverter.markdownToHTML("# Title\n\n- **bold** item\n\nplain `code`")
        #expect(html.contains("<h1>Title</h1>"))
        #expect(html.contains("<strong>bold</strong>"))
        #expect(html.contains("<code>code</code>"))

        let resource = Data("image".utf8)
        let archive: [String: Any] = [
            "WebMainResource": [
                "WebResourceData": Data("<html><body><img src=\"https://example.test/a.png\"></body></html>".utf8),
                "WebResourceURL": "https://example.test/index.html",
                "WebResourceMIMEType": "text/html",
            ],
            "WebSubresources": [[
                "WebResourceData": resource,
                "WebResourceURL": "https://example.test/a.png",
                "WebResourceMIMEType": "image/png",
            ]],
        ]
        try inTemp { root in
            let url = root.appendingPathComponent("page.webarchive")
            let data = try PropertyListSerialization.data(fromPropertyList: archive, format: .binary, options: 0)
            try data.write(to: url)
            let extracted = try DocumentConverter.webArchiveHTML(at: url)
            #expect(extracted.contains("data:image/png;base64,"))
            #expect(!extracted.contains("src=\"https://example.test/a.png\""))

            // A resource named "a" would replace every letter a with the whole file
            let bomb: [String: Any] = [
                "WebMainResource": ["WebResourceData": Data(String(repeating: "a", count: 3000).utf8)],
                "WebSubresources": [["WebResourceData": Data(count: 75_000), "WebResourceURL": "a"]],
            ]
            try PropertyListSerialization.data(fromPropertyList: bomb, format: .binary, options: 0).write(to: url)
            expectThrows("too large") { _ = try DocumentConverter.webArchiveHTML(at: url) }
        }
    }

    @MainActor @Test func htmlCanRenderToPDFThroughWebKit() async throws {
        try await inTempAsync { root in
            let source = root.appendingPathComponent("page.html")
            try write("<html><head><script>document.write('script ran')</script></head><body><h1>PDF conversion</h1><p>Hello</p></body></html>", to: source)
            let pdf = try await DocumentConverter.convert(source, to: .pdf)
            let data = try Data(contentsOf: pdf)
            #expect(data.starts(with: Data("%PDF".utf8)))
            #expect(data.count > 500)
            let text = PDFDocument(data: data)?.string ?? ""
            #expect(text.contains("PDF conversion"))
            #expect(!text.contains("script ran"))
            let info = try await FileInfoEngine.info(for: pdf)
            #expect(info.dimensions?.width ?? 0 > 0)
            #expect(info.dimensions?.height ?? 0 > 0)

            let picture = root.appendingPathComponent("dot.png")
            let bitmap = try #require(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 40, pixelsHigh: 40, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
            for i in 0..<(bitmap.bytesPerRow * 40) { bitmap.bitmapData?[i] = i % 4 == 0 || i % 4 == 3 ? 255 : 0 }
            try #require(bitmap.representation(using: .png, properties: [:])).write(to: picture)
            let illustrated = root.appendingPathComponent("picture.html")
            try write("<html><body><p>Hi</p><img src=\"dot.png\" width=\"300\" height=\"300\"></body></html>", to: illustrated)
            let illustratedPDF = try await DocumentConverter.convert(illustrated, to: .pdf)
            let page = try #require(PDFDocument(url: illustratedPDF)?.page(at: 0)?.thumbnail(of: CGSize(width: 200, height: 260), for: .cropBox).tiffRepresentation.flatMap(NSBitmapImageRep.init(data:)))
            let hasRed = (0..<page.pixelsWide).contains { x in (0..<page.pixelsHigh).contains { y in
                guard let c = page.colorAt(x: x, y: y)?.usingColorSpace(.sRGB) else { return false }
                return c.redComponent > 0.8 && c.greenComponent < 0.3 && c.blueComponent < 0.3 && c.alphaComponent > 0.9
            } }
            #expect(hasRed, "The picture beside the page did not load")

            let longSource = root.appendingPathComponent("long.html")
            let paragraphs = (1...160).map { "<p>Page filling paragraph \($0)</p>" }.joined()
            try write("<html><body>\(paragraphs)</body></html>", to: longSource)
            let longPDF = try await DocumentConverter.convert(longSource, to: .pdf)
            #expect((PDFDocument(data: try Data(contentsOf: longPDF))?.pageCount ?? 0) > 1)
        }
    }
}

private struct TestZipEntry {
    var name: String
    var data: Data
    var unixFileType: UInt32 = 0o100000
    var permissions: UInt32 = 0o755
}

private func makeStoredZip(at url: URL, entries: [TestZipEntry]) throws {
    var output = Data()
    var central: [(entry: TestZipEntry, crc: UInt32, offset: UInt32)] = []
    for entry in entries {
        let nameData = Data(entry.name.utf8)
        let offset = UInt32(output.count)
        let crc = testCRC32(entry.data)
        append32(&output, 0x0403_4b50)
        append16(&output, 20)
        append16(&output, 0)
        append16(&output, 0)
        append16(&output, 0)
        append16(&output, 0)
        append32(&output, crc)
        append32(&output, UInt32(entry.data.count))
        append32(&output, UInt32(entry.data.count))
        append16(&output, UInt16(nameData.count))
        append16(&output, 0)
        output.append(nameData)
        output.append(entry.data)
        central.append((entry, crc, offset))
    }
    let centralOffset = UInt32(output.count)
    for item in central {
        let nameData = Data(item.entry.name.utf8)
        append32(&output, 0x0201_4b50)
        append16(&output, 20)
        append16(&output, 20)
        append16(&output, 0)
        append16(&output, 0)
        append16(&output, 0)
        append16(&output, 0)
        append32(&output, item.crc)
        append32(&output, UInt32(item.entry.data.count))
        append32(&output, UInt32(item.entry.data.count))
        append16(&output, UInt16(nameData.count))
        append16(&output, 0)
        append16(&output, 0)
        append16(&output, 0)
        append16(&output, 0)
        append32(&output, ((item.entry.unixFileType | item.entry.permissions) << 16))
        append32(&output, item.offset)
        output.append(nameData)
    }
    let centralSize = UInt32(output.count) - centralOffset
    append32(&output, 0x0605_4b50)
    append16(&output, 0)
    append16(&output, 0)
    append16(&output, UInt16(entries.count))
    append16(&output, UInt16(entries.count))
    append32(&output, centralSize)
    append32(&output, centralOffset)
    append16(&output, 0)
    try output.write(to: url)
}

private func append16(_ data: inout Data, _ value: UInt16) {
    data.append(UInt8(value & 0xff))
    data.append(UInt8((value >> 8) & 0xff))
}

private func append32(_ data: inout Data, _ value: UInt32) {
    data.append(UInt8(value & 0xff))
    data.append(UInt8((value >> 8) & 0xff))
    data.append(UInt8((value >> 16) & 0xff))
    data.append(UInt8((value >> 24) & 0xff))
}

private func testCRC32(_ data: Data) -> UInt32 {
    var value: UInt32 = 0xffff_ffff
    for byte in data {
        value ^= UInt32(byte)
        for _ in 0..<8 {
            value = value & 1 == 1 ? (value >> 1) ^ 0xedb8_8320 : value >> 1
        }
    }
    return value ^ 0xffff_ffff
}

extension FilesTests {
    @Test func undoRefusesAFolderAboveThatBecameALink() throws {
        try inTemp { root in
            let manager = FileManager.default
            let parent = root.appendingPathComponent("parent"), nested = parent.appendingPathComponent("nested")
            let other = root.appendingPathComponent("other"), destination = root.appendingPathComponent("destination")
            for folder in [nested, other, destination] { try manager.createDirectory(at: folder, withIntermediateDirectories: true) }
            let source = nested.appendingPathComponent("letter.txt")
            try write("hello", to: source)
            let entries = try FileTransfer.move([source], to: destination).undoEntries
            try manager.moveItem(at: parent, to: root.appendingPathComponent("moved away"))
            try manager.createSymbolicLink(at: parent, withDestinationURL: other)
            #expect(try Undoer.perform(entries).failures.count == 1)
            #expect(!manager.fileExists(atPath: other.appendingPathComponent("nested").path))
            // A folder that is simply gone is made again
            try manager.removeItem(at: parent)
            #expect(try Undoer.perform(entries).failures.isEmpty)
            #expect(manager.fileExists(atPath: source.path))
        }
    }

    @Test func uninstallFollowsALinkAndSparesARunningNeighbour() throws {
        try inTemp { root in
            let home = try makeFakeHome(root)
            let app = try makeFakeApp(in: root, name: "One", bundleID: "com.example.editor")
            try write("other", to: home.appendingPathComponent("Library/Application Support/com.example.editor.beta"))
            let link = root.appendingPathComponent("linked.app")
            try FileManager.default.createSymbolicLink(at: link, withDestinationURL: app)
            let scan = try UninstallEngine.inspect(appAt: link, home: home, runningBundleIDs: ["com.example.editor.beta"], groupIDs: [])
            #expect(!scan.candidates.contains { $0.url.lastPathComponent == "com.example.editor.beta" })
            _ = try UninstallEngine.trash(scan, candidates: scan.candidates, home: home, trasher: fakeTrasher(home: home))
            #expect(!FileManager.default.fileExists(atPath: app.path))
        }
    }
}

extension FilesTests {
    private func trashed(_ outcome: TransferOutcome) -> [String] { outcome.outputs.map(\.lastPathComponent) }

    @Test func undoNoticesALinkThatNowLeadsElsewhere() throws {
        try inTemp { root in
            let manager = FileManager.default
            let first = root.appendingPathComponent("first", isDirectory: true), second = root.appendingPathComponent("second", isDirectory: true)
            let link = root.appendingPathComponent("link"), to = root.appendingPathComponent("to", isDirectory: true)
            for folder in [first, second, to] { try manager.createDirectory(at: folder, withIntermediateDirectories: true) }
            try write("x", to: first.appendingPathComponent("a.txt"))
            try write("y", to: first.appendingPathComponent("b.txt"))
            try manager.createSymbolicLink(at: link, withDestinationURL: first)
            let one = try FileTransfer.move([link.appendingPathComponent("a.txt")], to: to)
            #expect(try Undoer.perform(one.undoEntries).failures.isEmpty)
            let two = try FileTransfer.move([link.appendingPathComponent("b.txt")], to: to)
            // The same link, turned towards another folder
            try manager.removeItem(at: link)
            try manager.createSymbolicLink(at: link, withDestinationURL: second)
            #expect(try Undoer.perform(two.undoEntries).failures.count == 1)
            #expect(manager.fileExists(atPath: to.appendingPathComponent("b.txt").path))
        }
    }

    @Test func undoRestoresTheLongestNameBesideAnother() throws {
        try inTemp { root in
            let to = root.appendingPathComponent("to", isDirectory: true)
            try FileManager.default.createDirectory(at: to, withIntermediateDirectories: true)
            let file = root.appendingPathComponent(String(repeating: "n", count: 251) + ".txt")
            try write("old", to: file)
            let moved = try FileTransfer.move([file], to: to)
            try write("new", to: file)
            let report = try Undoer.perform(moved.undoEntries)
            #expect(report.failures.isEmpty)
            #expect(try String(contentsOf: #require(report.relocated.first), encoding: .utf8) == "old")
            #expect(try String(contentsOf: file, encoding: .utf8) == "new")
        }
    }

    @Test func uninstallSparesDataAnotherCopyUses() throws {
        try inTemp { root in
            let apps = root.appendingPathComponent("Applications", isDirectory: true), more = root.appendingPathComponent("More", isDirectory: true)
            for folder in [apps, more] { try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true) }
            let home = try makeFakeHome(root)
            let app = try makeFakeApp(in: apps, name: "Browser", bundleID: "com.foo.Browser")
            let copy = try makeFakeApp(in: more, name: "Browser", bundleID: "com.foo.Browser")
            let cache = home.appendingPathComponent("Library/Caches/com.foo.Browser")
            try write("x", to: cache)
            func scan(_ copies: [URL]) throws -> UninstallScan {
                try UninstallEngine.inspect(appAt: app, home: home, runningBundleIDs: [], installedCopies: copies, groupIDs: [])
            }
            #expect(try scan([app, copy]).candidates.filter(\.included).map(\.kind) == [.app])
            let alone = try scan([app])
            #expect(alone.candidates.filter(\.included).count == 2)

            // The app starts again after its own bundle went, so its data stays
            var asked = 0
            let whileRunning = try UninstallEngine.trash(alone, candidates: alone.candidates, home: home, runningBundleIDs: {
                asked += 1
                return asked > 1 ? ["com.foo.Browser"] : []
            }, trasher: fakeTrasher(home: home))
            #expect(trashed(whileRunning) == ["Browser.app"])
            #expect(FileManager.default.fileExists(atPath: cache.path))
        }
    }

    @Test func itemsSwappedAfterThePreviewStay() throws {
        try inTemp { root in
            let home = try makeFakeHome(root)
            let app = try makeFakeApp(in: root, name: "Browser", bundleID: "com.foo.Browser")
            let cache = home.appendingPathComponent("Library/Caches/com.foo.Browser")
            try write("x", to: cache)
            let scan = try UninstallEngine.inspect(appAt: app, home: home, runningBundleIDs: [], groupIDs: [])
            let aside = root.appendingPathComponent("aside")
            try FileManager.default.moveItem(at: cache, to: aside)
            try write("someone else's", to: cache)
            let outcome = try UninstallEngine.trash(scan, candidates: scan.candidates, home: home, trasher: fakeTrasher(home: home))
            #expect(trashed(outcome) == ["Browser.app"])
            #expect(outcome.failures.count == 1)

            let desk = root.appendingPathComponent("desk", isDirectory: true)
            try FileManager.default.createDirectory(at: desk, withIntermediateDirectories: true)
            for name in ["a.txt", "b.txt"] { try write(name, to: desk.appendingPathComponent(name)) }
            let moves = try OrganizeEngine.scan(folder: desk, home: home)
            let swapped = desk.appendingPathComponent("a.txt")
            try FileManager.default.moveItem(at: swapped, to: root.appendingPathComponent("a-aside"))
            try write("other", to: swapped)
            #expect(trashed(try OrganizeEngine.apply(moves, folder: desk, home: home)) == ["b.txt"])
            #expect(FileManager.default.fileExists(atPath: swapped.path))
        }
    }

    @Test func theShelfOnlyTrashesItsOwnCopies() throws {
        try inTemp { root in
            let store = try ShelfStore(folder: root.appendingPathComponent("store", isDirectory: true))
            let kept = store.folder.appendingPathComponent("Shelf", isDirectory: true)
            try FileManager.default.createDirectory(at: kept, withIntermediateDirectories: true)
            // The person's own file, even though it lies in the shelf's folder
            let own = kept.appendingPathComponent("own.txt")
            try write("mine", to: own)
            #expect(try store.add([own]).first?.keptFile == nil)
            try store.clear()
            #expect(FileManager.default.fileExists(atPath: own.path))
            // Shelves saved before copies were marked still open
            try store.add([own])
            var saved = try #require(try JSONSerialization.jsonObject(with: Data(contentsOf: store.fileURL)) as? [[String: Any]])
            saved[0]["keptFile"] = nil
            try JSONSerialization.data(withJSONObject: saved).write(to: store.fileURL)
            #expect(store.load().count == 1)
        }
    }

    @Test func ordinaryFilesInAMacOSXFolderAreUnzipped() throws {
        try inTemp { root in
            let archive = root.appendingPathComponent("a.zip"), out = root.appendingPathComponent("a", isDirectory: true)
            try makeStoredZip(at: archive, entries: ["__MACOSX/mine/notes.txt", "__MACOSX/._photo.jpg", "photo.jpg"].map {
                TestZipEntry(name: $0, data: Data("x".utf8))
            })
            #expect(Set(try ZipArchive.unzip(archive, to: out).map(\.lastPathComponent)) == ["notes.txt", "photo.jpg"])
        }
    }

    @Test func unzippedPermissionsBelongToTheirOwnFile() throws {
        try inTemp { root in
            let archive = root.appendingPathComponent("a.zip"), out = root.appendingPathComponent("a", isDirectory: true)
            try makeStoredZip(at: archive, entries: [
                TestZipEntry(name: "__MACOSX/mine/tool", data: Data("x".utf8), permissions: 0o755),
                TestZipEntry(name: "secret.txt", data: Data("x".utf8), permissions: 0o600),
            ])
            for file in try ZipArchive.unzip(archive, to: out) {
                let permissions = try FileManager.default.attributesOfItem(atPath: file.path)[.posixPermissions] as? Int
                #expect(permissions == (file.lastPathComponent == "tool" ? 0o755 : 0o600), "\(file.lastPathComponent)")
            }
        }
    }
}

@MainActor @Test func closingFloatingFilesLetsGoOfAllAndFolds() {
    let model = FloatModel()
    var reported: [URL]?
    model.add([URL(fileURLWithPath: "/tmp/one"), URL(fileURLWithPath: "/tmp/two")])
    model.setExpanded(true)
    model.onURLsChange = { reported = $0 }
    model.clear()
    #expect(model.urls.isEmpty && !model.expanded && reported == [])
}

extension FilesTests {
    @MainActor @Test func aFolderKeepsItsWholeNameInItsZip() throws {
        try inTemp { root in
            let folder = root.appendingPathComponent("v1.2"), file = root.appendingPathComponent("notes.txt")
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try Data().write(to: file)
            #expect(FilesModule.zipName(for: folder) == "v1.2")
            #expect(FilesModule.zipName(for: file) == "notes")
        }
    }

    @Test func infoGivesTheSizeAPictureIsShownAt() async throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).jpg")
        defer { try? FileManager.default.removeItem(at: file) }
        try ImagesTests.Fixture.write(try ImagesTests.Fixture.quadrants(width: 80, height: 60), to: file, format: .jpg,
                                      metadata: [kCGImagePropertyOrientation as String: 6])
        #expect(try await FileInfoEngine.info(for: file).dimensions == CGSize(width: 60, height: 80))
    }
}

extension FilesTests {
    @Test(arguments: [String.Encoding.isoLatin1, .utf16, .utf8]) func textFilesKeepTheirLettersWhateverTheirEncoding(encoding: String.Encoding) async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let source = root.appendingPathComponent("a.md")
        try #require("Café olé".data(using: encoding)).write(to: source)
        #expect(try String(contentsOf: await DocumentConverter.convert(source, to: .text), encoding: .utf8) == "Café olé")
    }
}
