import SwiftUI

enum MediaModule: Module {
    static var items: [RingItem] {
        [
            RingItem(id: "video.convert", title: "Convert", symbol: "arrow.triangle.2.circlepath", rings: [.video], children: [
                convertChild("mp4", title: "MP4", video: true),
                convertChild("mov", title: "MOV", video: true),
                convertChild("gif", title: "GIF", video: true),
                convertChild("m4a", title: "M4A sound", video: true),
                convertChild("wav", title: "WAV sound", video: true),
            ]),
            item(id: "video.compress", title: "Compress", symbol: "arrow.down.right.and.arrow.up.left", rings: [.video]) { context in
                showCompress(context.urls, isAudio: false)
            },
            item(id: "video.trim", title: "Trim", symbol: "scissors", rings: [.video], accepts: { $0.count == 1 }) { context in
                guard let source = context.urls.first else { return }
                show("Trim video", size: CGSize(width: 760, height: 610)) {
                    MediaTrimSplitView(source: source, mode: .trim, isAudio: false)
                }
            },
            item(id: "video.split", title: "Split", symbol: "square.split.2x1", rings: [.video], accepts: { $0.count == 1 }) { context in
                guard let source = context.urls.first else { return }
                show("Split video", size: CGSize(width: 760, height: 630)) {
                    MediaTrimSplitView(source: source, mode: .split, isAudio: false)
                }
            },
            item(id: "video.join", title: "Join", symbol: "link", rings: [.video], accepts: { $0.count > 1 }) { context in
                show("Join video", size: CGSize(width: 650, height: 430)) {
                    MediaJoinView(sources: context.urls, isAudio: false)
                }
            },
            item(id: "video.speed", title: "Speed", symbol: "speedometer", rings: [.video]) { context in
                show("Change video speed", size: CGSize(width: 600, height: 370)) {
                    MediaSpeedView(sources: context.urls, isAudio: false)
                }
            },
            item(id: "video.crop", title: "Crop", symbol: "crop", rings: [.video], accepts: { $0.count == 1 }) { context in
                guard let source = context.urls.first else { return }
                show("Crop video", size: CGSize(width: 760, height: 620)) {
                    MediaCropView(source: source)
                }
            },
            item(id: "video.frames", title: "Save frames", symbol: "photo.on.rectangle", rings: [.video], accepts: { $0.count == 1 }) { context in
                guard let source = context.urls.first else { return }
                show("Save still frames", size: CGSize(width: 600, height: 340)) {
                    MediaFramesView(source: source)
                }
            },
            item(id: "video.mute", title: "Mute", symbol: "speaker.slash", rings: [.video]) { context in
                muteVideos(context.urls)
            },
            RingItem(id: "audio.convert", title: "Convert", symbol: "arrow.triangle.2.circlepath", rings: [.audio], children: [
                convertChild("m4a", title: "M4A", video: false),
                convertChild("wav", title: "WAV", video: false),
                convertChild("aiff", title: "AIFF", video: false),
                convertChild("flac", title: "FLAC", video: false),
            ]),
            item(id: "audio.compress", title: "Compress", symbol: "arrow.down.right.and.arrow.up.left", rings: [.audio]) { context in
                showCompress(context.urls, isAudio: true)
            },
            item(id: "audio.trim", title: "Trim", symbol: "scissors", rings: [.audio], accepts: { $0.count == 1 }) { context in
                guard let source = context.urls.first else { return }
                show("Trim sound", size: CGSize(width: 760, height: 480)) {
                    MediaTrimSplitView(source: source, mode: .trim, isAudio: true)
                }
            },
            item(id: "audio.split", title: "Split", symbol: "square.split.2x1", rings: [.audio], accepts: { $0.count == 1 }) { context in
                guard let source = context.urls.first else { return }
                show("Split sound", size: CGSize(width: 760, height: 500)) {
                    MediaTrimSplitView(source: source, mode: .split, isAudio: true)
                }
            },
            item(id: "audio.join", title: "Join", symbol: "link", rings: [.audio], accepts: { $0.count > 1 }) { context in
                show("Join sound", size: CGSize(width: 650, height: 430)) {
                    MediaJoinView(sources: context.urls, isAudio: true)
                }
            },
            item(id: "audio.speed", title: "Speed", symbol: "speedometer", rings: [.audio]) { context in
                show("Change sound speed", size: CGSize(width: 600, height: 370)) {
                    MediaSpeedView(sources: context.urls, isAudio: true)
                }
            },
        ]
    }

