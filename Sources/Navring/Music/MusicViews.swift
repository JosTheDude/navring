import SwiftUI

struct MusicArtworkView: View {
    let title: String
    let artworkData: Data?
    var size: CGFloat = 76

    var body: some View {
        Group {
            if let artworkData, let image = NSImage(data: artworkData) {
                Image(nsImage: image)
                    .resizable()
                    .scaledToFill()
            } else {
                placeholder
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: size * 0.16, style: .continuous))
        .accessibilityLabel("Album art")
    }

    private var placeholder: some View {
        let hash = stableHash(title)
        let hue = Double(hash % 360) / 360
        let initial = title.trimmingCharacters(in: .whitespacesAndNewlines).first.map(String.init) ?? "♪"
        return ZStack {
            LinearGradient(
                colors: [Color(hue: hue, saturation: 0.52, brightness: 0.62), Color(hue: (hue + 0.12).truncatingRemainder(dividingBy: 1), saturation: 0.46, brightness: 0.3)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            VStack(spacing: 2) {
                Text(initial.uppercased())
                    .font(.system(size: size * 0.34, weight: .bold, design: .rounded))
                Image(systemName: "music.note")
                    .font(.system(size: size * 0.16, weight: .semibold))
                    .opacity(0.75)
            }
            .foregroundStyle(.white.opacity(0.92))
        }
    }

    private func stableHash(_ text: String) -> UInt64 {
        var hash: UInt64 = 14695981039346656037
        for byte in text.utf8 {
            hash ^= UInt64(byte)
            hash &*= 1099511628211
        }
        return hash
    }
}

struct MusicScrubber: View {
    let position: TimeInterval
    let duration: TimeInterval
    let onSeek: (TimeInterval) -> Void
    @State private var editedPosition: Double?

    var body: some View {
        HStack(spacing: 6) {
            Text(timeString(editedPosition ?? position))
                .font(.caption2.monospacedDigit())
                .foregroundStyle(.secondary)
                .frame(width: 34, alignment: .leading)
            Slider(
                value: Binding(
                    get: { editedPosition ?? min(position, max(duration, 0.1)) },
                    set: { editedPosition = $0 }
                ),
                in: 0...max(duration, 0.1),
                onEditingChanged: { editing in
                    if !editing, let editedPosition {
                        onSeek(editedPosition)
                        self.editedPosition = nil
                    }
                }
            )
            .controlSize(.mini)
            .accessibilityLabel("Playback position")
            Text(timeString(duration))
                .font(.caption2.monospacedDigit())
                .foregroundStyle(.secondary)
                .frame(width: 34, alignment: .trailing)
        }
    }

    private func timeString(_ value: TimeInterval) -> String {
        let total = max(0, Int(value.rounded()))
        return String(format: "%d:%02d", total / 60, total % 60)
    }
}

struct MusicControls: View {
    let state: MusicPlaybackState
    let lyricsOpen: Bool
    let previous: () -> Void
    let playPause: () -> Void
    let next: () -> Void
    let toggleLyrics: () -> Void

    var body: some View {
        HStack(spacing: 14) {
            Button(action: previous) {
                Image(systemName: "backward.fill")
            }
            .accessibilityLabel("Previous track")
            Button(action: playPause) {
                Image(systemName: state == .playing ? "pause.fill" : "play.fill")
                    .font(.title3)
            }
            .accessibilityLabel(state == .playing ? "Pause" : "Play")
            Button(action: next) {
                Image(systemName: "forward.fill")
            }
            .accessibilityLabel("Next track")
            Spacer()
            Button(action: toggleLyrics) {
                Image(systemName: lyricsOpen ? "text.bubble.fill" : "text.bubble")
            }
            .accessibilityLabel(lyricsOpen ? "Hide lyrics" : "Show lyrics")
        }
        .buttonStyle(.borderless)
        .foregroundStyle(.primary)
    }
}

struct MusicLyricsView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let state: LyricsLoadState
    let position: TimeInterval
    let allowLyrics: () -> Void

    var body: some View {
        Group {
            switch state {
            case .idle:
                emptyState("Play a song to see lyrics")
            case .needsConsent:
                VStack(spacing: 8) {
                    Text("Lyrics come from LRCLIB. Only the title, artist, album and duration are sent.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                    Button("Allow lyrics", action: allowLyrics)
                        .controlSize(.small)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(10)
            case .loading:
                VStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text("Loading lyrics").font(.caption).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            case .loaded(let lyrics):
                loadedLyrics(lyrics)
            case .unavailable(let message):
                emptyState(message)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    @ViewBuilder
    private func loadedLyrics(_ lyrics: ParsedLyrics) -> some View {
        if lyrics.isSynced {
            let active = lyrics.activeLineIndex(at: position)
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 7) {
                        ForEach(Array(lyrics.synced.enumerated()), id: \.offset) { index, line in
                            Text(line.text.isEmpty ? " " : line.text)
                                .font(index == active ? .callout.weight(.semibold) : .callout)
                                .foregroundStyle(index == active ? Color.primary : Color.secondary)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .id(index)
                        }
                    }
                    .padding(10)
                }
                .onChange(of: active) { _, newValue in
                    if let newValue {
                        if reduceMotion {
                            proxy.scrollTo(newValue, anchor: .center)
                        } else {
                            withAnimation(.easeOut(duration: 0.2)) { proxy.scrollTo(newValue, anchor: .center) }
                        }
                    }
                }
            }
        } else {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 7) {
                    ForEach(Array(lyrics.plain.enumerated()), id: \.offset) { _, line in
                        Text(line)
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                .padding(10)
            }
        }
    }

    private func emptyState(_ message: String) -> some View {
        Text(message)
            .font(.caption)
            .foregroundStyle(.secondary)
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(10)
    }
}

/// The ring's own material, so the player looks like a part of it.
struct MusicSurface: ViewModifier {
    let radius: CGFloat
    @ObservedObject private var look = Look.shared

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .circular)
        content
            .background(shape.fill(.black.opacity(look.material.darkening)))
            .background(shape.fill(look.material.fill))
            .clipShape(shape)
            .overlay(shape.strokeBorder(.white.opacity(0.14), lineWidth: 0.7))
            .tint(look.accent)
    }
}

struct MusicPlayerCard: View {
    let playback: MusicPlaybackSnapshot
    let position: TimeInterval
    let lyricsOpen: Bool
    let lyricsState: LyricsLoadState
    let onSeek: (TimeInterval) -> Void
    let onPrevious: () -> Void
    let onPlayPause: () -> Void
    let onNext: () -> Void
    let onToggleLyrics: () -> Void
    let onAllowLyrics: () -> Void
    let onClose: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                if let track = playback.track {
                    MusicArtworkView(title: track.title, artworkData: track.artworkData, size: 76)
                } else {
                    Image(systemName: "music.note")
                        .font(.system(size: 26, weight: .medium))
                        .foregroundStyle(.secondary)
                        .frame(width: 76, height: 76)
                        .background(.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .accessibilityHidden(true)
                }
                VStack(alignment: .leading, spacing: 7) {
                    if let track = playback.track {
                        Text(track.title)
                            .font(.headline)
                            .lineLimit(1)
                            .padding(.trailing, 14) // room for the close button
                        Text(track.artist.isEmpty ? playback.kind.title : track.artist)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                        MusicScrubber(position: position, duration: track.duration, onSeek: onSeek)
                        MusicControls(
                            state: playback.state,
                            lyricsOpen: lyricsOpen,
                            previous: onPrevious,
                            playPause: onPlayPause,
                            next: onNext,
                            toggleLyrics: onToggleLyrics
                        )
                    } else {
                        Text("Nothing is playing")
                            .font(.headline)
                        HStack(spacing: 8) {
                            ForEach(MusicPlayerKind.allCases, id: \.self) { kind in
                                if let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: kind.bundleIdentifier) {
                                    Button("Open \(kind.title)") {
                                        NSWorkspace.shared.openApplication(at: app, configuration: NSWorkspace.OpenConfiguration())
                                    }
                                }
                            }
                        }
                        .controlSize(.small)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(12)
            .frame(height: 122)
            .overlay(alignment: .topTrailing) {
                Button(action: onClose) {
                    Image(systemName: "xmark")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(.secondary)
                        .frame(width: 20, height: 20)
                        .background(.white.opacity(0.08), in: Circle())
                }
                .buttonStyle(.plain)
                .padding(8)
                .help("Close the player")
                .accessibilityLabel("Close player")
            }
            if lyricsOpen {
                Divider()
                MusicLyricsView(state: lyricsState, position: position, allowLyrics: onAllowLyrics)
                    .frame(height: 210)
            }
        }
    }
}

struct MusicTabView: View {
    let playing: Bool
    @ObservedObject private var look = Look.shared

