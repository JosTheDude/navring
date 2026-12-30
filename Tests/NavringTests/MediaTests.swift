import AVFoundation
import AppKit
import CoreMedia
import Foundation
import ImageIO
import Testing
@testable import Navring

private struct WriterBox<T>: @unchecked Sendable {
    let value: T
}

private final class ProgressFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var seen = false

    func mark() {
        lock.lock()
        seen = true
        lock.unlock()
    }

    func read() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return seen
    }
}

@Suite(.serialized) struct MediaTests {
    @Test func probeReadsOrientationTracksAndDuration() async throws {
        let folder = try makeFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let video = folder.appendingPathComponent("rotated.mov")
        try await MediaFixture.video(at: video, size: CGSize(width: 320, height: 240), duration: 1, rotated: true, sound: true)

        let probe = try await MediaProbe.load(video)
        #expect(abs(probe.duration - 1) < 0.2)
        #expect(probe.hasVideo)
        #expect(probe.hasAudio)
        #expect(abs(probe.displaySize.width - 240) < 2)
        #expect(abs(probe.displaySize.height - 320) < 2)
    }

    @Test func convertKeepsRotationAndSound() async throws {
        let folder = try makeFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let source = folder.appendingPathComponent("turned.mov")
        try await MediaFixture.video(at: source, size: CGSize(width: 320, height: 240), duration: 1, rotated: true, sound: true)
        let output = try await MediaOperations.convertVideo(source, format: .mp4, progress: { _ in })
        defer { try? FileManager.default.removeItem(at: output) }

        let probe = try await MediaProbe.load(output)
        #expect(output.pathExtension == "mp4")
        #expect(probe.hasVideo)
        #expect(probe.hasAudio)
        #expect(abs(probe.duration - 1) < 0.25)
        #expect(abs(probe.displaySize.width - 240) < 2)
        #expect(abs(probe.displaySize.height - 320) < 2)
    }

    @Test func muteLeavesNoAudioTrack() async throws {
        let folder = try makeFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let source = folder.appendingPathComponent("sound.mov")
        try await MediaFixture.video(at: source, size: CGSize(width: 320, height: 240), duration: 1, sound: true)
        let output = try await MediaOperations.muteVideo(source, progress: { _ in })
        defer { try? FileManager.default.removeItem(at: output) }
        let probe = try await MediaProbe.load(output)
        #expect(probe.hasVideo)
        #expect(!probe.hasAudio)
        #expect(abs(probe.duration - 1) < 0.25)
    }

    @Test func trimProducesRequestedRange() async throws {
        let folder = try makeFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let source = folder.appendingPathComponent("trim.mov")
        try await MediaFixture.video(at: source, size: CGSize(width: 320, height: 240), duration: 2, sound: true)
        let output = try await MediaOperations.trimVideo(source, range: 0.4...1.3, progress: { _ in })
        defer { try? FileManager.default.removeItem(at: output) }
        let probe = try await MediaProbe.load(output)
        #expect(abs(probe.duration - 0.9) < 0.25)
        #expect(probe.hasVideo)
    }

    @Test func splitWritesAllPartsAtomically() async throws {
        let folder = try makeFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let source = folder.appendingPathComponent("split.mov")
        try await MediaFixture.video(at: source, size: CGSize(width: 320, height: 240), duration: 1.8, sound: true)
        let outputs = try await MediaOperations.splitVideo(source, cuts: [0.7, 1.2], progress: { _ in })
        #expect(outputs.count == 3)
        for output in outputs {
            let probe = try await MediaProbe.load(output)
            #expect(probe.duration > 0.2)
            #expect(probe.hasVideo)
        }
    }

    @Test func compressionFitVerifiesByteLimit() async throws {
        let folder = try makeFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let source = folder.appendingPathComponent("large.mov")
        try await MediaFixture.video(at: source, size: CGSize(width: 640, height: 360), duration: 2, sound: true, noise: true)
        let target = 260_000
        let output = try await MediaOperations.compressVideo(source, options: VideoCompressOptions(preset: .fit, targetBytes: target, maxLongSide: 320), progress: { _ in })
        defer { try? FileManager.default.removeItem(at: output) }
        let bytes = try #require(try output.resourceValues(forKeys: [.fileSizeKey]).fileSize)
        #expect(bytes <= target)
        let probe = try await MediaProbe.load(output)
        #expect(probe.hasVideo)
        #expect(abs(probe.duration - 2) < 0.35)
        #expect(max(probe.displaySize.width, probe.displaySize.height) <= 322)
    }

    @Test func joinLetterboxesMixedSizes() async throws {
        let folder = try makeFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let first = folder.appendingPathComponent("wide.mov")
        let second = folder.appendingPathComponent("portrait.mov")
        try await MediaFixture.video(at: first, size: CGSize(width: 320, height: 240), duration: 0.8, sound: true)
        try await MediaFixture.video(at: second, size: CGSize(width: 320, height: 240), duration: 0.7, rotated: true, sound: true)
        let output = try await MediaOperations.joinVideos([first, second], progress: { _ in })
        defer { try? FileManager.default.removeItem(at: output) }
        let probe = try await MediaProbe.load(output)
        #expect(abs(probe.duration - 1.5) < 0.45)
        #expect(probe.hasVideo)
        #expect(probe.hasAudio)
        #expect(probe.displaySize.width >= 320)
        #expect(probe.displaySize.height >= 320)

        let landscapeFrame = try frameImage(at: 0.2, in: output)
        let portraitFrame = try frameImage(at: 1.0, in: output)
        let landscapeRows = rowBrightness(landscapeFrame)
        let portraitColumns = columnBrightness(portraitFrame)
        let landscapeMiddle = landscapeRows[landscapeRows.count / 2]
        let portraitMiddle = portraitColumns[portraitColumns.count / 2]
        #expect(landscapeRows[8] < min(30, landscapeMiddle * 0.45))
        #expect(landscapeRows[landscapeRows.count - 9] < min(30, landscapeMiddle * 0.45))
        #expect(portraitColumns[8] < min(30, portraitMiddle * 0.45))
        #expect(portraitColumns[portraitColumns.count - 9] < min(30, portraitMiddle * 0.45))
        let contentRows = Double(landscapeRows.filter { $0 > 24 }.count) / Double(landscapeRows.count)
        let contentColumns = Double(portraitColumns.filter { $0 > 24 }.count) / Double(portraitColumns.count)
        #expect(contentRows > 0.62 && contentRows < 0.88)
        #expect(contentColumns > 0.62 && contentColumns < 0.88)
    }



    @Test func joinHandlesMixedSoundPresence() async throws {
        let folder = try makeFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let silent = folder.appendingPathComponent("silent.mov")
        let sounding = folder.appendingPathComponent("sounding.mov")
        try await MediaFixture.video(at: silent, size: CGSize(width: 320, height: 240), duration: 0.5, sound: false)
        try await MediaFixture.video(at: sounding, size: CGSize(width: 320, height: 240), duration: 0.5, sound: true)
        let output = try await MediaOperations.joinVideos([silent, sounding], progress: { _ in })
        defer { try? FileManager.default.removeItem(at: output) }
        let probe = try await MediaProbe.load(output)
        #expect(probe.hasVideo)
        #expect(probe.hasAudio)
        #expect(abs(probe.duration - 1) < 0.35)
    }

