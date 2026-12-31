import AppKit
import Security

/// Where the Upload slice sends files. Nothing is ever sent until the person has chosen one.
enum UploadHost: String, CaseIterable {
    case none, hackClub, litterbox, custom

    var title: String {
        switch self {
        case .none: "Off"
        case .hackClub: "Hack Club CDN"
        case .litterbox: "Litterbox"
        case .custom: "Custom"
        }
    }
}

/// How to send one file, and where the link is in the answer.
struct UploadTarget: Equatable {
    var name: String
    var address: URL
    var fileField = "file"
    var fields: [String: String] = [:]
    var headers: [String: String] = [:]
    /// The place of the link in a JSON answer, such as "url" or "files.0.url". Empty when the answer is the link itself.
    var linkPath = ""
}

/// The key for a host, kept in the Keychain.
struct UploadKeys {
    var read: (UploadHost) -> String
    var save: (String, UploadHost) throws -> Void

    static let keychain = UploadKeys(read: { host in
        var query = query(host)
        query[kSecReturnData] = true
        var found: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &found) == errSecSuccess, let data = found as? Data else { return "" }
        return String(decoding: data, as: UTF8.self)
    }, save: { key, host in
        let query = query(host)
        let key = key.trimmingCharacters(in: .whitespacesAndNewlines)
        var status = SecItemDelete(query as CFDictionary)
        if !key.isEmpty { status = SecItemAdd(query.merging([kSecValueData: Data(key.utf8)]) { $1 } as CFDictionary, nil) }
        guard status == errSecSuccess || status == errSecItemNotFound else { throw ToolError("The Keychain didn't save the key. Try again.") }
    })

    private static func query(_ host: UploadHost) -> [CFString: Any] {
        [kSecClass: kSecClassGenericPassword, kSecAttrService: "io.github.josthedude.Navring.upload", kSecAttrAccount: host.rawValue]
    }
}

@MainActor final class UploadSettings: ObservableObject {
    static let shared = UploadSettings()

    @Published var host: UploadHost { didSet { defaults.set(host.rawValue, forKey: "upload.host") } }
    @Published var asksFirst: Bool { didSet { defaults.set(asksFirst, forKey: "upload.asksFirst") } }
    @Published var lifetime: String { didSet { defaults.set(lifetime, forKey: "upload.lifetime") } }
    @Published var address: String { didSet { defaults.set(address, forKey: "upload.address") } }
    @Published var fileField: String { didSet { defaults.set(fileField, forKey: "upload.fileField") } }
    @Published var header: String { didSet { defaults.set(header, forKey: "upload.header") } }
    @Published var linkPath: String { didSet { defaults.set(linkPath, forKey: "upload.linkPath") } }

    let keys: UploadKeys
    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard, keys: UploadKeys = .keychain) {
        self.defaults = defaults
        self.keys = keys
        host = defaults.string(forKey: "upload.host").flatMap(UploadHost.init) ?? .none
        asksFirst = defaults.object(forKey: "upload.asksFirst") as? Bool ?? true
        lifetime = defaults.string(forKey: "upload.lifetime") ?? "24h"
        address = defaults.string(forKey: "upload.address") ?? ""
        fileField = defaults.string(forKey: "upload.fileField") ?? "file"
        header = defaults.string(forKey: "upload.header") ?? "Authorization"
        linkPath = defaults.string(forKey: "upload.linkPath") ?? "url"
    }

    /// The address typed for a custom host. Only https, because a key and a file are sent there.
    var customAddress: URL? {
        guard let url = URL(string: address.trimmingCharacters(in: .whitespacesAndNewlines)), url.scheme?.lowercased() == "https", url.host != nil else { return nil }
        return url
    }

    /// Nil until everything the chosen host needs has been filled in.
    func target() -> UploadTarget? {
        switch host {
        case .none: return nil
        case .hackClub:
            let key = keys.read(.hackClub)
            guard !key.isEmpty else { return nil }
            return UploadTarget(name: host.title, address: URL(string: "https://cdn.hackclub.com/api/v4/upload")!,
                                headers: ["Authorization": "Bearer \(key)"], linkPath: "url")
        case .litterbox:
            return UploadTarget(name: host.title, address: URL(string: "https://litterbox.catbox.moe/resources/internals/api.php")!,
                                fileField: "fileToUpload", fields: ["reqtype": "fileupload", "time": lifetime])
        case .custom:
            guard let url = customAddress else { return nil }
            let key = keys.read(.custom), header = header.trimmingCharacters(in: .whitespaces)
            return UploadTarget(name: url.host ?? host.title, address: url, fileField: fileField.isEmpty ? "file" : fileField,
                                headers: key.isEmpty || header.isEmpty ? [:] : [header: key],
                                linkPath: linkPath.trimmingCharacters(in: .whitespaces))
        }
    }
}

