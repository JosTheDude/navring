import Foundation
import Testing
@testable import Navring

@Suite struct CoreTests {
    @Test func ringForSelection() {
        func ring(_ names: String...) -> RingKind { .ring(for: names.map { URL(fileURLWithPath: "/nowhere/\($0)") }) }
        #expect(ring("a.heic", "b.png") == .image)
        #expect(ring("a.pdf") == .pdf)
        #expect(ring("a.mov") == .video)
        #expect(ring("a.m4a") == .audio)
        #expect(ring("a.docx") == .file)
        #expect(ring("a.pdf", "b.png") == .file)
        #expect(RingKind.ring(for: []) == .starter)
    }

    @Test func outputNeverOverwrites() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let source = folder.appendingPathComponent("a.png")
        try Data().write(to: source)
        #expect(Output.sibling(of: source).lastPathComponent == "a 2.png")
        #expect(Output.sibling(of: source, ext: "jpg").lastPathComponent == "a.jpg")
        #expect(Output.sibling(of: source, suffix: "compressed").lastPathComponent == "a compressed.png")
    }

    @Test func cancelledWriteSavesNothing() async throws {
        let destination = Output.temporary(ext: "txt")
        await #expect(throws: CancellationError.self) {
            try await Task {
                try await Output.write(to: destination) { temp in
                    try Data("x".utf8).write(to: temp)
                    withUnsafeCurrentTask { $0?.cancel() }
                }
            }.value
        }
        #expect(!FileManager.default.fileExists(atPath: destination.path))
    }

    @MainActor @Test func itemIDsAreUnique() {
        func flatten(_ items: [RingItem]) -> [RingItem] { items + items.flatMap { flatten($0.children) } }
        let ids = flatten(Registry.items).map(\.id)
        #expect(Set(ids).count == ids.count)
    }
}

extension CoreTests {
    @Test func aFolderMadeMeanwhileIsNotReplaced() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let target = root.appendingPathComponent("parts")
        var made: FileIdentity?
        #expect(throws: (any Error).self) {
            try Output.writeFolder(to: target) { _ in
                try FileManager.default.createDirectory(at: target, withIntermediateDirectories: false)
                made = FileIdentity.at(target)
            }
        }
        #expect(made != nil && FileIdentity.at(target) == made)
    }

    @MainActor @Test func aCardThatWasUndoneIsNotRemovedByItsOldTimer() async throws {
        let card = Toast("x")
        card.finish(JobResult(message: "Moved", undo: { JobResult(message: "Undone") }))
        card.performUndo()
        for _ in 0..<100 where card.state != .done { try await Task.sleep(for: .milliseconds(10)) }
        #expect(card.title == "Undone")
    }
}

extension CoreTests {
    @Test func progressSkipsStepsNobodyCanSeeButNeverTheEnd() {
        let steps = ProgressSteps()
        let shown = (0...10_000).map { Double($0) / 10_000 }.filter(steps.shows)
        #expect(shown.count <= 201)
        #expect(shown.first == 0 && shown.last == 1)
        #expect(!steps.shows(1))
        #expect(steps.shows(0.2))
    }
}

@MainActor @Suite struct UpdateTests {
    private func link(_ tag: String) -> String { "https://github.com/JosTheDude/navring/releases/tag/\(tag)" }

    /// `reply` gives the address GitHub's "latest" page leads to.
    private func checker(_ defaults: UserDefaults, reply: @escaping () throws -> (Int, String), announce: @escaping (String) -> Void = { _ in }) -> UpdateChecker {
        UpdateChecker(current: "0.9.0", defaults: defaults, fetch: { _ in
            let (status, url) = try reply()
            return (Data(), HTTPURLResponse(url: URL(string: url)!, statusCode: status, httpVersion: nil, headerFields: nil)!)
        }, announce: announce)
    }

    @Test func versionsCompareByNumberAndOddTagsAreRefused() throws {
        #expect(UpdateChecker.isNewer("0.10.0", than: "0.9.0"))
        #expect(!UpdateChecker.isNewer("0.9.0", than: "0.9.0"))
        #expect(!UpdateChecker.isNewer("0.8.9", than: "0.9.0"))
        let inOrder = ["0.9.0", "0.10.0-beta.2", "0.10.0-beta.10", "0.10.0", "0.10.1-beta.1"]
        for (index, version) in inOrder.enumerated() {
            #expect(inOrder.filter { UpdateChecker.isNewer($0, than: version) } == Array(inOrder[(index + 1)...]))
        }
        let feed = ["v0.10.0-beta.9", "nightly", "v0.10.0-beta.10", "v0.9.0", "v9.0.0<script>"].map { "<link href=\"\(link($0))\"/>" }.joined(separator: "\n")
        #expect(UpdateChecker.newest(in: feed) == "0.10.0-beta.10")
        // Release notes may mention other versions, and they arrive escaped
        #expect(UpdateChecker.newest(in: "&lt;a href=&quot;\(link("v9.9.9"))&quot;&gt;") == nil)
    }

