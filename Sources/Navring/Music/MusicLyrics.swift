import CryptoKit
import Foundation

enum LRCParser {
    /// Parses ordinary LRC. A line may carry several timestamps, `[offset:±ms]` shifts every timestamp
    /// (positive offsets make lines appear earlier), and lyrics with no timestamps remain readable as plain text.
    static func parse(_ input: String) -> ParsedLyrics {
        var synced: [LyricsLine] = []
        var plain: [String] = []
        var offsetMilliseconds = 0

        for rawLine in input.components(separatedBy: .newlines) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            guard !line.isEmpty else { continue }
            if let offset = metadataOffset(in: line) {
                offsetMilliseconds = offset
                continue
            }
            let stamps = timestamps(atStartOf: line)
            if stamps.values.isEmpty {
                if isMetadataLine(line) { continue }
                let text = strippingEnhancedTimestamps(from: line).trimmingCharacters(in: .whitespaces)
                if !text.isEmpty { plain.append(text) }
            } else {
                let text = strippingEnhancedTimestamps(from: String(line.dropFirst(stamps.consumedCharacters)))
                    .trimmingCharacters(in: .whitespaces)
                for stamp in stamps.values {
                    synced.append(LyricsLine(time: stamp, text: text))
                }
            }
        }

        guard !synced.isEmpty else { return ParsedLyrics(synced: [], plain: plain) }
        let shift = TimeInterval(offsetMilliseconds) / 1000
        let shifted: [LyricsLine] = synced.map { line in
            LyricsLine(time: max(0, line.time - shift), text: line.text)
        }
        // Lines sung at the same time stay in the order they were written
        let adjusted = shifted.enumerated().sorted { ($0.element.time, $0.offset) < ($1.element.time, $1.offset) }.map(\.element)
        return ParsedLyrics(synced: adjusted, plain: [])
    }

    private static func timestamps(atStartOf line: String) -> (values: [TimeInterval], consumedCharacters: Int) {
        var values: [TimeInterval] = []
        var index = line.startIndex
        while index < line.endIndex, line[index] == "[" {
            guard let close = line[index...].firstIndex(of: "]") else { break }
            let content = String(line[line.index(after: index)..<close])
            guard let value = parseTimestamp(content) else { break }
            values.append(value)
            index = line.index(after: close)
        }
        return (values, line.distance(from: line.startIndex, to: index))
    }

    private static func parseTimestamp(_ content: String) -> TimeInterval? {
        let parts = content.split(separator: ":", maxSplits: 1)
        guard parts.count == 2, let minutes = Double(parts[0]) else { return nil }
        let secondsText = String(parts[1]).replacingOccurrences(of: ",", with: ".")
        guard let seconds = Double(secondsText), minutes >= 0, seconds >= 0 else { return nil }
        return minutes * 60 + seconds
    }

    private static func metadataOffset(in line: String) -> Int? {
        let lower = line.lowercased()
        guard lower.hasPrefix("[offset:"), lower.hasSuffix("]") else { return nil }
        let start = line.index(line.startIndex, offsetBy: "[offset:".count)
        let end = line.index(before: line.endIndex)
        return Int(line[start..<end].trimmingCharacters(in: .whitespaces))
    }

    private static func isMetadataLine(_ line: String) -> Bool {
        guard line.hasPrefix("["), let close = line.firstIndex(of: "]") else { return false }
        let content = line[line.index(after: line.startIndex)..<close]
        return content.contains(":") && parseTimestamp(String(content)) == nil
    }

    private static func strippingEnhancedTimestamps(from text: String) -> String {
        var result = ""
        var index = text.startIndex
        while index < text.endIndex {
            // A timestamp is short, and looking further would read the rest of the line again for every "<"
            if text[index] == "<", let close = text[index...].prefix(24).firstIndex(of: ">") {
                let content = String(text[text.index(after: index)..<close])
                if parseTimestamp(content) != nil {
                    index = text.index(after: close)
                    continue
                }
            }
            result.append(text[index])
            index = text.index(after: index)
        }
        return result
    }
}

