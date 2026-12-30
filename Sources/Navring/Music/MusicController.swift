import SwiftUI

@MainActor final class MusicController: ObservableObject {
    static let shared = MusicController()

    @Published private(set) var playback: MusicPlaybackSnapshot = .inactive(.appleMusic)
    @Published private(set) var lyricsState: LyricsLoadState = .idle
    @Published var lyricsOpen = false {
        didSet { MusicWindowController.shared.lyricsChanged() }
    }

    private var observers: [NSObjectProtocol] = []
    private var lyricsTask: Task<Void, Never>?
    private let lyricsClient = LRCLibClient()

    private init() {}

    var lyricsEnabled: Bool {
        UserDefaults.standard.bool(forKey: "music.lyrics.enabled")
    }

    func start() {
        guard observers.isEmpty else { return }
        let center = DistributedNotificationCenter.default()
        for kind in MusicPlayerKind.allCases {
            let observer = center.addObserver(forName: kind.notificationName, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in self?.playerDidChange(kind) }
            }
            observers.append(observer)
        }
        refresh()
    }

    func stop() {
        let center = DistributedNotificationCenter.default()
        for observer in observers { center.removeObserver(observer) }
        observers.removeAll()
        lyricsTask?.cancel()
        lyricsTask = nil
        MusicWindowController.shared.hide()
        SongPillController.shared.hide()
    }

    func toggleVisible() {
        MusicWindowController.shared.toggle()
        if isVisible { refreshSoon() }
    }

    func openForKeyboard() {
        MusicWindowController.shared.openForKeyboard()
        refreshSoon()
    }

    /// Asking a player can hold everything up for a moment, so the window gets to open first.
    private func refreshSoon() {
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(450))
            self?.refresh()
        }
    }

    var isVisible: Bool {
        MusicWindowController.shared.isVisible
    }

    private func refresh() {
        let snapshots = MusicPlayerKind.allCases.compactMap { MusicScriptBridge.query($0) }
        if let playing = snapshots.first(where: { $0.state == .playing }) {
            updatePlayback(playing, announceSong: false)
        } else if let active = snapshots.first(where: { $0.track != nil }) {
            updatePlayback(active, announceSong: false)
        } else {
            updatePlayback(.inactive(playback.kind), announceSong: false)
        }
    }

    private func playerDidChange(_ kind: MusicPlayerKind) {
        guard let snapshot = MusicScriptBridge.query(kind) else {
            if playback.kind == kind { refresh() } // the other player may still have a song
            return
        }
        guard Self.shows(snapshot, over: playback) || !MusicScriptBridge.isRunning(playback.kind) else { return }
        updatePlayback(snapshot, announceSong: true)
    }

    /// Pausing one player must not take the song away that the other one is playing.
    static func shows(_ new: MusicPlaybackSnapshot, over current: MusicPlaybackSnapshot) -> Bool {
        new.kind == current.kind || new.state == .playing || current.state != .playing
    }

    private func updatePlayback(_ snapshot: MusicPlaybackSnapshot, announceSong: Bool) {
        let oldID = playback.track?.stableID
        playback = snapshot
        let newID = snapshot.track?.stableID
        guard oldID != newID else { return }
        if announceSong, oldID != nil, let track = snapshot.track {
            SongPillController.shared.show(track: track, kind: snapshot.kind)
        }
        loadLyricsForCurrentTrack()
    }

    func playPause(fromRing: Bool = false) {
        let kind = playback.kind
        MusicScriptBridge.playPause(kind)
        refreshAfterCommand(kind, showsCard: fromRing && !isVisible)
    }

    func previousTrack(fromRing: Bool = false) {
        let kind = playback.kind
        MusicScriptBridge.previousTrack(kind)
        refreshAfterCommand(kind, showsCard: fromRing && !isVisible)
    }

    func nextTrack(fromRing: Bool = false) {
        let kind = playback.kind
        MusicScriptBridge.nextTrack(kind)
        refreshAfterCommand(kind, showsCard: fromRing && !isVisible)
    }

    func seek(to position: TimeInterval) {
        playback = playback.replacing(position: position)
        MusicScriptBridge.setPosition(position, kind: playback.kind)
    }

    /// Without the player on screen, a card says what the command did.
    private func refreshAfterCommand(_ kind: MusicPlayerKind, showsCard: Bool) {
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(250))
            guard let self, !Task.isCancelled else { return }
            let snapshot = MusicScriptBridge.query(kind)
            if let snapshot { self.updatePlayback(snapshot, announceSong: true) }
            guard showsCard else { return }
            if let snapshot, let track = snapshot.track {
                Jobs.note(snapshot.state == .playing ? "Playing" : "Paused", detail: "\(track.title) by \(track.artist)")
            } else if snapshot == nil, MusicScriptBridge.isRunning(kind) {
                Jobs.warn("\(kind.title) did not answer", detail: "Check that Navring may control it in System Settings, Privacy & Security, Automation.")
            } else {
                Jobs.warn("Nothing is playing", detail: "Start a song in Music or Spotify first.")
            }
        }
    }

    func allowLyrics() {
        UserDefaults.standard.set(true, forKey: "music.lyrics.enabled")
        loadLyricsForCurrentTrack()
    }

    func lyricsSettingChanged() {
        loadLyricsForCurrentTrack()
    }

    private func loadLyricsForCurrentTrack() {
        lyricsTask?.cancel()
        guard let track = playback.track, playback.state != .stopped else {
            lyricsState = .idle
            return
        }
        guard lyricsEnabled else {
            lyricsState = .needsConsent
            return
        }
        lyricsState = .loading
        lyricsTask = Task { @MainActor [weak self] in
            guard let self else { return }
            do {
                let parsed = try await self.lyricsClient.fetch(track: track)
                guard !Task.isCancelled, self.playback.track?.stableID == track.stableID else { return }
                self.lyricsState = parsed.isEmpty ? .unavailable("No lyrics were found for this song") : .loaded(parsed)
            } catch is CancellationError {
            } catch {
                guard !Task.isCancelled else { return }
                self.lyricsState = .unavailable(error.localizedDescription)
            }
        }
    }
}