    @Test func aReleaseIsAnnouncedOnceAndRememberedAndFailuresAreRetried() async throws {
        let suite = "\(NSTemporaryDirectory())navring-tests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        var announced: [String] = []
        var reply: () throws -> (Int, String) = { throw URLError(.notConnectedToInternet) }
        let updates = checker(defaults, reply: { try reply() }, announce: { announced.append($0) })
        await updates.check(quietly: true)
        #expect(updates.isDue && updates.status == .idle)
        await updates.check()
        #expect(updates.status == .failed)
        for bad in [(500, link("v0.10.0")), (200, "https://wifi.example.com/sign-in")] {
            reply = { bad }
            await updates.check()
            #expect(updates.status == .failed && updates.isDue)
        }
        reply = { (200, "https://github.com/JosTheDude/navring/releases") }
        await updates.check()
        #expect(updates.status == .upToDate && updates.available == nil)
        reply = { [self] in (200, link("v0.10.0")) }
        await updates.check(quietly: true)
        await updates.check(quietly: true)
        #expect(announced == ["0.10.0"])
        #expect(!updates.isDue)
        #expect(checker(defaults, reply: { try reply() }).available == "0.10.0")
    }

    /// Real signatures, without a certificate: the rule is the identifier here and the certificate in a release.
    private func signedApp(in folder: URL, version: String, identifier: String = "com.example.update") throws -> URL {
        let app = folder.appendingPathComponent("Navring.app"), contents = app.appendingPathComponent("Contents")
        try FileManager.default.createDirectory(at: contents.appendingPathComponent("MacOS"), withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: contents.appendingPathComponent("Resources"), withIntermediateDirectories: true)
        try FileManager.default.copyItem(atPath: "/usr/bin/true", toPath: contents.appendingPathComponent("MacOS/Navring").path)
        try Data("fine".utf8).write(to: contents.appendingPathComponent("Resources/file"))
        let info: NSDictionary = ["CFBundleIdentifier": identifier, "CFBundleExecutable": "Navring", "CFBundlePackageType": "APPL", "CFBundleShortVersionString": version]
        try info.write(to: contents.appendingPathComponent("Info.plist"))
        #expect(try ProcessCommandRunner().runSynchronously("/usr/bin/codesign", ["--force", "--sign", "-", app.path]).status == 0)
        return app
    }

    @Test func anUpdateReplacesTheAppOnlyWhenItsSignatureAndVersionFit() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("navring-tests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        let app = try signedApp(in: root.appendingPathComponent("installed"), version: "0.9.0")
        func version() -> String? { NSDictionary(contentsOf: app.appendingPathComponent("Contents/Info.plist"))?["CFBundleShortVersionString"] as? String }
        #expect(UpdateInstaller(replacing: app) == nil) // no certificate to compare with
        var rule: SecRequirement?
        #expect(SecRequirementCreateWithString("identifier \"com.example.update\"" as CFString, [], &rule) == errSecSuccess)
        let installer = UpdateInstaller(app: app, requirement: try #require(rule))

        func zip(_ name: String, _ new: URL) throws -> URL {
            let zip = root.appendingPathComponent("\(name).zip")
            #expect(try ProcessCommandRunner().runSynchronously("/usr/bin/ditto", ["-c", "-k", "--keepParent", new.path, zip.path]).status == 0)
            return zip
        }
        let changed = try signedApp(in: root.appendingPathComponent("changed"), version: "0.10.0")
        try Data("evil".utf8).write(to: changed.appendingPathComponent("Contents/Resources/file"))
        let broken = root.appendingPathComponent("broken.zip")
        try Data("not a zip".utf8).write(to: broken)
        for bad in [try zip("changed", changed), broken,
                    try zip("other", signedApp(in: root.appendingPathComponent("other"), version: "0.10.0", identifier: "com.example.other")),
                    try zip("old", signedApp(in: root.appendingPathComponent("old"), version: "0.8.0"))] {
            await #expect(throws: ToolError.self) { try await installer.install("0.10.0", from: bad) }
            #expect(version() == "0.9.0")
        }
        try await installer.install("0.10.0", from: zip("good", signedApp(in: root.appendingPathComponent("good"), version: "0.10.0")))
        #expect(version() == "0.10.0")
        #expect(try FileManager.default.contentsOfDirectory(atPath: app.deletingLastPathComponent().path) == ["Navring.app"])
    }

    @Test func betasAreOnlyOfferedToPeopleWhoWantThem() async throws {
        let suite = "\(NSTemporaryDirectory())navring-tests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        var asked: [String] = []
        func updates(_ version: String) -> UpdateChecker {
            UpdateChecker(current: version, defaults: defaults, fetch: { request in
                let all = request.url!.lastPathComponent == "releases.atom"
                asked.append(all ? "all" : "latest")
                let body = "<link href=\"\(link("v0.10.0-beta.1"))\"/><link href=\"\(link("v0.9.0"))\"/>"
                let url = all ? request.url! : URL(string: link("v0.9.0"))!
                return (Data(body.utf8), HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!)
            }, announce: { _ in })
        }
        let finished = updates("0.9.0")
        await finished.check()
        #expect(asked == ["latest"] && finished.available == nil && !finished.includesBetas)

        let beta = updates("0.10.0-beta.0")
        await beta.check()
        #expect(asked == ["latest", "all"] && beta.available == "0.10.0-beta.1")
        // The finished version replaces the beta, and betas are still wanted
        let next = updates("0.9.0")
        #expect(next.includesBetas && next.available == "0.10.0-beta.1")
        next.includesBetas = false
        #expect(next.available == nil)
    }
}