    var body: some View {
        VStack(spacing: 7) {
            Image(systemName: playing ? "waveform" : "music.note")
                .font(.system(size: 13, weight: .semibold))
            Circle()
                .fill(playing ? look.accent : Color.secondary.opacity(0.5))
                .frame(width: 5, height: 5)
        }
        .foregroundStyle(.primary)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Music player")
    }
}

struct MusicBallView: View {
    let playback: MusicPlaybackSnapshot
    let playPause: () -> Void

    var body: some View {
        ZStack {
            MusicArtworkView(title: playback.track?.title ?? "Music", artworkData: playback.track?.artworkData, size: 82)
                .clipShape(Circle())
            Circle()
                .fill(.black.opacity(0.25))
            Button(action: playPause) {
                Image(systemName: playback.state == .playing ? "pause.fill" : "play.fill")
                    .font(.title2.weight(.semibold))
                    .foregroundStyle(.white)
                    .frame(width: 44, height: 44)
                    .background(.black.opacity(0.34), in: Circle())
            }
            .buttonStyle(.borderless)
            .accessibilityLabel(playback.state == .playing ? "Pause" : "Play")
        }
        .frame(width: 82, height: 82)
        .overlay(Circle().strokeBorder(.white.opacity(0.22), lineWidth: 1))
        .shadow(color: .black.opacity(0.3), radius: 12, y: 4)
        .accessibilityLabel("Floating music player")
    }
}

struct SongPillView: View {
    let track: MusicTrack
    let kind: MusicPlayerKind

