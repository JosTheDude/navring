import Foundation
import Testing
@testable import Navring

@Suite struct UploadTests {
    private let target = UploadTarget(name: "Host", address: URL(string: "https://example.com/up")!, headers: ["Authorization": "Bearer k"], linkPath: "url")

    private func file(_ name: String, _ text: String = "hello") throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("navring-upload-test-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let file = folder.appendingPathComponent(name)
        try Data(text.utf8).write(to: file)
        return file
    }

    @Test func aFileGoesOutAsAFormAndItsLinkComesBack() async throws {
        var target = target
        target.fields = ["time": "1h"]
        let file = try file("a\"b.txt")
        defer { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
        let seen = Seen()
        let link = try await Uploader.link(for: file, target: target, progress: { _ in }) { request, body, _ in
            seen.request = request; seen.body = try String(contentsOf: body, encoding: .utf8); seen.file = body
            return (Data(#"{"url":"https://cdn.example.com/x/a.txt"}"#.utf8), HTTPURLResponse(url: request.url!, statusCode: 201, httpVersion: nil, headerFields: nil)!)
        }
        #expect(link.absoluteString == "https://cdn.example.com/x/a.txt")
        #expect(seen.request?.httpMethod == "POST" && seen.request?.value(forHTTPHeaderField: "Authorization") == "Bearer k")
        let boundary = try #require(seen.request?.value(forHTTPHeaderField: "Content-Type")?.components(separatedBy: "boundary=").last)
        #expect(seen.body == "--\(boundary)\r\nContent-Disposition: form-data; name=\"time\"\r\n\r\n1h\r\n--\(boundary)\r\nContent-Disposition: form-data; name=\"file\"; filename=\"a%22b.txt\"\r\nContent-Type: application/octet-stream\r\n\r\nhello\r\n--\(boundary)--\r\n")
        #expect(!FileManager.default.fileExists(atPath: try #require(seen.file).path)) // the copy of the file is gone
        await #expect(throws: ToolError.self) { try await Uploader.link(for: file.deletingLastPathComponent(), target: target, progress: { _ in }) }
    }

    @Test func answersAreReadOrExplained() throws {
        func link(_ text: String, _ status: Int = 200, path: String) throws -> String {
            var target = target
            target.linkPath = path
            return try Uploader.link(in: Data(text.utf8), status: status, target: target).absoluteString
        }
        #expect(try link("https://a.b/c.png\n", path: "") == "https://a.b/c.png")
        #expect(try link(#"{"files":[{"url":"https://a.b/c"}]}"#, path: "files.0.url") == "https://a.b/c")
        for bad in ["{}", #"{"files":[]}"#, #"{"files":[{"url":"file:///etc"}]}"#, "nope"] {
            #expect(throws: ToolError.self) { try link(bad, path: "files.0.url") }
        }
        #expect { try link(#"{"error":"x","message":"Too big"}"#, 402, path: "url") } throws: { $0.localizedDescription == "Host: Too big" }
        #expect { try link("", 401, path: "url") } throws: { $0.localizedDescription.contains("didn't accept the key") }
    }

    @MainActor @Test func nothingIsSentUntilItIsSetUp() throws {
        let suite = "\(NSTemporaryDirectory())navring-upload-test-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let saved = Seen()
        let settings = UploadSettings(defaults: defaults, keys: UploadKeys(read: { _ in saved.body }, save: { key, _ in saved.body = key }))
        #expect(settings.host == .none && settings.asksFirst && settings.target() == nil)
        settings.host = .hackClub
        #expect(settings.target() == nil)
        saved.body = "sk"
        #expect(settings.target()?.headers == ["Authorization": "Bearer sk"])
        settings.host = .custom
        settings.address = "http://example.com/up" // a key must not go out unencrypted
        #expect(settings.target() == nil)
        settings.address = "https://example.com/up"
        #expect(settings.target()?.address.absoluteString == "https://example.com/up")
        #expect(UploadSettings(defaults: defaults, keys: settings.keys).host == .custom)
    }

    private final class Seen: @unchecked Sendable {
        var request: URLRequest?
        var body = ""
        var file: URL?
    }
}