    @Test func soundlessRotatedCompressionKeepsOrientationAndFrameRate() async throws {
        let folder = try makeFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let source = folder.appendingPathComponent("silent-rotated.mov")
        try await MediaFixture.video(at: source, size: CGSize(width: 320, height: 240), duration: 1, fps: 24, rotated: true, sound: false, quadrants: true)
        let output = try await MediaOperations.compressVideo(source, options: VideoCompressOptions(preset: .balanced, maxLongSide: 160), progress: { _ in })
        defer { try? FileManager.default.removeItem(at: output) }
        let probe = try await MediaProbe.load(output)
        #expect(probe.hasVideo)
        #expect(!probe.hasAudio)
        #expect(abs(probe.displaySize.width - 120) <= 4)
        #expect(abs(probe.displaySize.height - 160) <= 4)
        let orientedFrame = try frameImage(at: 0.1, in: output)
        #expect(isMostlyRed(pixelColor(orientedFrame, x: 107, y: 12)))
        #expect(abs(probe.frameRate - 24) < 1.5)
    }

    @Test func speedChangesDuration() async throws {
        let folder = try makeFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let source = folder.appendingPathComponent("speed.mov")
        try await MediaFixture.video(at: source, size: CGSize(width: 320, height: 240), duration: 1.2, rotated: true, sound: true, quadrants: true)
        let output = try await MediaOperations.speedVideo(source, speed: 2, progress: { _ in })
        defer { try? FileManager.default.removeItem(at: output) }
        let probe = try await MediaProbe.load(output)
        #expect(abs(probe.duration - 0.6) < 0.25)
        #expect(probe.hasAudio)
        #expect(abs(probe.frameRate - 24) < 1.5)
        #expect(abs(probe.displaySize.width - 240) <= 4)
        #expect(abs(probe.displaySize.height - 320) <= 4)
        let soundCheck = folder.appendingPathComponent("speed-check.wav")
        try await AudioExtractor.extract(asset: AVURLAsset(url: output), output: soundCheck, format: .wav, progress: { _ in })
        let frequency = try zeroCrossingFrequency(soundCheck)
        #expect(abs(frequency - 440) < 45)

        let slower = try await MediaOperations.speedVideo(source, speed: 0.5, progress: { _ in })
        defer { try? FileManager.default.removeItem(at: slower) }
        let slowProbe = try await MediaProbe.load(slower)
        #expect(abs(slowProbe.duration - 2.4) < 0.35)
        #expect(abs(slowProbe.frameRate - 24) < 1.5)
    }

    @Test func cropUsesDisplayCoordinates() async throws {
        let folder = try makeFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let source = folder.appendingPathComponent("crop.mov")
        try await MediaFixture.video(at: source, size: CGSize(width: 320, height: 240), duration: 0.8, rotated: true)
        let crop = CGRect(x: 20, y: 30, width: 160, height: 180)
        let output = try await MediaOperations.cropVideo(source, crop: crop, progress: { _ in })
        defer { try? FileManager.default.removeItem(at: output) }
        let probe = try await MediaProbe.load(output)
        #expect(abs(probe.displaySize.width - 160) <= 2)
        #expect(abs(probe.displaySize.height - 180) <= 2)
    }


    @Test func cropSamplesTopLeftDisplayCoordinates() async throws {
        let folder = try makeFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let source = folder.appendingPathComponent("quadrants.mov")
        try await MediaFixture.video(at: source, size: CGSize(width: 320, height: 240), duration: 0.6, sound: false, quadrants: true)

        let landscapeOutput = try await MediaOperations.cropVideo(source, crop: CGRect(x: 0, y: 0, width: 100, height: 100), progress: { _ in })
        defer { try? FileManager.default.removeItem(at: landscapeOutput) }
        let landscapeFrame = try frameImage(at: 0.1, in: landscapeOutput)
        #expect(isMostlyRed(pixelColor(landscapeFrame, x: 25, y: 25)))

        let rotated = folder.appendingPathComponent("rotated-quadrants.mov")
        try await MediaFixture.video(at: rotated, size: CGSize(width: 320, height: 240), duration: 0.6, rotated: true, sound: false, quadrants: true)
        let rotatedOutput = try await MediaOperations.cropVideo(rotated, crop: CGRect(x: 140, y: 0, width: 100, height: 100), progress: { _ in })
        defer { try? FileManager.default.removeItem(at: rotatedOutput) }
        let rotatedFrame = try frameImage(at: 0.1, in: rotatedOutput)
        #expect(isMostlyRed(pixelColor(rotatedFrame, x: 25, y: 25)))
    }

    @Test func gifHasExpectedFramesDelaysAndLooping() async throws {
        let folder = try makeFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let source = folder.appendingPathComponent("gif.mov")
        try await MediaFixture.video(at: source, size: CGSize(width: 240, height: 180), duration: 1, sound: false)
        let output = try await MediaOperations.convertVideo(source, format: .gif, gifOptions: GIFOptions(maxDimension: 120, framesPerSecond: 8), progress: { _ in })
        defer { try? FileManager.default.removeItem(at: output) }
        let data = try Data(contentsOf: output)
        #expect(data.starts(with: [0x47, 0x49, 0x46]))
        guard let imageSource = CGImageSourceCreateWithData(data as CFData, nil) else {
            Issue.record("GIF did not parse")
            return
        }
        let count = CGImageSourceGetCount(imageSource)
        #expect(count >= 6 && count <= 10)
        guard let properties = CGImageSourceCopyProperties(imageSource, nil) as? [String: Any],
              let gif = properties[kCGImagePropertyGIFDictionary as String] as? [String: Any] else {
            Issue.record("GIF properties missing")
            return
        }
        #expect((gif[kCGImagePropertyGIFLoopCount as String] as? Int) == 0)
        guard let frame = CGImageSourceCopyPropertiesAtIndex(imageSource, 0, nil) as? [String: Any],
              let frameGIF = frame[kCGImagePropertyGIFDictionary as String] as? [String: Any] else {
            Issue.record("GIF frame properties missing")
            return
        }
        let delay = (frameGIF[kCGImagePropertyGIFDelayTime as String] as? Double) ?? 0
        #expect(abs(delay - 0.125) < 0.02)

        let onceOutput = try await MediaOperations.convertVideo(source, format: .gif, gifOptions: GIFOptions(maxDimension: 120, framesPerSecond: 8, loopsForever: false), progress: { _ in })
        defer { try? FileManager.default.removeItem(at: onceOutput) }
        let onceData = try Data(contentsOf: onceOutput)
        guard CGImageSourceCreateWithData(onceData as CFData, nil) != nil else {
            Issue.record("Non-looping GIF did not parse")
            return
        }
        #expect(onceData.range(of: Data("NETSCAPE2.0".utf8)) == nil)
    }

    @Test func audioConvertTrimAndCompress() async throws {
        let folder = try makeFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let source = folder.appendingPathComponent("tone.wav")
        try MediaFixture.sineWave(at: source, duration: 1.5)

        let flac = try await MediaOperations.convertAudio(source, format: .flac, progress: { _ in })
        defer { try? FileManager.default.removeItem(at: flac) }
        let flacProbe = try await MediaProbe.load(flac)
        #expect(flacProbe.hasAudio)
        #expect(abs(flacProbe.duration - 1.5) < 0.15)
        #expect(abs(try zeroCrossingFrequency(flac) - 440) < 45)

        let aiff = try await MediaOperations.convertAudio(source, format: .aiff, progress: { _ in })
        defer { try? FileManager.default.removeItem(at: aiff) }
        #expect((try await MediaProbe.load(aiff)).hasAudio)
        #expect(abs(try zeroCrossingFrequency(aiff) - 440) < 45)

        let trimmed = try await MediaOperations.trimAudio(source, range: 0.25...1.0, progress: { _ in })
        defer { try? FileManager.default.removeItem(at: trimmed) }
        let trimProbe = try await MediaProbe.load(trimmed)
        #expect(abs(trimProbe.duration - 0.75) < 0.12)

        let compressed = try await MediaOperations.compressAudio(source, options: AudioCompressOptions(preset: .balanced), progress: { _ in })
        defer { try? FileManager.default.removeItem(at: compressed) }
        let compressedBytes = try #require(try compressed.resourceValues(forKeys: [.fileSizeKey]).fileSize)
        let sourceBytes = try #require(try source.resourceValues(forKeys: [.fileSizeKey]).fileSize)
        #expect(compressedBytes < sourceBytes)
        #expect(abs(try zeroCrossingFrequency(compressed) - 440) < 45)

        let fit = try await MediaOperations.compressAudio(source, options: AudioCompressOptions(preset: .fit, targetBytes: 24_000), progress: { _ in })
        defer { try? FileManager.default.removeItem(at: fit) }
        let fitBytes = try #require(try fit.resourceValues(forKeys: [.fileSizeKey]).fileSize)
        #expect(fitBytes <= 24_000)
    }

