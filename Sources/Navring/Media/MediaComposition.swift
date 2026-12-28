import AVFoundation
import Foundation

enum VideoCompositionBuilder {
    static func editComposition(for asset: AVAsset, sourceRange: CMTimeRange? = nil, speed: Double = 1, includeVideo: Bool = true, includeAudio: Bool = true) async throws -> AVMutableComposition {
        let tracks = try await asset.load(.tracks)
        let composition = AVMutableComposition()
        let assetDuration = try await asset.load(.duration)
        let range = sourceRange ?? CMTimeRange(start: .zero, duration: assetDuration)
        guard range.isValid, range.duration.seconds > 0 else { throw MediaError.invalidTimeRange }

        var copiedVideo: AVMutableCompositionTrack?
        var copiedAudio: AVMutableCompositionTrack?
        if includeVideo, let sourceVideo = tracks.first(where: { $0.mediaType == .video }) {
            copiedVideo = composition.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid)
            copiedVideo?.preferredTransform = (try? await sourceVideo.load(.preferredTransform)) ?? .identity
            try copiedVideo?.insertTimeRange(range, of: sourceVideo, at: .zero)
        }
        if includeAudio, let sourceAudio = tracks.first(where: { $0.mediaType == .audio }) {
            copiedAudio = composition.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid)
            try copiedAudio?.insertTimeRange(range, of: sourceAudio, at: .zero)
        }
        guard copiedVideo != nil || copiedAudio != nil else { throw MediaError.nothingToDo }

        if abs(speed - 1) > 0.001 {
            let scaled = CMTimeMultiplyByFloat64(range.duration, multiplier: 1 / speed)
            copiedVideo?.scaleTimeRange(CMTimeRange(start: .zero, duration: range.duration), toDuration: scaled)
            copiedAudio?.scaleTimeRange(CMTimeRange(start: .zero, duration: range.duration), toDuration: scaled)
            // The time stretcher drops the last tenth of a second it reads. More sound after the end gives it something else
            // to drop, so callers must stop at the real length: `range.duration / speed`.
            if let copiedAudio, let sourceAudio = tracks.first(where: { $0.mediaType == .audio }) {
                let scrap = CMTimeRange(start: range.start, duration: CMTimeMinimum(range.duration, CMTime(seconds: 0.5, preferredTimescale: 600)))
                let gapEnd = scaled + CMTime(seconds: 0.3, preferredTimescale: 600)
                try copiedAudio.insertTimeRange(scrap, of: sourceAudio, at: gapEnd)
                copiedAudio.scaleTimeRange(CMTimeRange(start: gapEnd, duration: scrap.duration), toDuration: CMTimeMultiplyByFloat64(scrap.duration, multiplier: 1 / speed))
            }
        }
        return composition
    }

    static func transformForLetterbox(naturalSize: CGSize, preferredTransform: CGAffineTransform, canvas: CGSize) -> CGAffineTransform {
        let normalized = MediaProbe.normalizedTransform(naturalSize: naturalSize, transform: preferredTransform)
        let display = MediaProbe.displaySize(naturalSize: naturalSize, transform: preferredTransform)
        guard display.width > 0, display.height > 0, canvas.width > 0, canvas.height > 0 else { return normalized }
        let scale = min(canvas.width / display.width, canvas.height / display.height)
        let scaled = CGSize(width: display.width * scale, height: display.height * scale)
        return normalized
            .concatenating(CGAffineTransform(scaleX: scale, y: scale))
            .concatenating(CGAffineTransform(translationX: (canvas.width - scaled.width) / 2, y: (canvas.height - scaled.height) / 2))
    }

    static func transformForCrop(naturalSize: CGSize, preferredTransform: CGAffineTransform, crop: CGRect) -> CGAffineTransform {
        MediaProbe.normalizedTransform(naturalSize: naturalSize, transform: preferredTransform)
            .concatenating(CGAffineTransform(translationX: -crop.minX, y: -crop.minY))
    }

    static func singleVideoComposition(composition: AVMutableComposition,
                                       naturalSize: CGSize,
                                       preferredTransform: CGAffineTransform,
                                       renderSize: CGSize,
                                       frameRate: Double,
                                       transform: CGAffineTransform? = nil) throws -> AVMutableVideoComposition {
        guard let track = composition.tracks(withMediaType: .video).first else { throw MediaError.noVideoTrack }
        let duration = composition.duration
        let instruction = AVMutableVideoCompositionInstruction()
        instruction.timeRange = CMTimeRange(start: .zero, duration: duration)
        let layer = AVMutableVideoCompositionLayerInstruction(assetTrack: track)
        layer.setTransform(transform ?? transformForLetterbox(naturalSize: naturalSize, preferredTransform: preferredTransform, canvas: renderSize), at: .zero)
        instruction.layerInstructions = [layer]

        let videoComposition = AVMutableVideoComposition()
        videoComposition.instructions = [instruction]
        videoComposition.renderSize = evenSize(renderSize)
        let fps = max(1, frameRate > 0 ? frameRate : 30)
        videoComposition.frameDuration = CMTime(seconds: 1 / fps, preferredTimescale: 60_000)
        videoComposition.renderScale = 1
        return videoComposition
    }


    static func frameRateComposition(composition: AVMutableComposition,
                                     naturalSize: CGSize,
                                     frameRate: Double) throws -> AVMutableVideoComposition {
        guard let track = composition.tracks(withMediaType: .video).first else { throw MediaError.noVideoTrack }
        let instruction = AVMutableVideoCompositionInstruction()
        instruction.timeRange = CMTimeRange(start: .zero, duration: composition.duration)
        let layer = AVMutableVideoCompositionLayerInstruction(assetTrack: track)
        layer.setTransform(.identity, at: .zero)
        instruction.layerInstructions = [layer]

        let videoComposition = AVMutableVideoComposition()
        videoComposition.instructions = [instruction]
        videoComposition.renderSize = evenSize(naturalSize)
        let fps = max(1, frameRate > 0 ? frameRate : 30)
        videoComposition.frameDuration = CMTime(seconds: 1 / fps, preferredTimescale: 60_000)
        videoComposition.renderScale = 1
        return videoComposition
    }

    static func join(urls: [URL]) async throws -> (composition: AVMutableComposition, videoComposition: AVMutableVideoComposition, renderSize: CGSize) {
        struct Part {
            let asset: AVURLAsset
            let videoTrack: AVAssetTrack?
            let audioTrack: AVAssetTrack?
            let duration: CMTime
            let naturalSize: CGSize
            let preferredTransform: CGAffineTransform
            let frameRate: Double
        }

        var parts: [Part] = []
        var maxFrameRate: Double = 30
        var canvas = CGSize.zero
        for url in urls {
            let asset = AVURLAsset(url: url)
            let tracks = try await asset.load(.tracks)
            guard let video = tracks.first(where: { $0.mediaType == .video }) else { throw MediaError.noVideoTrack }
            let assetDuration = try await asset.load(.duration)
            let natural = (try? await video.load(.naturalSize)) ?? .zero
            let preferred = (try? await video.load(.preferredTransform)) ?? .identity
            let display = MediaProbe.displaySize(naturalSize: natural, transform: preferred)
            canvas.width = max(canvas.width, display.width)
            canvas.height = max(canvas.height, display.height)
            let fps = Double((try? await video.load(.nominalFrameRate)) ?? 0)
            maxFrameRate = max(maxFrameRate, fps > 0 ? fps : 30)
            parts.append(Part(asset: asset, videoTrack: video, audioTrack: tracks.first(where: { $0.mediaType == .audio }), duration: assetDuration, naturalSize: natural, preferredTransform: preferred, frameRate: fps))
        }
        guard parts.count > 1 else { throw MediaError.unsupported("Choose at least two videos to join.") }
        canvas = evenSize(canvas)

        let composition = AVMutableComposition()
        guard let joinedVideo = composition.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid) else {
            throw MediaError.unsupported("Could not build the joined video.")
        }
        let joinedAudio = composition.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid)

        var cursor = CMTime.zero
        var instructions: [AVMutableVideoCompositionInstruction] = []
        for part in parts {
            guard let sourceVideo = part.videoTrack else { continue }
            let range = CMTimeRange(start: .zero, duration: part.duration)
            try joinedVideo.insertTimeRange(range, of: sourceVideo, at: cursor)
            if let sourceAudio = part.audioTrack {
                try joinedAudio?.insertTimeRange(range, of: sourceAudio, at: cursor)
            }

            let instruction = AVMutableVideoCompositionInstruction()
            instruction.timeRange = CMTimeRange(start: cursor, duration: part.duration)
            let layer = AVMutableVideoCompositionLayerInstruction(assetTrack: joinedVideo)
            let transform = transformForLetterbox(naturalSize: part.naturalSize, preferredTransform: part.preferredTransform, canvas: canvas)
            layer.setTransform(transform, at: cursor)
            instruction.layerInstructions = [layer]
            instructions.append(instruction)
            cursor = cursor + part.duration
        }

        if let joinedAudio, joinedAudio.segments.isEmpty { composition.removeTrack(joinedAudio) }

        let videoComposition = AVMutableVideoComposition()
        videoComposition.instructions = instructions
        videoComposition.renderSize = canvas
        videoComposition.frameDuration = CMTime(seconds: 1 / maxFrameRate, preferredTimescale: 60_000)
        videoComposition.renderScale = 1
        return (composition, videoComposition, canvas)
    }
}
