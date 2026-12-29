import AppKit

/// Synchronous Apple-event bridge. Every script is fixed apart from numeric seek positions, and every
/// entry point first verifies that the player is already running so Apple events can never launch it.
enum MusicScriptBridge {
    private static let separator = "\u{1e}"

    private static let appleMusicQuery = """
    tell application "Music"
        set sep to character id 30
        try
            set stateText to player state as string
            if stateText is "stopped" then
                return stateText & sep & "" & sep & "" & sep & "" & sep & "0" & sep & "0"
            end if
            set trackName to (name of current track) as string
            set artistName to (artist of current track) as string
            set albumName to (album of current track) as string
            set durationMilliseconds to round ((duration of current track) * 1000)
            set positionMilliseconds to round ((player position) * 1000)
            return stateText & sep & trackName & sep & artistName & sep & albumName & sep & (durationMilliseconds as string) & sep & (positionMilliseconds as string)
        on error
            return "unknown" & sep & "" & sep & "" & sep & "" & sep & "0" & sep & "0"
        end try
    end tell
    """

    private static let spotifyQuery = """
    tell application "Spotify"
        set sep to character id 30
        try
            set stateText to player state as string
            if stateText is "stopped" then
                return stateText & sep & "" & sep & "" & sep & "" & sep & "0" & sep & "0" & sep & ""
            end if
            set trackName to (name of current track) as string
            set artistName to (artist of current track) as string
            set albumName to (album of current track) as string
            set durationMilliseconds to duration of current track
            set positionMilliseconds to round ((player position) * 1000)
            set artURL to (artwork url of current track) as string
            return stateText & sep & trackName & sep & artistName & sep & albumName & sep & (durationMilliseconds as string) & sep & (positionMilliseconds as string) & sep & artURL
        on error
            return "unknown" & sep & "" & sep & "" & sep & "" & sep & "0" & sep & "0" & sep & ""
        end try
    end tell
    """


    private static let appleMusicPlayPause = "tell application \"Music\" to playpause"
    private static let appleMusicNext = "tell application \"Music\" to next track"
    private static let appleMusicPrevious = "tell application \"Music\" to previous track"
    private static let spotifyPlayPause = "tell application \"Spotify\" to playpause"
    private static let spotifyNext = "tell application \"Spotify\" to next track"
    private static let spotifyPrevious = "tell application \"Spotify\" to previous track"
    private static let appleMusicSeekFormat = """
    tell application "Music"
        set player position to %f
    end tell
    """
    private static let spotifySeekFormat = """
    tell application "Spotify"
        set player position to %f
    end tell
    """

    private static let appleMusicArtwork = """
    tell application "Music"
        try
            return data of artwork 1 of current track
        on error
            return missing value
        end try
    end tell
    """

    static func isRunning(_ kind: MusicPlayerKind) -> Bool {
        NSRunningApplication.runningApplications(withBundleIdentifier: kind.bundleIdentifier).contains { !$0.isTerminated }
    }

    static func query(_ kind: MusicPlayerKind, now: Date = Date()) -> MusicPlaybackSnapshot? {
        guard isRunning(kind) else { return nil }
        let source = kind == .appleMusic ? appleMusicQuery : spotifyQuery
        guard let text = execute(source)?.stringValue,
              var snapshot = parseStatus(text, kind: kind, now: now) else { return nil }
        if kind == .appleMusic, snapshot.track != nil {
            snapshot.track?.artworkData = queryAppleMusicArtwork()
        }
        return snapshot
    }

    static func playPause(_ kind: MusicPlayerKind) {
        runConstantScript(kind == .appleMusic ? appleMusicPlayPause : spotifyPlayPause, kind: kind)
    }

    static func nextTrack(_ kind: MusicPlayerKind) {
        runConstantScript(kind == .appleMusic ? appleMusicNext : spotifyNext, kind: kind)
    }

    static func previousTrack(_ kind: MusicPlayerKind) {
        runConstantScript(kind == .appleMusic ? appleMusicPrevious : spotifyPrevious, kind: kind)
    }

    static func setPosition(_ position: TimeInterval, kind: MusicPlayerKind) {
        guard isRunning(kind), position.isFinite else { return }
        // Only this validated number ever enters a script template; no user metadata or free text does.
        let template = kind == .appleMusic ? appleMusicSeekFormat : spotifySeekFormat
        execute(String(format: template, locale: Locale(identifier: "en_US_POSIX"), max(0, position)))
    }

    private static func runConstantScript(_ source: String, kind: MusicPlayerKind) {
        guard isRunning(kind) else { return }
        execute(source)
    }

    @discardableResult
    private static func execute(_ source: String) -> NSAppleEventDescriptor? {
        var error: NSDictionary?
        // The default is two minutes, and this waits on the main thread.
        let result = NSAppleScript(source: "with timeout of 3 seconds\n\(source)\nend timeout")?.executeAndReturnError(&error)
        return error == nil ? result : nil
    }

    private static func queryAppleMusicArtwork() -> Data? {
        guard let descriptor = execute(appleMusicArtwork) else { return nil }
        let direct = descriptor.data
        if !direct.isEmpty { return direct }
        if let coerced = descriptor.coerce(toDescriptorType: typeData) {
            let data = coerced.data
            return data.isEmpty ? nil : data
        }
        return nil
    }

    private static func milliseconds(_ field: String) -> Double {
        guard let value = Double(field.trimmingCharacters(in: .whitespacesAndNewlines)), (0...1e12).contains(value) else { return 0 }
        return value
    }

    static func parseStatus(_ text: String, kind: MusicPlayerKind, now: Date = Date()) -> MusicPlaybackSnapshot? {
        let fields = text.components(separatedBy: separator)
        let expected = kind == .appleMusic ? 6 : 7
        // More fields means a name contains the separator, and everything after it would be misread.
        guard fields.count == expected else { return nil }
        let state = MusicPlaybackState(scriptValue: fields[0])
        let title = fields[1].trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else {
            return MusicPlaybackSnapshot.inactive(kind, at: now)
        }
        let durationMilliseconds = milliseconds(fields[4])
        let positionMilliseconds = milliseconds(fields[5])
        var artworkURL: URL?
        if kind == .spotify, fields.count > 6 {
            let value = fields[6].trimmingCharacters(in: .whitespacesAndNewlines)
            if value.hasPrefix("https://") { artworkURL = URL(string: value) }
        }
        let track = MusicTrack(
            title: title,
            artist: fields[2].trimmingCharacters(in: .whitespacesAndNewlines),
            album: fields[3].trimmingCharacters(in: .whitespacesAndNewlines),
            duration: max(0, durationMilliseconds / 1000),
            artworkData: nil,
            artworkURL: artworkURL
        )
        return MusicPlaybackSnapshot(
            kind: kind,
            state: state,
            track: track,
            position: max(0, positionMilliseconds / 1000),
            updatedAt: now
        )
    }
}