    @Test func audioSplitJoinAndSpeed() async throws {
        let folder = try makeFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let source = folder.appendingPathComponent("tone.wav")
        try MediaFixture.sineWave(at: source, duration: 1.2)
        let parts = try await MediaOperations.splitAudio(source, cuts: [0.5, 0.9], progress: { _ in })
        #expect(parts.count == 3)
        for part in parts { #expect((try await MediaProbe.load(part)).duration > 0.1) }

        let joined = try await MediaOperations.joinAudio([parts[0], parts[1]], progress: { _ in })
        defer { try? FileManager.default.removeItem(at: joined) }
        let joinedProbe = try await MediaProbe.load(joined)
        #expect(abs(joinedProbe.duration - 0.9) < 0.25)

        let faster = try await MediaOperations.speedAudio(source, speed: 2, progress: { _ in })
        defer { try? FileManager.default.removeItem(at: faster) }
        let speedProbe = try await MediaProbe.load(faster)
        #expect(abs(speedProbe.duration - 0.6) < 0.2)
        let frequency = try zeroCrossingFrequency(faster)
        #expect(abs(frequency - 440) < 45)

        let slower = try await MediaOperations.speedAudio(source, speed: 0.5, progress: { _ in })
        defer { try? FileManager.default.removeItem(at: slower) }
        let slowProbe = try await MediaProbe.load(slower)
        #expect(abs(slowProbe.duration - 2.4) < 0.35)
        let slowFrequency = try zeroCrossingFrequency(slower)
        #expect(abs(slowFrequency - 440) < 45)
    }


    @Test func videoSoundExtractionAndStillFrames() async throws {
        let folder = try makeFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let source = folder.appendingPathComponent("extract.mov")
        try await MediaFixture.video(at: source, size: CGSize(width: 320, height: 240), duration: 1, sound: true)

        let sound = try await MediaOperations.convertVideo(source, format: .m4a, progress: { _ in })
        defer { try? FileManager.default.removeItem(at: sound) }
        let soundProbe = try await MediaProbe.load(sound)
        #expect(soundProbe.hasAudio)
        #expect(!soundProbe.hasVideo)
        #expect(abs(soundProbe.duration - 1) < 0.2)

        let frames = try await MediaOperations.extractFrames(source, count: 3, format: .png, progress: { _ in })
        #expect(frames.count == 3)
        for frame in frames {
            #expect(frame.pathExtension == "png")
            let data = try Data(contentsOf: frame)
            guard let imageSource = CGImageSourceCreateWithData(data as CFData, nil) else {
                Issue.record("Frame did not parse")
                continue
            }
            #expect(CGImageSourceGetCount(imageSource) == 1)
        }
        if let first = frames.first { try? FileManager.default.removeItem(at: first.deletingLastPathComponent()) }
    }

    @Test func impossibleFitFailsBeforeWriting() async throws {
        let folder = try makeFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let source = folder.appendingPathComponent("impossible.mov")
        try await MediaFixture.video(at: source, size: CGSize(width: 640, height: 360), duration: 2, sound: true)
        do {
            _ = try await MediaOperations.compressVideo(source, options: VideoCompressOptions(preset: .fit, targetBytes: 1_000), progress: { _ in })
            Issue.record("Impossible fit unexpectedly succeeded")
        } catch {
            #expect(error.localizedDescription.contains("watchable") || error.localizedDescription.contains("target"))
        }
        let names = try FileManager.default.contentsOfDirectory(atPath: folder.path)
        #expect(!names.contains { $0.contains("compressed") })
    }

    @MainActor @Test func mediaItemsExposeSpecIDs() {
        func flatten(_ items: [RingItem]) -> [RingItem] { items + items.flatMap { flatten($0.children) } }
        let ids = Set(flatten(MediaModule.items).map(\.id))
        let required: Set<String> = [
            "video.convert", "video.convert.mp4", "video.convert.mov", "video.convert.gif", "video.convert.m4a", "video.convert.wav",
            "video.compress", "video.trim", "video.split", "video.join", "video.speed", "video.crop", "video.frames", "video.mute",
            "audio.convert", "audio.convert.m4a", "audio.convert.wav", "audio.convert.aiff", "audio.convert.flac",
            "audio.compress", "audio.trim", "audio.split", "audio.join", "audio.speed",
        ]
        #expect(required.isSubset(of: ids))
        #expect(!MediaModule.snapshots.isEmpty)
    }

    @Test func cancellationLeavesNoOutput() async throws {
        let folder = try makeFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let source = folder.appendingPathComponent("cancel.mov")
        try await MediaFixture.video(at: source, size: CGSize(width: 640, height: 360), duration: 2, sound: true, noise: true)
        let before = try FileManager.default.contentsOfDirectory(atPath: folder.path).count
        let task = Task {
            try await MediaOperations.compressVideo(source, options: VideoCompressOptions(preset: .balanced, maxLongSide: 640), progress: { _ in })
        }
        try await Task.sleep(nanoseconds: 30_000_000)
        task.cancel()
        _ = try? await task.value
        try await Task.sleep(nanoseconds: 150_000_000)
        let names = try FileManager.default.contentsOfDirectory(atPath: folder.path)
        #expect(names.count == before)
        #expect(!names.contains { $0.contains("compressed") })
    }

    @Test func compressTargetSizeRejectsValuesThatCannotBeBytes() {
        #expect(MediaCompressView.targetBytes(forMB: .infinity) == nil)
        #expect(MediaCompressView.targetBytes(forMB: -.infinity) == nil)
        #expect(MediaCompressView.targetBytes(forMB: .nan) == nil)
        #expect(MediaCompressView.targetBytes(forMB: 1e20) == nil)
        #expect(MediaCompressView.targetBytes(forMB: 0) == nil)
        #expect(MediaCompressView.targetBytes(forMB: -1) == nil)
        #expect(MediaCompressView.targetBytes(forMB: 0.0000005) == nil)
        #expect(MediaCompressView.targetBytes(forMB: 1.5) == 1_500_000)
    }

    @Test(.timeLimit(.minutes(1))) func failedProducerStopsSiblingAndWriter() async throws {
        let folder = try makeFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let output = folder.appendingPathComponent("producer.mov")
        let writer = try AVAssetWriter(outputURL: output, fileType: .mov)
        let started = ContinuousClock.now
        let input = AVAssetWriterInput(mediaType: .audio, outputSettings: [
            AVFormatIDKey: kAudioFormatMPEG4AAC,
            AVSampleRateKey: 44_100,
            AVNumberOfChannelsKey: 1,
            AVEncoderBitRateKey: 64_000,
        ])
        input.expectsMediaDataInRealTime = false
        writer.add(input)
        #expect(writer.startWriting())
        writer.startSession(atSourceTime: .zero)

        do {
            try await VideoTranscoder.runTogether([
                {
                    while true {
                        try await input.waitUntilReady(writer)
                        try await Task.sleep(nanoseconds: 1_000_000)
                    }
                },
                {
                    try await Task.sleep(nanoseconds: 30_000_000)
                    throw MediaError.unsupported("The test producer failed.")
                },
            ])
            Issue.record("The failed producer was not reported")
        } catch {
            #expect(error.localizedDescription == "The test producer failed.")
        }
        writer.cancelWriting()
        #expect(ContinuousClock.now - started < .seconds(5))
    }

    @Test(.timeLimit(.minutes(1))) func cancellingTranscodeMidwayLeavesNoOutput() async throws {
        let folder = try makeFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let source = folder.appendingPathComponent("cancel-direct.mov")
        try await MediaFixture.video(at: source, size: CGSize(width: 640, height: 360), duration: 2, sound: true, noise: true)
        let output = folder.appendingPathComponent("partial.mp4")
        let started = ContinuousClock.now
        let flag = ProgressFlag()
        let task = Task {
            try await VideoTranscoder.transcode(asset: AVURLAsset(url: source),
                                                to: output,
                                                fileType: .mp4,
                                                options: VideoTranscodeOptions(videoBitrate: 2_000_000),
                                                progress: { _ in flag.mark() })
        }
        for _ in 0..<200 where !flag.read() {
            try await Task.sleep(nanoseconds: 10_000_000)
        }
        #expect(flag.read())
        task.cancel()
        do {
            try await task.value
            Issue.record("Cancellation unexpectedly succeeded")
        } catch {
            #expect(error is CancellationError)
        }
        #expect(!FileManager.default.fileExists(atPath: output.path))
        #expect(ContinuousClock.now - started < .seconds(5))
    }

    @Test func splitRangesCoverEveryMomentExactlyOnce() {
        let close = MediaOperations.splitRanges(duration: 2, cuts: [0.5, 0.52])
        #expect(close.count == 2)
        #expect(abs(close.reduce(0) { $0 + ($1.upperBound - $1.lowerBound) } - 2) < 0.000001)
        #expect(close[0].lowerBound == 0)
        #expect(close[0].upperBound == close[1].lowerBound)
        #expect(close[1].upperBound == 2)

        let edge = MediaOperations.splitRanges(duration: 2, cuts: [0.05])
        #expect(edge.count == 2)
        #expect(abs(edge[0].upperBound - 0.05) < 0.000001)
        #expect(abs(edge.reduce(0) { $0 + ($1.upperBound - $1.lowerBound) } - 2) < 0.000001)
    }

    @Test func splitAudioKeepsTotalDurationForCloseCuts() async throws {
        let folder = try makeFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let source = folder.appendingPathComponent("close-cuts.wav")
        try MediaFixture.sineWave(at: source, duration: 2)
        let outputs = try await MediaOperations.splitAudio(source, cuts: [0.5, 0.52], progress: { _ in })
        #expect(outputs.count == 2)
        var total = 0.0
        for output in outputs { total += try await MediaProbe.load(output).duration }
        #expect(abs(total - 2) < 0.03)

        let edgeOutputs = try await MediaOperations.splitAudio(source, cuts: [0.05], progress: { _ in })
        #expect(edgeOutputs.count == 2)
        var edgeTotal = 0.0
        for output in edgeOutputs { edgeTotal += try await MediaProbe.load(output).duration }
        #expect(abs(edgeTotal - 2) < 0.03)
    }

    @Test(.timeLimit(.minutes(1))) func genuineAndRoundingPictureOffsetsAreHandled() async throws {
        let delayed = CMTime(seconds: 0.08, preferredTimescale: 600)
        #expect(VideoTranscoder.snappingFirstFrameNoise(from: delayed) == delayed)
        #expect(VideoTranscoder.snappingFirstFrameNoise(from: CMTime(value: 1, timescale: 600)) == .zero)
        #expect(VideoTranscoder.snappingFirstFrameNoise(from: CMTime(value: -1, timescale: 600)) == .zero)

        let folder = try makeFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let ordinary = folder.appendingPathComponent("ordinary.mov")
        try await MediaFixture.video(at: ordinary, size: CGSize(width: 320, height: 240), duration: 0.8, sound: true)
        let ordinaryOutput = try await MediaOperations.cropVideo(ordinary, crop: CGRect(x: 0, y: 0, width: 320, height: 240), progress: { _ in })
        #expect(abs(try await firstVideoTargetStart(ordinaryOutput)) < 0.005)
    }

    @Test(arguments: [12, 15, 24]) func gifDelaysKeepTotalLength(framesPerSecond: Int) async throws {
        let folder = try makeFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let source = folder.appendingPathComponent("timed.mov")
        try await MediaFixture.video(at: source, size: CGSize(width: 160, height: 120), duration: 1, sound: false)
        let output = try await MediaOperations.convertVideo(source,
                                                            format: .gif,
                                                            gifOptions: GIFOptions(maxDimension: 80, framesPerSecond: framesPerSecond),
                                                            progress: { _ in })
        let data = try Data(contentsOf: output)
        let imageSource = try #require(CGImageSourceCreateWithData(data as CFData, nil))
        let count = CGImageSourceGetCount(imageSource)
        #expect(abs(count - framesPerSecond) <= 1)
        var delays: [Double] = []
        for index in 0..<count {
            let properties = try #require(CGImageSourceCopyPropertiesAtIndex(imageSource, index, nil) as? [String: Any])
            let gif = try #require(properties[kCGImagePropertyGIFDictionary as String] as? [String: Any])
            delays.append((gif[kCGImagePropertyGIFDelayTime as String] as? Double) ?? 0)
        }
        #expect(delays.allSatisfy { $0 >= 0.02 })
        #expect(abs(delays.reduce(0, +) - 1) < 0.031)
    }

    @MainActor @Test func cutMovementUsesTheSharedMinimum() {
        let model = MediaTimelineModel(url: nil, kind: .waveform, duration: 2)
        model.cuts = [0.5, 1]
        model.moveCut(at: 1, to: 0.52)
        #expect(abs(model.cuts[1] - 0.55) < 0.000001)
        model.moveCut(at: 0, to: -1)
        #expect(abs(model.cuts[0] - MediaOperations.minimumPieceLength) < 0.000001)
        model.cuts = []
        model.playhead = 0.05
        model.addCut()
        #expect(model.cuts.count == 1)
    }

    @Test(.timeLimit(.minutes(1)), arguments: [(8000, 1), (22_050, 1), (96_000, 2), (48_000, 6)])
    func everySoundFormatCanBecomeM4A(rate: Int, channels: Int) async throws {
        let folder = try makeFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let source = folder.appendingPathComponent("tone.wav")
        try MediaFixture.sineWave(at: source, duration: 2, sampleRate: rate, channels: channels)
        let outputs = [
            try await MediaOperations.convertAudio(source, format: .m4a, progress: { _ in }),
            try await MediaOperations.compressAudio(source, options: AudioCompressOptions(preset: .high), progress: { _ in }),
            // A target far above what the encoder can spend.
            try await MediaOperations.compressAudio(source, options: AudioCompressOptions(preset: .fit, targetBytes: 50_000_000), progress: { _ in }),
            try await MediaOperations.speedAudio(source, speed: 1, progress: { _ in }),
        ]
        for output in outputs {
            let probe = try await MediaProbe.load(output)
            #expect(probe.audioChannels == min(2, channels))
            #expect(probe.audioSampleRate == min(48_000, Double(rate)))
            #expect(abs(probe.duration - 2) < 0.05)
        }
        let trimmed = try await MediaProbe.load(try await MediaOperations.trimAudio(source, range: 0.5...1.5, progress: { _ in }))
        #expect(trimmed.audioChannels == channels)
        #expect(trimmed.audioSampleRate == Double(rate))
        #expect(abs(trimmed.duration - 1) < 0.001)
    }

    @Test func soundQualityIsKept() async throws {
        let folder = try makeFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let memo = folder.appendingPathComponent("memo.wav"), music = folder.appendingPathComponent("music.wav")
        try MediaFixture.sineWave(at: memo, duration: 1, sampleRate: 8000)
        try MediaFixture.sineWave(at: music, duration: 1, sampleRate: 48_000, channels: 2, bitDepth: 24)
        let trimmed = try await MediaOperations.trimAudio(music, range: 0.2...0.8, progress: { _ in })
        #expect(try AVAudioFile(forReading: trimmed).fileFormat.settings[AVLinearPCMBitDepthKey] as? Int == 24)
        // A voice memo first must not pull the music down to 8 kHz mono.
        let joined = try await MediaProbe.load(try await MediaOperations.joinAudio([memo, music], progress: { _ in }))
        #expect(joined.audioSampleRate == 48_000)
        #expect(joined.audioChannels == 2)
        #expect(abs(joined.duration - 2) < 0.05)
    }

    @Test(arguments: [0.5, 0.8, 2.0]) func speedKeepsTheEndOfTheSound(speed: Double) async throws {
        let folder = try makeFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let source = folder.appendingPathComponent("tone.wav")
        try MediaFixture.sineWave(at: source, duration: 2)
        let output = try await MediaOperations.speedAudio(source, speed: speed, progress: { _ in })
        let wav = folder.appendingPathComponent("check.wav")
        try await AudioExtractor.extract(asset: AVURLAsset(url: output), output: wav, format: .wav, progress: { _ in })
        let file = try AVAudioFile(forReading: wav)
        #expect(abs(Double(file.length) / 44_100 - 2 / speed) < 0.03)
        let tail = try #require(AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: 2205))
        file.framePosition = file.length - 3500
        try file.read(into: tail, frameCount: 2205)
        let peak = (0..<Int(tail.frameLength)).map { abs(tail.floatChannelData![0][$0]) }.max() ?? 0
        #expect(peak > 0.2)
    }

    @Test(.timeLimit(.minutes(1))) func surroundAndUncompressedSoundInVideo() async throws {
        let folder = try makeFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let source = folder.appendingPathComponent("surround.mov")
        try await MediaFixture.muxed(at: source, in: folder, channels: 6)
        #expect(try await MediaProbe.load(source).audioChannels == 6)
        for output in [
            try await MediaOperations.convertVideo(source, format: .mp4, progress: { _ in }),
            try await MediaOperations.speedVideo(source, speed: 1.5, progress: { _ in }),
        ] {
            let probe = try await MediaProbe.load(output)
            #expect(probe.audioCodec.trimmingCharacters(in: .whitespaces) == "aac" || probe.audioCodec == "mp4a")
            #expect(probe.audioChannels == 2)
        }
        let sound = try await MediaOperations.convertVideo(source, format: .wav, progress: { _ in })
        #expect(try await MediaProbe.load(sound).audioChannels == 6)
    }

    @Test(.timeLimit(.minutes(1))) func joiningSilentVideosFinishes() async throws {
        let folder = try makeFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let first = folder.appendingPathComponent("a.mov"), second = folder.appendingPathComponent("b.mov")
        try await MediaFixture.video(at: first, size: CGSize(width: 320, height: 180), duration: 1, sound: false)
        try await MediaFixture.video(at: second, size: CGSize(width: 180, height: 320), duration: 1, sound: false)
        let probe = try await MediaProbe.load(try await MediaOperations.joinVideos([first, second], progress: { _ in }))
        #expect(!probe.hasAudio)
        #expect(abs(probe.duration - 2) < 0.1)
    }

    @Test func pictureThatStartsLateStaysInSync() async throws {
        let folder = try makeFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let source = folder.appendingPathComponent("late.mov")
        try await MediaFixture.muxed(at: source, in: folder, pictureStart: 1, noise: true)
        let cropped = try await MediaOperations.cropVideo(source, crop: CGRect(x: 0, y: 0, width: 201, height: 101), progress: { _ in })
        #expect(try await MediaProbe.load(cropped).displaySize == CGSize(width: 200, height: 100))
        let expected = pixelColor(try frameImage(at: 1.5, in: source), x: 10, y: 10)
        let actual = pixelColor(try frameImage(at: 1.5, in: cropped), x: 10, y: 10)
        #expect(abs(expected.red - actual.red) + abs(expected.green - actual.green) + abs(expected.blue - actual.blue) < 40)
        // The picture is absent for the first and last part of this file, so stills must come from the picture itself.
        #expect(try await MediaOperations.extractFrames(source, count: 4, format: .png, progress: { _ in }).count == 4)
    }

    @Test func stillsKeepFullSize() async throws {
        let folder = try makeFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let source = folder.appendingPathComponent("wide.mov")
        try await MediaFixture.video(at: source, size: CGSize(width: 2560, height: 720), duration: 0.2, sound: false)
        let still = try #require(try await MediaOperations.extractFrames(source, count: 1, format: .png, progress: { _ in }).first)
        let image = try #require(CGImageSourceCreateWithURL(still as CFURL, nil).flatMap { CGImageSourceCreateImageAtIndex($0, 0, nil) })
        #expect(image.width == 2560)
    }

    @Test func hdrBecomesStandardRange() async throws {
        let folder = try makeFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let source = folder.appendingPathComponent("hdr.mov")
        try await MediaFixture.video(at: source, size: CGSize(width: 640, height: 360), duration: 1, sound: false, noise: true, hdr: true)
        for output in [
            try await MediaOperations.compressVideo(source, options: VideoCompressOptions(preset: .smallest, maxLongSide: 320), progress: { _ in }),
            try await MediaOperations.cropVideo(source, crop: CGRect(x: 0, y: 0, width: 300, height: 300), progress: { _ in }),
        ] {
            let track = try #require(try await AVURLAsset(url: output).loadTracks(withMediaType: .video).first)
            let description = try #require(try await track.load(.formatDescriptions).first)
            #expect(CMFormatDescriptionGetExtension(description, extensionKey: kCMFormatDescriptionExtension_TransferFunction) as? String == AVVideoTransferFunction_ITU_R_709_2)
        }
    }

    @Test func compressNeverSavesABiggerFile() async throws {
        let folder = try makeFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let source = folder.appendingPathComponent("tiny.m4a")
        let tone = folder.appendingPathComponent("tone.wav")
        try MediaFixture.sineWave(at: tone, duration: 2)
        try await AudioConverter.convert(input: tone, output: source, format: .m4a, bitrate: 32_000, progress: { _ in })
        let before = try FileManager.default.contentsOfDirectory(atPath: folder.path).sorted()
        if let output = try? await MediaOperations.compressAudio(source, options: AudioCompressOptions(preset: .high), progress: { _ in }) {
            #expect(try await MediaProbe.load(output).byteCount < MediaProbe.load(source).byteCount)
        } else {
            #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path).sorted() == before)
        }
    }

    /// Moving a handle used to leave the player behind, so the preview was wrong and the range played from elsewhere.
    @MainActor @Test func thePlayerFollowsTheTrimHandlesAndPlaysOnlyTheRange() async throws {
        let folder = try makeFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appendingPathComponent("clip.mov")
        try await MediaFixture.video(at: url, size: CGSize(width: 90, height: 160), duration: 2, sound: false)
        let model = MediaTimelineModel(url: url, kind: .filmstrip)
        model.load()
        for _ in 0..<200 where model.thumbnails.isEmpty { try await Task.sleep(for: .milliseconds(20)) }
        let player = try #require(model.previewPlayer)
        #expect(!model.hasEdits)
        for step in 0...40 {
            model.moveEnd(to: 2 - Double(step) * 0.01)
            model.moveStart(to: Double(step) * 0.02)
        }
        for _ in 0..<100 where abs(player.currentTime().seconds - 0.8) > 0.01 { try await Task.sleep(for: .milliseconds(20)) }
        #expect(abs(player.currentTime().seconds - 0.8) < 0.01)
        #expect(model.hasEdits)
        model.togglePlayback()
        var seen: [Double] = []
        for _ in 0..<200 where model.isPlaying {
            seen.append(model.playhead)
            try await Task.sleep(for: .milliseconds(20))
        }
        #expect(!model.isPlaying)
        #expect(seen.allSatisfy { $0 > 0.79 } && model.playhead >= 1.6 && model.playhead < 1.9)
    }

    private func firstVideoTargetStart(_ url: URL) async throws -> Double {
        let track = try #require(try await AVURLAsset(url: url).loadTracks(withMediaType: .video).first)
        let segment = try #require(try await track.load(.segments).first { !$0.isEmpty })
        return segment.timeMapping.target.start.seconds
    }

    private func zeroCrossingFrequency(_ url: URL) throws -> Double {
        let file = try AVAudioFile(forReading: url, commonFormat: .pcmFormatFloat32, interleaved: false)
        guard let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length)) else { return 0 }
        try file.read(into: buffer)
        guard let samples = buffer.floatChannelData?[0], buffer.frameLength > 8 else { return 0 }
        let count = Int(buffer.frameLength)
        let start = count / 4
        let end = count * 3 / 4
        var crossings = 0
        var previous = samples[start]
        for index in (start + 1)..<end {
            let value = samples[index]
            if previous <= 0, value > 0 { crossings += 1 }
            previous = value
        }
        let seconds = Double(end - start) / file.processingFormat.sampleRate
        return seconds > 0 ? Double(crossings) / seconds : 0
    }

    private func pixelColor(_ image: CGImage, x: Int, y: Int) -> (red: Int, green: Int, blue: Int) {
        guard let provider = image.dataProvider, let data = provider.data as? Data else { return (0, 0, 0) }
        let bytesPerPixel = max(3, image.bitsPerPixel / 8)
        let offset = y * image.bytesPerRow + x * bytesPerPixel
        guard offset + 2 < data.count else { return (0, 0, 0) }
        let raw = image.bitmapInfo.rawValue
        let alpha = CGImageAlphaInfo(rawValue: raw & CGBitmapInfo.alphaInfoMask.rawValue) ?? .none
        let byteOrder = CGImageByteOrderInfo(rawValue: raw & CGBitmapInfo.byteOrderMask.rawValue) ?? .orderDefault
        if byteOrder == .order32Little {
            return (Int(data[offset + 2]), Int(data[offset + 1]), Int(data[offset]))
        }
        if alpha == .premultipliedFirst || alpha == .first || alpha == .noneSkipFirst {
            return (Int(data[offset + 1]), Int(data[offset + 2]), Int(data[offset + 3]))
        }
        return (Int(data[offset]), Int(data[offset + 1]), Int(data[offset + 2]))
    }

    private func isMostlyRed(_ color: (red: Int, green: Int, blue: Int)) -> Bool {
        color.red > 120 && color.green < 130 && color.blue < 130
    }

    private func frameImage(at seconds: Double, in url: URL) throws -> CGImage {
        let generator = AVAssetImageGenerator(asset: AVURLAsset(url: url))
        generator.appliesPreferredTrackTransform = true
        generator.requestedTimeToleranceBefore = .zero
        generator.requestedTimeToleranceAfter = .zero
        return try generator.copyCGImage(at: CMTime(seconds: seconds, preferredTimescale: 600), actualTime: nil)
    }

    private func brightnessSamples(_ image: CGImage) -> (bytesPerRow: Int, bytesPerPixel: Int, data: Data) {
        guard let provider = image.dataProvider, let data = provider.data as? Data else { return (0, 0, Data()) }
        return (image.bytesPerRow, max(3, image.bitsPerPixel / 8), data)
    }

    private func rowBrightness(_ image: CGImage) -> [Double] {
        let sample = brightnessSamples(image)
        guard sample.bytesPerRow > 0, !sample.data.isEmpty else { return [] }
        return (0..<image.height).map { y in
            var total = 0.0
            for x in 0..<image.width {
                let offset = y * sample.bytesPerRow + x * sample.bytesPerPixel
                guard offset + 2 < sample.data.count else { continue }
                total += Double(sample.data[offset]) + Double(sample.data[offset + 1]) + Double(sample.data[offset + 2])
            }
            return total / Double(max(1, image.width) * 3)
        }
    }

    private func columnBrightness(_ image: CGImage) -> [Double] {
        let sample = brightnessSamples(image)
        guard sample.bytesPerRow > 0, !sample.data.isEmpty else { return [] }
        return (0..<image.width).map { x in
            var total = 0.0
            for y in 0..<image.height {
                let offset = y * sample.bytesPerRow + x * sample.bytesPerPixel
                guard offset + 2 < sample.data.count else { continue }
                total += Double(sample.data[offset]) + Double(sample.data[offset + 1]) + Double(sample.data[offset + 2])
            }
            return total / Double(max(1, image.height) * 3)
        }
    }

    private func makeFolder() throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("navring-media-tests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }
}