actor LyricsCache {
    private let directory: URL
    private var memory: [String: Data] = [:]

    init(directory: URL? = nil) {
        if let directory {
            self.directory = directory
        } else {
            let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            self.directory = base.appendingPathComponent("Navring/Lyrics", isDirectory: true)
        }
    }

    func data(for key: String) -> Data? {
        if let data = memory[key] { return data }
        let file = directory.appendingPathComponent(key).appendingPathExtension("json")
        guard let data = try? Data(contentsOf: file) else { return nil }
        memory[key] = data
        return data
    }

    func store(_ data: Data, for key: String) {
        memory[key] = data
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let file = directory.appendingPathComponent(key).appendingPathExtension("json")
            try data.write(to: file, options: .atomic)
            try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
        } catch {
            // The in-memory copy still serves this launch if the disk cache is unavailable.
        }
    }

    nonisolated static func key(for track: MusicTrack) -> String {
        let input = [track.title, track.artist, track.album, String(Int(track.duration.rounded()))]
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
            .joined(separator: "\u{1f}")
        return SHA256.hash(data: Data(input.utf8)).map { String(format: "%02x", $0) }.joined()
    }
}

struct LRCLibClient: Sendable {
    private struct Response: Decodable {
        var instrumental: Bool?
        var plainLyrics: String?
        var syncedLyrics: String?
    }

    let session: URLSession
    let cache: LyricsCache
    let maximumResponseBytes: Int

    /// Ephemeral, because the shared session would keep every song requested in a cache file, and cookies with it.
    init(session: URLSession = URLSession(configuration: .ephemeral), cache: LyricsCache = LyricsCache(), maximumResponseBytes: Int = 256 * 1024) {
        self.session = session
        self.cache = cache
        self.maximumResponseBytes = maximumResponseBytes
    }

    static func makeURL(for track: MusicTrack) -> URL? {
        var components = URLComponents(string: "https://lrclib.net/api/get")
        components?.queryItems = [
            URLQueryItem(name: "track_name", value: track.title),
            URLQueryItem(name: "artist_name", value: track.artist),
            URLQueryItem(name: "album_name", value: track.album),
            URLQueryItem(name: "duration", value: String(Int(track.duration.rounded()))),
        ]
        return components?.url
    }

    static func makeRequest(for track: MusicTrack) -> URLRequest? {
        guard let url = makeURL(for: track) else { return nil }
        var request = URLRequest(url: url, timeoutInterval: 15)
        request.setValue("Navring", forHTTPHeaderField: "User-Agent")
        return request
    }

    func fetch(track: MusicTrack) async throws -> ParsedLyrics {
        let key = LyricsCache.key(for: track)
        if let cached = await cache.data(for: key) {
            return try decode(cached)
        }
        guard let request = Self.makeRequest(for: track) else { throw ToolError("Lyrics could not be requested for this song") }
        let (bytes, response) = try await session.bytes(for: request)
        if let http = response as? HTTPURLResponse {
            guard (200..<300).contains(http.statusCode) else { throw ToolError("No lyrics were found for this song") }
        }
        var data = Data()
        data.reserveCapacity(16 * 1024)
        for try await byte in bytes {
            data.append(byte)
            if data.count > maximumResponseBytes {
                throw ToolError("The lyrics response was too large")
            }
        }
        let parsed = try decode(data)
        await cache.store(data, for: key)
        return parsed
    }

    func decode(_ data: Data) throws -> ParsedLyrics {
        guard data.count <= maximumResponseBytes else { throw ToolError("The lyrics response was too large") }
        let response = try JSONDecoder().decode(Response.self, from: data)
        if response.instrumental == true { return ParsedLyrics(synced: [], plain: []) }
        if let synced = response.syncedLyrics?.trimmingCharacters(in: .whitespacesAndNewlines), !synced.isEmpty {
            let parsed = LRCParser.parse(synced)
            if !parsed.isEmpty { return parsed }
        }
        if let plain = response.plainLyrics?.trimmingCharacters(in: .whitespacesAndNewlines), !plain.isEmpty {
            return ParsedLyrics(synced: [], plain: plain.components(separatedBy: .newlines).map {
                $0.trimmingCharacters(in: .whitespaces)
            }.filter { !$0.isEmpty })
        }
        return ParsedLyrics(synced: [], plain: [])
    }
}
