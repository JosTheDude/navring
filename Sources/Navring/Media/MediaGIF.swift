import AVFoundation
import CoreImage
import Foundation
import ImageIO
import UniformTypeIdentifiers

enum GIFMaker {
    static func make(input: URL,
                     output: URL,
                     timeRange: ClosedRange<Double>?,
                     maxDimension: Int,
                     framesPerSecond: Int,
                     loopsForever: Bool,
                     progress: @escaping @Sendable (Double) -> Void) async throws {
        let probe = try await MediaProbe.load(input)
        guard probe.hasVideo else { throw MediaError.noVideoTrack }
        let fullRange = 0...probe.duration
        let range = timeRange ?? fullRange
        guard range.lowerBound >= 0, range.upperBound > range.lowerBound, range.upperBound <= probe.duration + 0.05 else {
            throw MediaError.invalidTimeRange
        }
        let fps = min(30, max(1, framesPerSecond))
        let asset = AVURLAsset(url: input)
        let cmRange = CMTimeRange(start: CMTime(seconds: range.lowerBound, preferredTimescale: 600), duration: CMTime(seconds: range.upperBound - range.lowerBound, preferredTimescale: 600))
        let composition = try await VideoCompositionBuilder.editComposition(for: asset, sourceRange: cmRange, includeAudio: false)
        let display = probe.displaySize
        let longest = max(display.width, display.height)
        let scale = min(1, CGFloat(maxDimension) / max(1, longest))
        let renderSize = evenSize(CGSize(width: display.width * scale, height: display.height * scale), minimum: 2)
        let videoComposition = try VideoCompositionBuilder.singleVideoComposition(composition: composition,
                                                                                  naturalSize: probe.naturalSize,
                                                                                  preferredTransform: probe.preferredTransform,
                                                                                  renderSize: renderSize,
                                                                                  frameRate: Double(fps))

        guard let videoTrack = composition.tracks(withMediaType: .video).first else { throw MediaError.noVideoTrack }
        let reader = try AVAssetReader(asset: composition)
        let outputSettings: [String: Any] = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA]
        let readerOutput = AVAssetReaderVideoCompositionOutput(videoTracks: [videoTrack], videoSettings: outputSettings)
        readerOutput.videoComposition = videoComposition
        readerOutput.alwaysCopiesSampleData = false
        guard reader.canAdd(readerOutput) else { throw MediaError.unsupported("Could not decode the video for GIF conversion.") }
        reader.add(readerOutput)

        try? FileManager.default.removeItem(at: output)
        let frameCount = max(1, Int((range.upperBound - range.lowerBound) * Double(fps)))
        guard let destination = CGImageDestinationCreateWithURL(output as CFURL, UTType.gif.identifier as CFString, frameCount, nil) else {
            throw MediaError.unsupported("Could not create the GIF file.")
        }
        if loopsForever {
            CGImageDestinationSetProperties(destination, [
                kCGImagePropertyGIFDictionary as String: [kCGImagePropertyGIFLoopCount as String: 0],
            ] as CFDictionary)
        }
        let frameProperties = [
            kCGImagePropertyGIFDictionary as String: [
                kCGImagePropertyGIFDelayTime as String: 1 / Double(fps),
                kCGImagePropertyGIFUnclampedDelayTime as String: 1 / Double(fps),
            ],
        ] as CFDictionary

        guard reader.startReading() else { throw reader.error ?? MediaError.unsupported("Could not read the video for GIF conversion.") }
        let context = CIContext()
        var written = 0
        defer { reader.cancelReading() }
        do {
            while let sample = readerOutput.copyNextSampleBuffer() {
                try checkedCancellation()
                try autoreleasepool {
                    guard let pixelBuffer = CMSampleBufferGetImageBuffer(sample) else { return }
                    let image = CIImage(cvPixelBuffer: pixelBuffer)
                    guard let cgImage = context.createCGImage(image, from: image.extent) else {
                        throw MediaError.unsupported("Could not render a GIF frame.")
                    }
                    CGImageDestinationAddImage(destination, cgImage, frameProperties)
                    written += 1
                    progress(min(0.999, Double(written) / Double(frameCount)))
                }
            }
            if reader.status == .failed { throw reader.error ?? MediaError.unsupported("Could not decode the video for GIF conversion.") }
            guard written > 0, CGImageDestinationFinalize(destination) else {
                throw MediaError.unsupported("The GIF could not be written.")
            }
            progress(1)
        } catch {
            try? FileManager.default.removeItem(at: output)
            throw error
        }
    }
}

enum StillFrames {
    static func extract(input: URL,
                        folder: URL,
                        count: Int,
                        format: StillImageFormat,
                        progress: @escaping @Sendable (Double) -> Void) async throws -> [URL] {
        let probe = try await MediaProbe.load(input)
        guard probe.hasVideo else { throw MediaError.noVideoTrack }
        let count = min(100, max(1, count))
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let asset = AVURLAsset(url: input)
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.requestedTimeToleranceAfter = .zero
        // Sound can run longer than the picture, or start before it, so frames come from the picture's own range.
        guard let track = try await asset.loadTracks(withMediaType: .video).first else { throw MediaError.noVideoTrack }
        guard let range = try await track.load(.segments).first(where: { !$0.isEmpty })?.timeMapping.target else { throw MediaError.noVideoTrack }

        var urls: [URL] = []
        let utType: UTType = format == .png ? .png : .jpeg
        let ext = format.ext
        do {
            for index in 0..<count {
                try checkedCancellation()
                let fraction = count == 1 ? 0.5 : Double(index) / Double(count - 1)
                let seconds = range.start.seconds + min(max(0.01, range.duration.seconds * fraction), max(0, range.duration.seconds - 0.01))
                let time = CMTime(seconds: seconds, preferredTimescale: 60_000)
                generator.requestedTimeToleranceBefore = .zero
                let image: CGImage
                if let exact = try? generator.copyCGImage(at: time, actualTime: nil) {
                    image = exact
                } else {
                    generator.requestedTimeToleranceBefore = .positiveInfinity
                    image = try generator.copyCGImage(at: time, actualTime: nil)
                }
                let url = folder.appendingPathComponent(String(format: "frame %02d.%@", index + 1, ext))
                guard let destination = CGImageDestinationCreateWithURL(url as CFURL, utType.identifier as CFString, 1, nil) else {
                    throw MediaError.unsupported("Could not write a frame.")
                }
                CGImageDestinationAddImage(destination, image, nil)
                guard CGImageDestinationFinalize(destination) else { throw MediaError.unsupported("Could not write a frame.") }
                urls.append(url)
                progress(Double(index + 1) / Double(count))
            }
            return urls
        } catch {
            for url in urls { try? FileManager.default.removeItem(at: url) }
            try? FileManager.default.removeItem(at: folder)
            throw error
        }
    }
}