private enum MediaFixture {
    static func video(at url: URL,
                      size: CGSize,
                      duration: Double,
                      fps: Int = 24,
                      rotated: Bool = false,
                      sound: Bool = true,
                      noise: Bool = false,
                      quadrants: Bool = false,
                      hdr: Bool = false) async throws {
        try? FileManager.default.removeItem(at: url)
        let writer = try AVAssetWriter(outputURL: url, fileType: .mov)
        var videoSettings: [String: Any] = [
            AVVideoCodecKey: (hdr ? AVVideoCodecType.hevc : .h264).rawValue,
            AVVideoWidthKey: Int(size.width),
            AVVideoHeightKey: Int(size.height),
        ]
        if hdr {
            videoSettings[AVVideoColorPropertiesKey] = [
                AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_2020,
                AVVideoTransferFunctionKey: AVVideoTransferFunction_ITU_R_2100_HLG,
                AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_2020,
            ]
        }
        let videoInput = AVAssetWriterInput(mediaType: .video, outputSettings: videoSettings)
        videoInput.expectsMediaDataInRealTime = false
        if rotated { videoInput.transform = CGAffineTransform(rotationAngle: .pi / 2) }
        writer.add(videoInput)
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: videoInput, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32ARGB,
            kCVPixelBufferWidthKey as String: Int(size.width),
            kCVPixelBufferHeightKey as String: Int(size.height),
        ])

        var audioInput: AVAssetWriterInput?
        if sound {
            let input = AVAssetWriterInput(mediaType: .audio, outputSettings: [
                AVFormatIDKey: kAudioFormatMPEG4AAC,
                AVSampleRateKey: 44100,
                AVNumberOfChannelsKey: 1,
                AVEncoderBitRateKey: 64_000,
            ])
            input.expectsMediaDataInRealTime = false
            writer.add(input)
            audioInput = input
        }
        guard writer.startWriting() else { throw writer.error ?? MediaError.unsupported("Could not start fixture writer.") }
        writer.startSession(atSourceTime: .zero)

        if let audioInput {
            let sampleRate = 44100
            let chunkFrames = 4096
            var framePosition = 0
            while framePosition < Int(duration * Double(sampleRate)) {
                while !audioInput.isReadyForMoreMediaData { try await Task.sleep(nanoseconds: 1_000_000) }
                let count = min(chunkFrames, Int(duration * Double(sampleRate)) - framePosition)
                let sample = try sineSampleBuffer(startFrame: framePosition, frames: count, sampleRate: sampleRate)
                if !audioInput.append(sample) { throw writer.error ?? MediaError.unsupported("Could not append fixture sound.") }
                framePosition += count
            }
            audioInput.markAsFinished()
        }

        let frameCount = Int((duration * Double(fps)).rounded())
        for index in 0..<frameCount {
            while !videoInput.isReadyForMoreMediaData { try await Task.sleep(nanoseconds: 1_000_000) }
            let buffer = try pixelBuffer(size: size, frame: index, noise: noise, quadrants: quadrants)
            let time = CMTime(seconds: Double(index) / Double(fps), preferredTimescale: 600)
            if !adaptor.append(buffer, withPresentationTime: time) { throw writer.error ?? MediaError.unsupported("Could not append fixture video.") }
        }
        videoInput.markAsFinished()

        try await finish(writer)
    }

    /// Uncompressed sound next to a one-second picture that may start late, as screen recorders write it.
    static func muxed(at url: URL, in folder: URL, channels: Int = 1, pictureStart: Double = 0, noise: Bool = false) async throws {
        let picture = folder.appendingPathComponent("fixture-picture.mov"), sound = folder.appendingPathComponent("fixture-sound.wav")
        try await video(at: picture, size: CGSize(width: 320, height: 240), duration: 1, sound: false, noise: noise)
        try sineWave(at: sound, duration: pictureStart + 1.5, sampleRate: 48_000, channels: channels)
        let composition = AVMutableComposition()
        for (file, type, start) in [(picture, AVMediaType.video, pictureStart), (sound, .audio, 0)] {
            let asset = AVURLAsset(url: file)
            let track = try await asset.loadTracks(withMediaType: type)[0]
            let range = CMTimeRange(start: .zero, duration: try await asset.load(.duration))
            try composition.addMutableTrack(withMediaType: type, preferredTrackID: kCMPersistentTrackID_Invalid)?
                .insertTimeRange(range, of: track, at: CMTime(seconds: start, preferredTimescale: 600))
        }
        try await MediaExporter.export(asset: composition, to: url, fileType: .mov, progress: { _ in })
    }

    static func sineWave(at url: URL, duration: Double, sampleRate: Int = 44100, channels: Int = 1, bitDepth: Int = 16) throws {
        var settings: [String: Any] = [
            AVFormatIDKey: kAudioFormatLinearPCM,
            AVSampleRateKey: sampleRate,
            AVNumberOfChannelsKey: channels,
            AVLinearPCMBitDepthKey: bitDepth,
            AVLinearPCMIsFloatKey: false,
            AVLinearPCMIsBigEndianKey: false,
            AVLinearPCMIsNonInterleaved: false,
        ]
        if channels == 6 {
            var layout = AudioChannelLayout()
            layout.mChannelLayoutTag = kAudioChannelLayoutTag_MPEG_5_1_A
            settings[AVChannelLayoutKey] = Data(bytes: &layout, count: MemoryLayout<AudioChannelLayout>.size)
        }
        let file = try AVAudioFile(forWriting: url, settings: settings)
        guard let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(duration * Double(sampleRate))) else {
            throw MediaError.unsupported("Could not allocate fixture sound.")
        }
        buffer.frameLength = buffer.frameCapacity
        for channel in 0..<channels {
            for index in 0..<Int(buffer.frameLength) {
                buffer.floatChannelData![channel][index] = Float(sin(Double(index) / Double(sampleRate) * 440 * 2 * .pi) * 0.37)
            }
        }
        try file.write(from: buffer)
    }

    private static func pixelBuffer(size: CGSize, frame: Int, noise: Bool, quadrants: Bool) throws -> CVPixelBuffer {
        var optional: CVPixelBuffer?
        let status = CVPixelBufferCreate(kCFAllocatorDefault, Int(size.width), Int(size.height), kCVPixelFormatType_32ARGB, nil, &optional)
        guard status == kCVReturnSuccess, let buffer = optional else { throw MediaError.unsupported("Could not allocate fixture frame.") }
        CVPixelBufferLockBaseAddress(buffer, [])
        defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
        guard let base = CVPixelBufferGetBaseAddress(buffer) else { throw MediaError.unsupported("Could not draw fixture frame.") }
        let bytesPerRow = CVPixelBufferGetBytesPerRow(buffer)
        let space = CGColorSpaceCreateDeviceRGB()
        guard let context = CGContext(data: base, width: Int(size.width), height: Int(size.height), bitsPerComponent: 8, bytesPerRow: bytesPerRow, space: space, bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue) else {
            throw MediaError.unsupported("Could not draw fixture frame.")
        }
        let hue = CGFloat((frame * 17) % 255) / 255
        context.setFillColor(NSColor(hue: hue, saturation: noise ? 0.25 : 0.75, brightness: 0.9, alpha: 1).cgColor)
        context.fill(CGRect(origin: .zero, size: size))
        if noise {
            for index in 0..<600 {
                let x = CGFloat((index * 37 + frame * 11) % Int(size.width))
                let y = CGFloat((index * 53 + frame * 7) % Int(size.height))
                context.setFillColor((index % 2 == 0 ? NSColor.black : NSColor.white).withAlphaComponent(0.35).cgColor)
                context.fill(CGRect(x: x, y: y, width: 3, height: 3))
            }
        }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
        let text = NSString(string: "\(frame)")
        text.draw(at: CGPoint(x: 18, y: 18), withAttributes: [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 32, weight: .bold),
            .foregroundColor: NSColor.white,
            .strokeColor: NSColor.black,
            .strokeWidth: -4,
        ])
        NSGraphicsContext.restoreGraphicsState()
        if quadrants {
            let width = Int(size.width)
            let height = Int(size.height)
            for y in 0..<height {
                for x in 0..<width {
                    let offset = y * bytesPerRow + x * 4
                    let top = y < height / 2
                    let left = x < width / 2
                    let color: (UInt8, UInt8, UInt8) = top ? (left ? (255, 20, 20) : (20, 220, 20)) : (left ? (20, 20, 255) : (240, 240, 20))
                    base.advanced(by: offset).storeBytes(of: 255, as: UInt8.self)
                    base.advanced(by: offset + 1).storeBytes(of: color.0, as: UInt8.self)
                    base.advanced(by: offset + 2).storeBytes(of: color.1, as: UInt8.self)
                    base.advanced(by: offset + 3).storeBytes(of: color.2, as: UInt8.self)
                }
            }
        }
        return buffer
    }

    private static func sineSampleBuffer(startFrame: Int, frames: Int, sampleRate: Int) throws -> CMSampleBuffer {
        var asbd = AudioStreamBasicDescription(mSampleRate: Double(sampleRate),
                                               mFormatID: kAudioFormatLinearPCM,
                                               mFormatFlags: kAudioFormatFlagIsSignedInteger | kAudioFormatFlagIsPacked,
                                               mBytesPerPacket: 2,
                                               mFramesPerPacket: 1,
                                               mBytesPerFrame: 2,
                                               mChannelsPerFrame: 1,
                                               mBitsPerChannel: 16,
                                               mReserved: 0)
        var description: CMAudioFormatDescription?
        var status = CMAudioFormatDescriptionCreate(allocator: kCFAllocatorDefault, asbd: &asbd, layoutSize: 0, layout: nil, magicCookieSize: 0, magicCookie: nil, extensions: nil, formatDescriptionOut: &description)
        guard status == noErr, let format = description else { throw MediaError.unsupported("Could not describe fixture sound.") }

        let byteCount = frames * 2
        var block: CMBlockBuffer?
        status = CMBlockBufferCreateWithMemoryBlock(allocator: kCFAllocatorDefault, memoryBlock: nil, blockLength: byteCount, blockAllocator: kCFAllocatorDefault, customBlockSource: nil, offsetToData: 0, dataLength: byteCount, flags: 0, blockBufferOut: &block)
        guard status == kCMBlockBufferNoErr, let blockBuffer = block else { throw MediaError.unsupported("Could not allocate fixture sound.") }
        var samples = [Int16](repeating: 0, count: frames)
        for index in 0..<frames {
            samples[index] = Int16(sin(Double(startFrame + index) / Double(sampleRate) * 440 * 2 * .pi) * 10_000)
        }
        status = samples.withUnsafeBytes { bytes in
            CMBlockBufferReplaceDataBytes(with: bytes.baseAddress!, blockBuffer: blockBuffer, offsetIntoDestination: 0, dataLength: byteCount)
        }
        guard status == kCMBlockBufferNoErr else { throw MediaError.unsupported("Could not fill fixture sound.") }

        var timing = CMSampleTimingInfo(duration: CMTime(value: CMTimeValue(frames), timescale: CMTimeScale(sampleRate)),
                                        presentationTimeStamp: CMTime(value: CMTimeValue(startFrame), timescale: CMTimeScale(sampleRate)),
                                        decodeTimeStamp: .invalid)
        var sampleBuffer: CMSampleBuffer?
        status = CMSampleBufferCreate(allocator: kCFAllocatorDefault, dataBuffer: blockBuffer, dataReady: true, makeDataReadyCallback: nil, refcon: nil, formatDescription: format, sampleCount: frames, sampleTimingEntryCount: 1, sampleTimingArray: &timing, sampleSizeEntryCount: 0, sampleSizeArray: nil, sampleBufferOut: &sampleBuffer)
        guard status == noErr, let sampleBuffer else { throw MediaError.unsupported("Could not make fixture sound.") }
        return sampleBuffer
    }

    private static func finish(_ writer: AVAssetWriter) async throws {
        let boxed = WriterBox(value: writer)
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            boxed.value.finishWriting {
                if boxed.value.status == .completed {
                    continuation.resume()
                } else {
                    continuation.resume(throwing: boxed.value.error ?? MediaError.unsupported("Could not finish fixture."))
                }
            }
        }
    }
}

