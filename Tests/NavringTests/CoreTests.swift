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

    @MainActor @Test func itemIDsAreUnique() {
        func flatten(_ items: [RingItem]) -> [RingItem] { items + items.flatMap { flatten($0.children) } }
        let ids = flatten(Registry.items).map(\.id)
        #expect(Set(ids).count == ids.count)
    }
}
