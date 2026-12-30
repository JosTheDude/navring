import Foundation
import Testing
@testable import Navring

@Suite struct MusicTests {

    @MainActor @Test func musicItemIsAStarterRingToggle() {
        let item = MusicModule.items.first { $0.id == "system.music" }
        #expect(item?.rings.contains(.starter) == true)
        #expect(item?.isOn != nil)
        #expect(item?.run != nil)
    }
    /// The tab, the player and the player with lyrics share the screen edge, also next to a corner.
    @Test(arguments: [MusicDockSide.left, .right], [nil, 40, 880, -500] as [Double?])
    @MainActor func dockedPlayerStaysOnScreenAtItsEdge(side: MusicDockSide, centerY: Double?) {
        let bounds = CGRect(x: 100, y: 0, width: 1400, height: 900)
        for size in [MusicWindowController.tabSize, MusicWindowController.playerSize(lyrics: false), MusicWindowController.playerSize(lyrics: true)] {
            let frame = MusicWindowController.dockedFrame(size: size, side: side, centerY: centerY, bounds: bounds)
            #expect(bounds.contains(frame))
            #expect(side == .left ? frame.minX == bounds.minX : frame.maxX == bounds.maxX)
        }
    }

    /// The window has to follow the state, or the tab is drawn as large as the player.
    @MainActor @Test func windowMatchesTheTabAfterFoldingQuickly() async throws {
        let player = MusicWindowController()
        player.present = { _ in }
        player.show()
        for value in [false, true, false, true, false] { player.setExpanded(value) }
        try await Task.sleep(for: .milliseconds(900))
        let margin = MusicWindowController.margin * 2, tab = MusicWindowController.tabSize
        #expect(!player.expanded)
        #expect(player.panel?.frame.size == CGSize(width: tab.width + margin, height: tab.height + margin))
        #expect(player.offset == 0)
    }

    @Test func lrcParsesSeveralTimestampsOnOneLine() {
        let parsed = LRCParser.parse("[00:10.00][01:05.50]Repeated line")
        #expect(parsed.isSynced)
        #expect(parsed.synced.count == 2)
        #expect(parsed.synced.map(\.time) == [10, 65.5])
        #expect(parsed.synced.allSatisfy { $0.text == "Repeated line" })
    }

    /// Anyone can publish lyrics, so a hostile line must not keep a processor busy.
    @Test func lrcReadsManyOpenBracketsQuickly() {
        let line = String(repeating: "<", count: 20_000)
        var parsed: ParsedLyrics?
        let time = ContinuousClock().measure { parsed = LRCParser.parse("[00:01.00]<00:01.50>Word \(line)") }
        #expect(parsed?.synced.first?.text == "Word " + line)
        #expect(time < .seconds(2))
    }

    @Test func lrcOffsetsShiftEveryTimestamp() {
        let earlier = LRCParser.parse("[offset:+2000]\n[00:10.00]First")
        #expect(earlier.synced.first?.time == 8)

        let later = LRCParser.parse("[offset:-1500]\n[00:10.00]First")
        #expect(later.synced.first?.time == 11.5)
    }

    @Test func lrcOffsetNeverMakesNegativeTimes() {
        let parsed = LRCParser.parse("[offset:+9000]\n[00:04.00]First")
        #expect(parsed.synced.first?.time == 0)
    }

    @Test func lrcKeepsPlainUnsyncedLyrics() {
        let parsed = LRCParser.parse("First line\n\nSecond line")
        #expect(!parsed.isSynced)
        #expect(parsed.plain == ["First line", "Second line"])
    }

    @Test func lrcSkipsMetadataAndStripsEnhancedTimestamps() {
        let parsed = LRCParser.parse("""
        [ti:Title]
        [ar:Artist]
        [00:02.00]One <00:02.50>word
        [length:03:00]
        """)
        #expect(parsed.synced.count == 1)
        #expect(parsed.synced.first?.text == "One word")
    }