extension MediaTests {
    @Test func gifsOfAnyLengthAreWritten() async throws {
        let folder = try makeFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let movie = folder.appendingPathComponent("clip.mov")
        try await MediaFixture.video(at: movie, size: CGSize(width: 160, height: 120), duration: 2, sound: false)
        for (length, fps) in [(0.21, 5), (0.73, 12), (1.07, 15), (1.0, 17), (1.99, 24)] {
            let output = folder.appendingPathComponent("\(length).gif")
            try await GIFMaker.make(input: movie, output: output, timeRange: 0...length, maxDimension: 80, framesPerSecond: fps, loopsForever: true, progress: { _ in })
            let source = try #require(CGImageSourceCreateWithURL(output as CFURL, nil))
            #expect(abs(Double(CGImageSourceGetCount(source)) - length * Double(fps)) <= 1)
            let total = (0..<CGImageSourceGetCount(source)).reduce(0.0) { sum, index in
                let gif = (CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [String: Any])?[kCGImagePropertyGIFDictionary as String] as? [String: Any]
                return sum + (gif?[kCGImagePropertyGIFUnclampedDelayTime as String] as? Double ?? 0)
            }
            #expect(abs(total - length) < 0.011)
        }
    }

    @Test func cancellingBeforeTheEndLeavesNoPartsFolder() async throws {
        let folder = try makeFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let source = folder.appendingPathComponent("tone.wav")
        try MediaFixture.sineWave(at: source, duration: 2)
        let task = Task {
            try await MediaOperations.splitAudio(source, cuts: [0.5]) { if $0 >= 1 { withUnsafeCurrentTask { $0?.cancel() } } }
        }
        await #expect(throws: CancellationError.self) { try await task.value }
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path) == ["tone.wav"])
    }

    @MainActor @Test func anAbsurdTargetSizeDoesNotCrash() async throws {
        let folder = try makeFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let movie = folder.appendingPathComponent("clip.mov")
        try await MediaFixture.video(at: movie, size: CGSize(width: 160, height: 120), duration: 1, sound: false)
        let probe = try await MediaProbe.load(movie)
        let target = try #require(MediaCompressView.targetBytes(forMB: 2_000_000_000_000))
        #expect(MediaOperations.videoCompressPlan(for: probe, options: VideoCompressOptions(preset: .fit, targetBytes: target)).reachable)
    }
}

