import Foundation

enum MusicPlayerKind: String, Codable, Sendable, CaseIterable {
    case appleMusic
    case spotify

    var title: String {
        switch self {
        case .appleMusic: "Music"
        case .spotify: "Spotify"
        }
    }

    var bundleIdentifier: String {
        switch self {
        case .appleMusic: "com.apple.Music"
        case .spotify: "com.spotify.client"
        }
    }

    var notificationName: Notification.Name {
        switch self {
        case .appleMusic: Notification.Name("com.apple.Music.playerInfo")
        case .spotify: Notification.Name("com.spotify.client.PlaybackStateChanged")
        }
    }
}

enum MusicPlaybackState: String, Codable, Sendable {
    case playing, paused, stopped, unknown

    init(scriptValue: String) {
        switch scriptValue.lowercased() {
        case "playing": self = .playing
        case "paused": self = .paused
        case "stopped": self = .stopped
        default: self = .unknown
        }
    }
}

struct MusicTrack: Equatable, Sendable {
    var title: String
    var artist: String
    var album: String
    var duration: TimeInterval
    var artworkData: Data?
    /// Spotify supplies an HTTPS artwork URL. Navring deliberately does not fetch it.
    var artworkURL: URL?

    var stableID: String {
        [title, artist, album, String(Int(duration * 1000))].joined(separator: "\u{1f}")
    }
}

struct MusicPlaybackSnapshot: Equatable, Sendable {
    var kind: MusicPlayerKind
    var state: MusicPlaybackState
    var track: MusicTrack?
    var position: TimeInterval
    var updatedAt: Date

    static func inactive(_ kind: MusicPlayerKind, at now: Date = Date()) -> MusicPlaybackSnapshot {
        MusicPlaybackSnapshot(kind: kind, state: .stopped, track: nil, position: 0, updatedAt: now)
    }

    /// The players only speak when something changes. While they are playing, time is advanced locally
    /// from the last event instead of polling them.
    func position(at now: Date) -> TimeInterval {
        guard state == .playing else { return clamped(position) }
        return clamped(position + now.timeIntervalSince(updatedAt))
    }

    private func clamped(_ value: TimeInterval) -> TimeInterval {
        guard let duration = track?.duration, duration > 0 else { return max(0, value) }
        return min(max(0, value), duration)
    }

    func replacing(position: TimeInterval, at now: Date = Date()) -> MusicPlaybackSnapshot {
        MusicPlaybackSnapshot(kind: kind, state: state, track: track, position: position, updatedAt: now)
    }
}

struct LyricsLine: Equatable, Sendable {
    var time: TimeInterval
    var text: String
}

struct ParsedLyrics: Equatable, Sendable {
    var synced: [LyricsLine]
    var plain: [String]

    var isSynced: Bool { !synced.isEmpty }
    var isEmpty: Bool { synced.isEmpty && plain.isEmpty }

    func activeLineIndex(at time: TimeInterval) -> Int? {
        guard isSynced else { return nil }
        var active: Int?
        for (index, line) in synced.enumerated() where line.time <= time {
            active = index
        }
        return active
    }
}

enum LyricsLoadState: Equatable, Sendable {
    case idle
    case needsConsent
    case loading
    case loaded(ParsedLyrics)
    case unavailable(String)
}
