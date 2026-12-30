import SwiftUI

enum MusicModule: Module {
    static var items: [RingItem] {
        [
            RingItem(
                id: "system.music",
                title: "Music",
                symbol: "music.note",
                rings: [.starter],
                isOn: { MusicController.shared.isVisible },
                run: { _ in MusicController.shared.toggleVisible() }
            ),
            // The player opens on hover. These reach it from the keyboard.
            RingItem(id: "system.music.open", title: "Open player", symbol: "music.note.list", rings: [.starter],
                     run: { _ in MusicController.shared.openForKeyboard() }),
            RingItem(id: "system.music.playPause", title: "Play or pause", symbol: "playpause", rings: [.starter],
                     run: { _ in MusicController.shared.playPause(fromRing: true) }),
            RingItem(id: "system.music.next", title: "Next song", symbol: "forward.end", rings: [.starter],
                     run: { _ in MusicController.shared.nextTrack(fromRing: true) }),
            RingItem(id: "system.music.previous", title: "Previous song", symbol: "backward.end", rings: [.starter],
                     run: { _ in MusicController.shared.previousTrack(fromRing: true) }),
        ]
    }

    static var settings: [SettingsPane] {
        [
            SettingsPane(id: "music", title: "Music", symbol: "music.note") {
                AnyView(MusicSettingsView())
            },
        ]
    }

    static var snapshots: [Snapshot] {
        [
            Snapshot(name: "music-player", size: CGSize(width: 380, height: 170)) {
                AnyView(
                    MusicPlayerCard(
                        playback: MusicSamples.playback,
                        position: 64,
                        lyricsOpen: false,
                        lyricsState: .idle,
                        onSeek: { _ in },
                        onPrevious: {},
                        onPlayPause: {},
                        onNext: {},
                        onToggleLyrics: {},
                        onAllowLyrics: {},
                        onClose: {}
                    )
                    .modifier(MusicSurface(radius: 20))
                    .padding(16)
                )
            },
            Snapshot(name: "music-empty", size: CGSize(width: 380, height: 154)) {
                AnyView(
                    MusicPlayerCard(playback: .inactive(.appleMusic), position: 0, lyricsOpen: false, lyricsState: .idle, onSeek: { _ in },
                                    onPrevious: {}, onPlayPause: {}, onNext: {}, onToggleLyrics: {}, onAllowLyrics: {}, onClose: {})
                        .modifier(MusicSurface(radius: 20))
                        .padding(16)
                )
            },
            Snapshot(name: "music-lyrics", size: CGSize(width: 380, height: 390)) {
                AnyView(
                    MusicPlayerCard(
                        playback: MusicSamples.playback,
                        position: 31,
                        lyricsOpen: true,
                        lyricsState: .loaded(MusicSamples.lyrics),
                        onSeek: { _ in },
                        onPrevious: {},
                        onPlayPause: {},
                        onNext: {},
                        onToggleLyrics: {},
                        onAllowLyrics: {},
                        onClose: {}
                    )
                    .modifier(MusicSurface(radius: 20))
                    .padding(16)
                )
            },
            Snapshot(name: "music-lyrics-consent", size: CGSize(width: 380, height: 390)) {
                AnyView(
                    MusicPlayerCard(
                        playback: MusicSamples.playback,
                        position: 31,
                        lyricsOpen: true,
                        lyricsState: .needsConsent,
                        onSeek: { _ in },
                        onPrevious: {},
                        onPlayPause: {},
                        onNext: {},
                        onToggleLyrics: {},
                        onAllowLyrics: {},
                        onClose: {}
                    )
                    .modifier(MusicSurface(radius: 20))
                    .padding(16)
                )
            },
            Snapshot(name: "music-ball", size: CGSize(width: 110, height: 110)) {
                AnyView(MusicBallView(playback: MusicSamples.playback, playPause: {}).padding(12))
            },
            Snapshot(name: "music-pill", size: CGSize(width: 320, height: 82)) {
                AnyView(SongPillView(track: MusicSamples.track, kind: .spotify).padding(14))
            },
            Snapshot(name: "music-tab", size: CGSize(width: 48, height: 170)) {
                AnyView(MusicTabView(playing: true).frame(width: 22, height: 138).modifier(MusicSurface(radius: 11)).padding(8))
            },
            Snapshot(name: "music-settings", size: CGSize(width: 540, height: 300)) {
                AnyView(MusicSettingsView())
            },
        ]
    }

    static func start() {
        MusicController.shared.start()
    }

    static func stop() {
        MusicController.shared.stop()
    }
}
