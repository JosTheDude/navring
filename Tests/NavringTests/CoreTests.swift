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
    private func checker(_ defaults: UserDefaults, reply: @escaping () throws -> (Int, String), announce: @escaping (String) -> Void = { _ in }) -> UpdateChecker {
        UpdateChecker(current: "0.9.0", defaults: defaults, fetch: { request in
            let (status, body) = try reply()
            return (Data(body.utf8), HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!)
        }, announce: announce)
    }

    @Test func versionsCompareByNumberAndOddTagsAreRefused() throws {
        #expect(UpdateChecker.isNewer("0.10.0", than: "0.9.0"))
        #expect(!UpdateChecker.isNewer("0.9.0", than: "0.9.0"))
        #expect(!UpdateChecker.isNewer("0.8.9", than: "0.9.0"))
        #expect(try UpdateChecker.version(from: Data(#"{"tag_name":"v1.2.3"}"#.utf8), status: 200) == "1.2.3")
        #expect(try UpdateChecker.version(from: Data(), status: 404) == nil)
        #expect(throws: (any Error).self) { try UpdateChecker.version(from: Data(#"{"tag_name":"nightly now"}"#.utf8), status: 200) }
        #expect(throws: (any Error).self) { try UpdateChecker.version(from: Data(), status: 500) }
    }

    @Test func aReleaseIsAnnouncedOnceAndRememberedAndFailuresAreRetried() async throws {
        let suite = "navring-tests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        var announced: [String] = []
        var reply: () throws -> (Int, String) = { throw URLError(.notConnectedToInternet) }
        let updates = checker(defaults, reply: { try reply() }, announce: { announced.append($0) })
        await updates.check(quietly: true)
        #expect(updates.isDue && updates.status == .idle)
        await updates.check()
        #expect(updates.status == .failed)
        reply = { (200, #"{"tag_name":"v0.10.0"}"#) }
        await updates.check(quietly: true)
        await updates.check(quietly: true)
        #expect(announced == ["0.10.0"])
        #expect(!updates.isDue)
        #expect(checker(defaults, reply: { try reply() }).available == "0.10.0")
    }
}