enum Uploader {
    /// Sends the request with the file at the URL as its body.
    typealias Send = @Sendable (URLRequest, URL, @escaping @Sendable (Double) -> Void) async throws -> (Data, URLResponse)

    @MainActor static func upload(_ urls: [URL], settings: UploadSettings = .shared) {
        guard !urls.isEmpty else { Jobs.fail("Choose a file first."); return }
        guard let target = settings.target() else { SettingsWindowController.open(pane: "upload"); return }
        guard !settings.asksFirst || confirm(urls, target, settings) else { return }
        Jobs.run(urls.count == 1 ? "Uploading \(urls[0].lastPathComponent)" : "Uploading \(urls.count) files") { progress in
            var result = try await Jobs.batchMany(urls, progress: progress, message: { $0 == 1 ? "Link copied" : "\($0) links copied" }) { url, step in
                [try await link(for: url, target: target, progress: step)]
            }
            let links = result.urls.map(\.absoluteString)
            result.urls = [] // links, which Finder can't show
            if links.count == 1, result.detail == nil { result.detail = links[0] }
            await MainActor.run {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(links.joined(separator: "\n"), forType: .string)
            }
            return result
        }
    }

    @MainActor private static func confirm(_ urls: [URL], _ target: UploadTarget, _ settings: UploadSettings) -> Bool {
        let alert = NSAlert()
        alert.messageText = "Upload \(urls.count == 1 ? "“\(urls[0].lastPathComponent)”" : "\(urls.count) files") to \(target.name)?"
        alert.informativeText = "Anyone with the link can open \(urls.count == 1 ? "it" : "them")."
        alert.addButton(withTitle: "Upload")
        alert.addButton(withTitle: "Cancel")
        alert.showsSuppressionButton = true
        NSApp.activate(ignoringOtherApps: true)
        guard alert.runModal() == .alertFirstButtonReturn else { return false }
        if alert.suppressionButton?.state == .on { settings.asksFirst = false }
        return true
    }

    static func link(for file: URL, target: UploadTarget, progress: @escaping @Sendable (Double) -> Void, send: Send = Uploader.send) async throws -> URL {
        guard try file.resourceValues(forKeys: [.isDirectoryKey]).isDirectory != true else { throw ToolError("Folders can't be uploaded. Zip it first.") }
        let boundary = "navring-\(UUID().uuidString)"
        let body = FileManager.default.temporaryDirectory.appendingPathComponent(boundary)
        defer { try? FileManager.default.removeItem(at: body) }
        try writeBody(of: file, target: target, boundary: boundary, to: body)
        var request = URLRequest(url: target.address)
        request.httpMethod = "POST"
        for (name, value) in target.headers { request.setValue(value, forHTTPHeaderField: name) }
        request.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        let (data, response) = try await send(request, body, progress)
        return try link(in: data, status: (response as? HTTPURLResponse)?.statusCode ?? 0, target: target)
    }