    @Test func activeLyricLineUsesCurrentInterpolatedPosition() {
        let lyrics = ParsedLyrics(synced: [
            LyricsLine(time: 2, text: "Two"),
            LyricsLine(time: 5, text: "Five"),
            LyricsLine(time: 9, text: "Nine"),
        ], plain: [])
        #expect(lyrics.activeLineIndex(at: 1.99) == nil)
        #expect(lyrics.activeLineIndex(at: 2) == 0)
        #expect(lyrics.activeLineIndex(at: 7) == 1)
        #expect(lyrics.activeLineIndex(at: 20) == 2)
    }

    @Test func playbackPositionInterpolatesOnlyWhilePlaying() {
        let track = MusicTrack(title: "Song", artist: "Artist", album: "Album", duration: 100, artworkData: nil, artworkURL: nil)
        let start = Date(timeIntervalSince1970: 1000)
        var snapshot = MusicPlaybackSnapshot(kind: .spotify, state: .playing, track: track, position: 10, updatedAt: start)
        #expect(snapshot.position(at: start.addingTimeInterval(2.5)) == 12.5)
        #expect(snapshot.position(at: start.addingTimeInterval(200)) == 100)

        snapshot.state = .paused
        #expect(snapshot.position(at: start.addingTimeInterval(2.5)) == 10)
    }

    @Test func appleMusicStatusParses() {
        let sep = "\u{1e}"
        let now = Date(timeIntervalSince1970: 20)
        let text = ["playing", "Song", "Artist", "Album", "214000", "64000"].joined(separator: sep)
        let snapshot = MusicScriptBridge.parseStatus(text, kind: .appleMusic, now: now)
        #expect(snapshot?.state == .playing)
        #expect(snapshot?.track?.title == "Song")
        #expect(snapshot?.track?.duration == 214)
        #expect(snapshot?.position == 64)
        #expect(snapshot?.updatedAt == now)
    }

    @Test func spotifyStatusParsesMillisecondsAndHTTPSArtworkURLWithoutFetchingIt() {
        let sep = "\u{1e}"
        let text = ["paused", "Song", "Artist", "Album", "214000", "64000", "https://images.example/art.jpg"].joined(separator: sep)
        let snapshot = MusicScriptBridge.parseStatus(text, kind: .spotify, now: Date())
        #expect(snapshot?.state == .paused)
        #expect(snapshot?.track?.duration == 214)
        #expect(snapshot?.track?.artworkURL?.absoluteString == "https://images.example/art.jpg")

        let insecure = ["paused", "Song", "Artist", "Album", "214000", "64000", "http://images.example/art.jpg"].joined(separator: sep)
        #expect(MusicScriptBridge.parseStatus(insecure, kind: .spotify)?.track?.artworkURL == nil)
    }

    @Test func playerStatusWithNoTrackIsInactive() {
        let sep = "\u{1e}"
        let text = ["stopped", "", "", "", "0", "0"].joined(separator: sep)
        let snapshot = MusicScriptBridge.parseStatus(text, kind: .appleMusic)
        #expect(snapshot?.state == .stopped)
        #expect(snapshot?.track == nil)
        #expect(MusicScriptBridge.parseStatus("bad", kind: .appleMusic) == nil)
        let extraField = ["playing", "A", "B", "C", "D", "1000", "0"].joined(separator: "\u{1e}")
        #expect(MusicScriptBridge.parseStatus(extraField, kind: .appleMusic) == nil)
        let absurd = ["playing", "A", "B", "C", "1e30", "nan"].joined(separator: "\u{1e}")
        #expect(MusicScriptBridge.parseStatus(absurd, kind: .appleMusic)?.track?.duration == 0)
    }