extension MediaTests {
    @Test func gifFramesAddUpToTheSelection() {
        for (duration, fps) in [(0.21, 5), (1.07, 15), (1.0, 17), (2.5, 24), (0.05, 5)] {
            let times = GIFMaker.frameTimes(duration: duration, framesPerSecond: fps)
            #expect(times.first == 0)
            #expect(duration - (times.last ?? 0) >= 0.0199)
            #expect(zip(times, times.dropFirst()).allSatisfy { $1 - $0 >= 0.0199 })
        }
        #expect(GIFMaker.frameTimes(duration: 1, framesPerSecond: 17).count == 17)
    }

    @MainActor @Test func absurdTimesAreHarmless() {
        #expect(MediaFormatters.time(1e300) == "99:59:59")
        let model = MediaTimelineModel(url: nil, kind: .waveform, duration: 2)
        model.start = 1e300
        model.end = -5
        let range = model.exportRange()
        #expect(range.lowerBound >= 0 && range.upperBound <= 2 && range.upperBound - range.lowerBound > 0.09)
    }

    @MainActor @Test func cutsTheEditorAllowsAreKept() {
        let model = MediaTimelineModel(url: nil, kind: .waveform, duration: 3)
        for step in 1..<50 {
            let first = Double(step) * 0.05
            model.cuts = [first, 2.9]
            model.moveCut(at: 1, to: first)
            #expect(MediaOperations.splitCuts(duration: 3, cuts: model.cuts) == model.cuts)
        }
    }

