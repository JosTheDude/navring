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
        // ImageIO refuses to finish a file that gets more frames than announced, but accepts fewer
        let length = range.upperBound - range.lowerBound
        let times = frameTimes(duration: length, framesPerSecond: fps)
        let frameCount = times.count
        guard let destination = CGImageDestinationCreateWithURL(output as CFURL, UTType.gif.identifier as CFString, frameCount, nil) else {
            throw MediaError.unsupported("Could not create the GIF file.")
        }
        if loopsForever {
            CGImageDestinationSetProperties(destination, [
                kCGImagePropertyGIFDictionary as String: [kCGImagePropertyGIFLoopCount as String: 0],
            ] as CFDictionary)
        }
        guard reader.startReading() else { throw reader.error ?? MediaError.unsupported("Could not read the video for GIF conversion.") }
        let context = CIContext()
        var written = 0
        defer { reader.cancelReading() }
        // A frame is written once it is known how long it stays: until the next one, or until the end
        var waiting: CGImage?
        func write(_ image: CGImage, until end: Double) {
            let delay = max(0.02, end - times[written])
            CGImageDestinationAddImage(destination, image, [
                kCGImagePropertyGIFDictionary as String: [
                    kCGImagePropertyGIFDelayTime as String: delay,
                    kCGImagePropertyGIFUnclampedDelayTime as String: delay,
                ],
            ] as CFDictionary)
            written += 1
            progress(min(0.999, Double(written) / Double(frameCount)))
        }
        do {
            // The reader rounds the range up to whole frames, so whatever comes after the last one is left out
            while written + (waiting == nil ? 0 : 1) < frameCount, let sample = readerOutput.copyNextSampleBuffer() {
                try checkedCancellation()
                try autoreleasepool {
                    guard let pixelBuffer = CMSampleBufferGetImageBuffer(sample) else { return }
                    let image = CIImage(cvPixelBuffer: pixelBuffer)
                    guard let cgImage = context.createCGImage(image, from: image.extent) else {
                        throw MediaError.unsupported("Could not render a GIF frame.")
                    }
                    if let waiting { write(waiting, until: times[written + 1]) }
                    waiting = cgImage
                }
            }
            if reader.status == .failed { throw reader.error ?? MediaError.unsupported("Could not decode the video for GIF conversion.") }
            if let waiting { write(waiting, until: roundedTime(length)) }
            guard written > 0, CGImageDestinationFinalize(destination) else {
                throw MediaError.unsupported("The GIF could not be written.")
            }
            progress(1)
        } catch {
            try? FileManager.default.removeItem(at: output)
            throw error
        }
    }

    /// GIF stores whole hundredths per frame, so round positions on the timeline instead of rounding every frame the same way.
    private static func roundedTime(_ seconds: Double) -> Double { (seconds * 100).rounded() / 100 }

    /// When each frame starts. A last frame too short to be shown is left out, and the one before it stays until the end.
    static func frameTimes(duration: Double, framesPerSecond: Int) -> [Double] {
        let all = (0...Int(duration * Double(framesPerSecond))).map { roundedTime(Double($0) / Double(framesPerSecond)) }
        return all.enumerated().filter { $0.offset == 0 || roundedTime(duration) - $0.element > 0.015 }.map(\.element)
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
