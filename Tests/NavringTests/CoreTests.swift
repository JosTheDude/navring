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