    var body: some View {
        HStack(spacing: 9) {
            MusicArtworkView(title: track.title, artworkData: track.artworkData, size: 34)
            VStack(alignment: .leading, spacing: 1) {
                Text(track.title)
                    .font(.callout.weight(.semibold))
                    .lineLimit(1)
                Text(track.artist.isEmpty ? kind.title : track.artist)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .frame(width: 280, alignment: .leading)
        .modifier(MusicSurface(radius: 25))
        .accessibilityElement(children: .combine)
    }
}

struct MusicOverlayHost: View {
    @ObservedObject var music: MusicController
    @ObservedObject var window: MusicWindowController

    private var edge: Alignment { window.side == .right ? .trailing : .leading }

    var body: some View {
        content.contextMenu { Button("Close Player", action: window.hide) }
    }

    @ViewBuilder private var content: some View {
        if window.detached {
            MusicBallView(playback: music.playback, playPause: { music.playPause() })
                .padding(4)
                // Wins over the button in the middle, which still gets plain clicks.
                .highPriorityGesture(DragGesture(minimumDistance: 4).onChanged { _ in window.followPointer() })
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            docked
        }
    }

    /// One surface that grows from the tab into the player. It is never replaced, so hovering has nothing to lose.
    private var docked: some View {
        let size = window.expanded ? MusicWindowController.playerSize(lyrics: music.lyricsOpen) : MusicWindowController.tabSize
        return ZStack(alignment: edge) {
            MusicTabView(playing: music.playback.state == .playing)
                .frame(width: MusicWindowController.tabSize.width)
                .opacity(window.expanded ? 0 : 1)
                .accessibilityHidden(window.expanded)
                .accessibilityAddTraits(.isButton)
                .accessibilityAction { window.setExpanded(true) }
            if window.expanded {
                player.transition(.opacity)
            }
        }
        .frame(width: size.width, height: size.height, alignment: edge)
        .modifier(MusicSurface(radius: window.expanded ? 20 : MusicWindowController.tabSize.width / 2))
        .contentShape(Rectangle())
        .onHover { window.hover($0) }
        .padding(MusicWindowController.margin)
        .offset(y: window.offset)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: edge)
        .animation(.spring(response: 0.34, dampingFraction: 0.82), value: music.lyricsOpen)
    }

    private var player: some View {
        HStack(spacing: 0) {
            if window.side == .right { dragHandle }
            TimelineView(.periodic(from: .now, by: 0.5)) { timeline in
                MusicPlayerCard(
                    playback: music.playback,
                    position: music.playback.position(at: timeline.date),
                    lyricsOpen: music.lyricsOpen,
                    lyricsState: music.lyricsState,
                    onSeek: music.seek,
                    onPrevious: { music.previousTrack() },
                    onPlayPause: { music.playPause() },
                    onNext: { music.nextTrack() },
                    onToggleLyrics: { music.lyricsOpen.toggle() },
                    onAllowLyrics: music.allowLyrics,
                    onClose: window.hide
                )
            }
            if window.side == .left { dragHandle }
        }
        // Full size from the start: the surface uncovers it instead of squeezing it.
        .frame(width: MusicWindowController.playerSize(lyrics: false).width)
    }

    private var dragHandle: some View {
        Capsule(style: .circular)
            .fill(.secondary.opacity(0.7))
            .frame(width: 4, height: 34)
            .frame(width: 16)
            .frame(height: 122)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 4, coordinateSpace: .global).onChanged { window.dragDockedPlayer(translation: $0.translation) })
            .frame(maxHeight: .infinity, alignment: .top)
            .accessibilityLabel("Drag player away from the edge")
    }
}