    /// Written to a file a piece at a time, so a long video never has to fit in memory.
    static func writeBody(of file: URL, target: UploadTarget, boundary: String, to body: URL) throws {
        func quoted(_ text: String) -> String {
            text.replacingOccurrences(of: "\"", with: "%22").replacingOccurrences(of: "\r", with: "%0D").replacingOccurrences(of: "\n", with: "%0A")
        }
        guard FileManager.default.createFile(atPath: body.path, contents: nil, attributes: [.posixPermissions: 0o600]) else { throw ToolError("There is no room to prepare the upload.") }
        let output = try FileHandle(forWritingTo: body), input = try FileHandle(forReadingFrom: file)
        defer { try? output.close(); try? input.close() }
        for (name, value) in target.fields.sorted(by: { $0.key < $1.key }) {
            try output.write(contentsOf: Data("--\(boundary)\r\nContent-Disposition: form-data; name=\"\(quoted(name))\"\r\n\r\n\(value)\r\n".utf8))
        }
        try output.write(contentsOf: Data("--\(boundary)\r\nContent-Disposition: form-data; name=\"\(quoted(target.fileField))\"; filename=\"\(quoted(file.lastPathComponent))\"\r\nContent-Type: application/octet-stream\r\n\r\n".utf8))
        while try autoreleasepool(invoking: {
            guard let piece = try input.read(upToCount: 1 << 20), !piece.isEmpty else { return false }
            try output.write(contentsOf: piece)
            return true
        }) { try Task.checkCancellation() }
        try output.write(contentsOf: Data("\r\n--\(boundary)--\r\n".utf8))
    }

    static func link(in data: Data, status: Int, target: UploadTarget) throws -> URL {
        let json = try? JSONSerialization.jsonObject(with: data)
        guard (200..<300).contains(status) else {
            if status == 401 || status == 403 { throw ToolError("\(target.name) didn't accept the key. Check it in Settings, Upload.") }
            let answer = json as? [String: Any]
            let reason = (answer?["message"] ?? answer?["error"]) as? String
            throw ToolError(reason.map { "\(target.name): \($0.prefix(200))" } ?? "\(target.name) answered with error \(status).")
        }
        var found = target.linkPath.isEmpty ? String(decoding: data, as: UTF8.self) : nil
        if !target.linkPath.isEmpty {
            var value = json
            for part in target.linkPath.split(separator: ".") {
                if let list = value as? [Any] { value = Int(part).flatMap { list.indices.contains($0) ? list[$0] : nil } }
                else { value = (value as? [String: Any])?[String(part)] }
            }
            found = value as? String
        }
        guard let text = found?.trimmingCharacters(in: .whitespacesAndNewlines), let url = URL(string: text),
              ["http", "https"].contains(url.scheme?.lowercased()), url.host != nil else {
            throw ToolError("\(target.name) took the file, but its answer has no link where Navring looked.")
        }
        return url
    }

    static let send: Send = { request, body, progress in
        do {
            return try await session.upload(for: request, fromFile: body, delegate: UploadDelegate(progress: progress))
        } catch let error as URLError where error.code == .cancelled {
            throw CancellationError()
        }
    }

    /// Keeps no cookies and no copy of the answers.
    private static let session = URLSession(configuration: .ephemeral)
}

private final class UploadDelegate: NSObject, URLSessionTaskDelegate {
    let progress: @Sendable (Double) -> Void
    init(progress: @escaping @Sendable (Double) -> Void) { self.progress = progress }

    func urlSession(_ session: URLSession, task: URLSessionTask, didSendBodyData bytesSent: Int64, totalBytesSent: Int64, totalBytesExpectedToSend: Int64) {
        if totalBytesExpectedToSend > 0 { progress(Double(totalBytesSent) / Double(totalBytesExpectedToSend)) }
    }

    /// The key and the file only go to the address the person chose.
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest) async -> URLRequest? { nil }
}