    static var snapshots: [Snapshot] {
        let demoURL = URL(fileURLWithPath: "/tmp/demo movie.mov")
        let demoAudioURL = URL(fileURLWithPath: "/tmp/demo sound.m4a")
        let probe = MediaProbe(duration: 8, byteCount: 14_000_000, hasVideo: true, hasAudio: true, naturalSize: CGSize(width: 1920, height: 1080), displaySize: CGSize(width: 1920, height: 1080), frameRate: 30, videoCodec: "avc1", audioCodec: "aac", videoDataRate: 10_000_000, audioDataRate: 128_000)
        return [
            Snapshot(name: "media-trim-video", size: CGSize(width: 760, height: 610)) {
                AnyView(MediaTrimSplitView(source: demoURL, mode: .trim, isAudio: false, demoModel: .demo(kind: .filmstrip)))
            },
            Snapshot(name: "media-split-video", size: CGSize(width: 760, height: 630)) {
                AnyView(MediaTrimSplitView(source: demoURL, mode: .split, isAudio: false, demoModel: .demo(kind: .filmstrip)))
            },
            Snapshot(name: "media-trim-audio", size: CGSize(width: 760, height: 480)) {
                AnyView(MediaTrimSplitView(source: demoAudioURL, mode: .trim, isAudio: true, demoModel: .demo(kind: .waveform)))
            },
            Snapshot(name: "media-gif", size: CGSize(width: 760, height: 700)) {
                AnyView(MediaGIFView(source: demoURL, demoModel: .demo(kind: .filmstrip)))
            },
            Snapshot(name: "media-compress-video", size: CGSize(width: 680, height: 370)) {
                AnyView(MediaCompressView(sources: [demoURL], isAudio: false, demoProbe: probe))
            },
            Snapshot(name: "media-compress-fit", size: CGSize(width: 680, height: 420)) {
                AnyView(MediaCompressView(sources: [demoURL], isAudio: false, preset: .fit, demoProbe: probe))
            },
            Snapshot(name: "media-compress-audio", size: CGSize(width: 680, height: 340)) {
                AnyView(MediaCompressView(sources: [demoAudioURL], isAudio: true, demoProbe: probe))
            },
            Snapshot(name: "media-speed", size: CGSize(width: 600, height: 370)) {
                AnyView(MediaSpeedView(sources: [demoURL], isAudio: false, demoDuration: 8))
            },
            Snapshot(name: "media-crop", size: CGSize(width: 760, height: 620)) {
                AnyView(MediaCropView(source: demoURL, demoModel: .demo(kind: .filmstrip)))
            },
            Snapshot(name: "media-frames", size: CGSize(width: 600, height: 340)) {
                AnyView(MediaFramesView(source: demoURL))
            },
            Snapshot(name: "media-join", size: CGSize(width: 650, height: 430)) {
                AnyView(MediaJoinView(sources: [demoURL, URL(fileURLWithPath: "/tmp/second movie.mov")], isAudio: false))
            },
        ]
    }

    private static func item(id: String,
                             title: String,
                             symbol: String,
                             rings: Set<RingKind>,
                             accepts: @escaping ([URL]) -> Bool = { _ in true },
                             run: @escaping @MainActor (RingContext) -> Void) -> RingItem {
        RingItem(id: id, title: title, symbol: symbol, rings: rings, accepts: accepts, run: run)
    }

    private static func convertChild(_ id: String, title: String, video: Bool) -> RingItem {
        item(id: "\(video ? "video" : "audio").convert.\(id)", title: title, symbol: "doc", rings: [video ? .video : .audio],
             accepts: { id != "gif" || $0.count == 1 }) { context in
            guard let format = MediaFormat(rawValue: id) else { return }
            if video {
                convertVideos(context.urls, format: format)
            } else {
                convertAudioFiles(context.urls, format: format)
            }
        }
    }

    /// These tools name themselves at the top, so the title bar doesn't say it again.
    @MainActor private static func show<V: View>(_ title: String, size: CGSize, @ViewBuilder _ view: () -> V) {
        ToolWindow.show(title, size: size, view).titleVisibility = .hidden
    }

    @MainActor private static func showCompress(_ urls: [URL], isAudio: Bool) {
        show(isAudio ? "Compress sound" : "Compress video", size: CGSize(width: 680, height: isAudio ? 340 : 370)) {
            MediaCompressView(sources: urls, isAudio: isAudio)
        }
    }

    @MainActor private static func convertVideos(_ urls: [URL], format: MediaFormat) {
        if format == .gif {
            guard let source = urls.first else { return }
            show("Make a GIF", size: CGSize(width: 760, height: 700)) {
                MediaGIFView(source: source)
            }
            return
        }
        batch(urls, title: "Converting video", noun: "converted video", plural: "converted videos") {
            try await MediaOperations.convertVideo($0, format: format, progress: $1)
        }
    }

    @MainActor private static func convertAudioFiles(_ urls: [URL], format: MediaFormat) {
        batch(urls, title: "Converting sound", noun: "converted sound", plural: "converted sounds") {
            try await MediaOperations.convertAudio($0, format: format, progress: $1)
        }
    }

    @MainActor private static func muteVideos(_ urls: [URL]) {
        batch(urls, title: "Muting video", noun: "muted video", plural: "muted videos") {
            try await MediaOperations.muteVideo($0, progress: $1)
        }
    }

    /// One bad file must not hide the results of the others.
    @MainActor static func batch(_ sources: [URL], title: String, noun: String, plural: String, save: SaveTool = { Jobs.run($0, $1) },
                                 _ work: @escaping @Sendable (URL, @escaping @Sendable (Double) -> Void) async throws -> URL) {
        save(title) { progress in
            try await Jobs.batch(sources, progress: progress, message: { $0 == 1 ? "Saved \(noun)" : "Saved \($0) \(plural)" }, work)
        }
    }
}