enum MusicSamples {
    static let track = MusicTrack(
        title: "Northern Lights",
        artist: "Ava Stone",
        album: "Night Lines",
        duration: 214,
        artworkData: nil,
        artworkURL: nil
    )

    static var playback: MusicPlaybackSnapshot {
        MusicPlaybackSnapshot(kind: .spotify, state: .playing, track: track, position: 64, updatedAt: Date())
    }

    static var lyrics: ParsedLyrics {
        LRCParser.parse("""
        [ti:Northern Lights]
        [00:08.00]Silver streets below
        [00:17.00]The skyline starts to glow
        [00:29.00]We chase the northern lights
        [00:40.00]Until the morning comes
        """)
    }
}

struct MusicSettingsView: View {
    @AppStorage("music.lyrics.enabled") private var lyricsEnabled = false

    var body: some View {
        Form {
            Section("Lyrics") {
                Toggle("Load synced lyrics", isOn: Binding(
                    get: { lyricsEnabled },
                    set: { newValue in
                        lyricsEnabled = newValue
                        Task { @MainActor in MusicController.shared.lyricsSettingChanged() }
                    }
                ))
                Text("LRCLIB receives only the song title, artist, album and duration. Responses are size-limited and cached. Nothing is sent until this is turned on.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Section("Player") {
                Text("The player folds into a tab at the screen edge. Hover the tab to open it. Drag its grip away from the screen edge to make a floating ball, then drop it near either edge to dock it again. Close it with its X, by right-clicking the tab or ball, or by choosing Music in the ring again. Play, next and previous are also slices in the Quick ring, under Utilities.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }
}