    @Test func lrclibRequestSendsOnlyAllowedMetadata() throws {
        let track = MusicTrack(title: "A & B", artist: "The Artist", album: "An Album", duration: 214.4, artworkData: nil, artworkURL: nil)
        let url = LRCLibClient.makeURL(for: track)
        #expect(url?.scheme == "https")
        #expect(url?.host == "lrclib.net")
        #expect(url?.path == "/api/get")
        let components = URLComponents(url: try #require(url), resolvingAgainstBaseURL: false)
        let query = Dictionary(uniqueKeysWithValues: (components?.queryItems ?? []).map { ($0.name, $0.value ?? "") })
        #expect(query == [
            "track_name": "A & B",
            "artist_name": "The Artist",
            "album_name": "An Album",
            "duration": "214",
        ])
    }


    @Test func lrclibRequestUsesGenericUserAgent() throws {
        let track = MusicTrack(title: "Song", artist: "Artist", album: "Album", duration: 200, artworkData: nil, artworkURL: nil)
        let request = try #require(LRCLibClient.makeRequest(for: track))
        #expect(request.value(forHTTPHeaderField: "User-Agent") == "Navring")
        #expect(request.timeoutInterval == 15)
    }

    @Test func lrclibDecodePrefersSyncedLyricsThenPlainLyrics() throws {
        let client = LRCLibClient(cache: LyricsCache(directory: FileManager.default.temporaryDirectory))
        let syncedData = Data(#"{"syncedLyrics":"[00:01.00]One","plainLyrics":"Plain"}"#.utf8)
        let synced = try client.decode(syncedData)
        #expect(synced.isSynced)
        #expect(synced.synced.first?.text == "One")

        let plainData = Data(#"{"syncedLyrics":null,"plainLyrics":"First\nSecond"}"#.utf8)
        let plain = try client.decode(plainData)
        #expect(!plain.isSynced)
        #expect(plain.plain == ["First", "Second"])

        let instrumental = try client.decode(Data(#"{"instrumental":true}"#.utf8))
        #expect(instrumental.isEmpty)
    }

    @Test func lrclibDecodeRejectsOversizedResponses() {
        let client = LRCLibClient(cache: LyricsCache(directory: FileManager.default.temporaryDirectory), maximumResponseBytes: 8)
        var rejected = false
        do {
            _ = try client.decode(Data(repeating: 65, count: 9))
        } catch {
            rejected = true
        }
        #expect(rejected)
    }

    @Test func lyricsCacheRoundTripsInTemporaryDirectory() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let cache = LyricsCache(directory: folder)
        let data = Data("{\"syncedLyrics\":\"[00:01.00]Hi\"}".utf8)
        await cache.store(data, for: "key")
        #expect(await cache.data(for: "key") == data)
        let file = folder.appendingPathComponent("key.json")
        let attributes = try FileManager.default.attributesOfItem(atPath: file.path)
        #expect((attributes[.posixPermissions] as? Int) == 0o600)
    }
}

extension MusicTests {
    @MainActor @Test func aPausedPlayerDoesNotHideTheOnePlaying() {
        func snapshot(_ kind: MusicPlayerKind, _ state: MusicPlaybackState) -> MusicPlaybackSnapshot {
            MusicPlaybackSnapshot(kind: kind, state: state, track: nil, position: 0, updatedAt: Date())
        }
        #expect(!MusicController.shows(snapshot(.spotify, .paused), over: snapshot(.appleMusic, .playing)))
        #expect(MusicController.shows(snapshot(.spotify, .playing), over: snapshot(.appleMusic, .playing)))
        #expect(MusicController.shows(snapshot(.appleMusic, .paused), over: snapshot(.appleMusic, .playing)))
        #expect(MusicController.shows(snapshot(.spotify, .paused), over: snapshot(.appleMusic, .paused)))
    }

    @Test func lyricsSungTogetherStayInTheirOrder() {
        #expect(LRCParser.parse("[00:05.00]Zebra\n[00:05.00]Apple\n[00:01.00]First").synced.map(\.text) == ["First", "Zebra", "Apple"])
    }
}