    @MainActor @Test func anUnreadableFileSaysSo() async throws {
        let folder = try makeFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let broken = folder.appendingPathComponent("broken.mp4")
        try Data("not a movie".utf8).write(to: broken)
        let model = MediaTimelineModel(url: broken, kind: .filmstrip)
        model.load()
        for _ in 0..<100 where model.problem == nil { try await Task.sleep(for: .milliseconds(50)) }
        #expect(model.problem != nil && !model.isReady)
        await #expect(throws: (any Error).self) { _ = try await MediaProbe.firstReadable(of: [broken]) }
    }
}

extension MediaTests {
    @MainActor @Test func waveformShowsWhereTheSoundIs() async throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("navring-waveform-\(UUID().uuidString).wav")
        defer { try? FileManager.default.removeItem(at: url) }
        let format = try #require(AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 2))
        // Longer than one read, and not a multiple of the number of bars
        let count = 100_003
        let buffer = try #require(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(count)))
        buffer.frameLength = AVAudioFrameCount(count)
        let channels = try #require(buffer.floatChannelData)
        for index in 0..<count {
            channels[0][index] = index < count / 2 ? 0 : -0.25
            channels[1][index] = index < count - 200 ? 0 : 0.5
        }
        do { try AVAudioFile(forWriting: url, settings: format.settings).write(from: buffer) }
        let model = MediaTimelineModel(url: url, kind: .waveform)
        model.load()
        for _ in 0..<100 where model.waveform.isEmpty { try await Task.sleep(for: .milliseconds(50)) }
        #expect(model.waveform.count == 240)
        #expect(model.waveform.prefix(119).allSatisfy { abs($0 - 0.035) < 0.001 })
        #expect(model.waveform[121..<239].allSatisfy { abs($0 - 0.5) < 0.001 })
        #expect(model.waveform.last == 1)
    }
}
