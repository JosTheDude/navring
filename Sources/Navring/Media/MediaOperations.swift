import AVFoundation
import Foundation

struct GIFOptions {
    var range: ClosedRange<Double>? = nil
    var maxDimension = 480
    var framesPerSecond = 12
    var loopsForever = true
}

enum VideoCompressPreset: String, CaseIterable, Identifiable {
    case best, balanced, smallest, fit
    var id: String { rawValue }
    var title: String {
        switch self {
        case .best: "Best"
        case .balanced: "Balanced"
        case .smallest: "Smallest"
        case .fit: "Fit under size"
        }
    }
}

struct VideoCompressOptions {
    var preset: VideoCompressPreset = .balanced
    var targetBytes = 8_000_000
    var maxLongSide: CGFloat? = nil
    var useHEVC = false
}

struct VideoCompressPlan {
    var videoBitrate: Int
    var audioBitrate: Int
    var estimatedBytes: Int
    var floorBitrate: Int
    var reachable: Bool
    var message: String
}

enum AudioCompressPreset: String, CaseIterable, Identifiable {
    case high, balanced, small, fit
    var id: String { rawValue }
    var title: String {
        switch self {
        case .high: "High"
        case .balanced: "Balanced"
        case .small: "Small"
        case .fit: "Fit under size"
        }
    }
}

struct AudioCompressOptions {
    var preset: AudioCompressPreset = .balanced
    var targetBytes = 4_000_000
}

enum StillImageFormat: String, CaseIterable, Identifiable {
    case jpeg, png
    var id: String { rawValue }
    var title: String { rawValue.uppercased() }
    var ext: String { rawValue == "jpeg" ? "jpg" : rawValue }
}

enum MediaOperations {
    static let minimumPieceLength = 0.05
    /// Adding 0.05 to a cut and subtracting it again does not give exactly 0.05 back.
    static let pieceTolerance = 0.000_001

    static func siblingResult<T>(of source: URL, suffix: String, ext: String, _ body: (URL) async throws -> T) async throws -> (url: URL, value: T) {
        let destination = Output.sibling(of: source, suffix: suffix, ext: ext)
        var value: T?
        try await Output.write(to: destination) { temp in
            value = try await body(temp)
        }
        guard let value else { throw MediaError.nothingToDo }
        return (destination, value)
    }

    static func videoContainerFormat(for source: URL) -> MediaFormat {
        source.pathExtension.lowercased() == "mov" ? .mov : .mp4
    }

    /// Re-encoding an edit should not visibly cost quality, so the bitrate follows the source: 4K needs far more than a phone clip.
    static func editBitrate(_ probe: MediaProbe) -> Int {
        let rate: Double
        switch probe.videoCodec {
        case "avc1": rate = probe.videoDataRate * 1.2
        case "hvc1", "hev1": rate = probe.videoDataRate * 1.6
        default: rate = probe.displaySize.width * probe.displaySize.height * max(24, probe.frameRate) * 0.2
        }
        return Int(min(80_000_000, max(2_000_000, rate)))
    }

    static func convertVideo(_ source: URL, format: MediaFormat, gifOptions: GIFOptions = GIFOptions(), progress: @escaping @Sendable (Double) -> Void) async throws -> URL {
        switch format {
        case .gif:
            let result = try await siblingResult(of: source, suffix: "converted", ext: "gif") { temp in
                try await GIFMaker.make(input: source, output: temp, timeRange: gifOptions.range, maxDimension: gifOptions.maxDimension, framesPerSecond: gifOptions.framesPerSecond, loopsForever: gifOptions.loopsForever, progress: progress)
            }
            return result.url
        case .m4a, .wav:
            let result = try await siblingResult(of: source, suffix: "sound", ext: format.rawValue) { temp in
                let asset = AVURLAsset(url: source)
                try await AudioExtractor.extract(asset: asset, output: temp, format: format, progress: progress)
            }
            return result.url
        case .mp4, .mov:
            let probe = try await MediaProbe.load(source)
            guard probe.hasVideo else { throw MediaError.noVideoTrack }
            guard let fileType = format.avFileType else { throw MediaError.unsupported("Unsupported video format.") }
            let result = try await siblingResult(of: source, suffix: "converted", ext: format.rawValue) { temp in
                let asset = AVURLAsset(url: source)
                if MediaExporter.canPassthrough(probe, as: format) {
                    try await MediaExporter.export(asset: asset, to: temp, fileType: fileType, progress: progress)
                } else {
                    try await VideoTranscoder.transcode(asset: asset, to: temp, fileType: fileType, options: VideoTranscodeOptions(videoBitrate: editBitrate(probe)), progress: progress)
                }
            }
            return result.url
        case .aiff, .flac:
            throw MediaError.unsupported("Video sound can be written as M4A or WAV.")
        }
    }

    static func videoCompressPlan(for probe: MediaProbe, options: VideoCompressOptions) -> VideoCompressPlan {
        let size = resizedDisplaySize(probe: probe, maxLongSide: options.maxLongSide)
        let fps = min(max(probe.frameRate, 24), 60)
        let pixelsPerSecond = max(1, Double(size.width * size.height) * fps)
        let codecFactor = options.useHEVC ? 0.65 : 1.0
        let audioBitrate = probe.hasAudio ? 96_000 : 0
        let floorBitrate = max(180_000, Int(pixelsPerSecond * 0.018 * codecFactor))
        let bitrate: Int
        switch options.preset {
        case .best:
            bitrate = Int(pixelsPerSecond * 0.12 * codecFactor)
        case .balanced:
            bitrate = Int(pixelsPerSecond * 0.065 * codecFactor)
        case .smallest:
            bitrate = Int(pixelsPerSecond * 0.032 * codecFactor)
        case .fit:
            let totalBitsPerSecond = Int(min(1e9, Double(options.targetBytes) * 8 / max(0.1, probe.duration) * 0.92))
            bitrate = totalBitsPerSecond - audioBitrate
        }
        // Spending more bits than the source has only makes a bigger file.
        let resolved = max(100_000, probe.videoDataRate > 0 ? min(bitrate, Int(probe.videoDataRate)) : bitrate)
        let estimated = Int((Double(resolved + audioBitrate) * probe.duration / 8) * 1.06)
        let reachable = options.preset != .fit || bitrate >= floorBitrate || resolved < bitrate
        let message: String
        if reachable {
            message = "Estimated \(MediaFormatters.bytes(estimated)) at \(resolved / 1000) kbps video."
        } else {
            message = "This target needs about \(resolved / 1000) kbps, below a watchable floor of \(floorBitrate / 1000) kbps for this size and frame rate. Choose a larger target or a smaller resolution."
        }
        return VideoCompressPlan(videoBitrate: resolved, audioBitrate: audioBitrate, estimatedBytes: estimated, floorBitrate: floorBitrate, reachable: reachable, message: message)
    }

    static func compressVideo(_ source: URL, options: VideoCompressOptions, progress: @escaping @Sendable (Double) -> Void) async throws -> URL {
        let probe = try await MediaProbe.load(source)
        guard probe.hasVideo else { throw MediaError.noVideoTrack }
        let plan = videoCompressPlan(for: probe, options: options)
        guard plan.reachable else {
            throw MediaError.fitImpossible(plan.message)
        }
        let format = videoContainerFormat(for: source)
        guard let fileType = format.avFileType else { throw MediaError.unsupported("Unsupported video format.") }
        let result = try await siblingResult(of: source, suffix: "compressed", ext: format.rawValue) { finalTemp in
            var bitrate = plan.videoBitrate
            var lastBytes = 0
            let attempts = options.preset == .fit ? 3 : 1
            for attempt in 0..<attempts {
                try checkedCancellation()
                let attemptURL = Output.temporary(ext: format.rawValue)
                defer { try? FileManager.default.removeItem(at: attemptURL) }
                let asset = AVURLAsset(url: source)
                try await VideoTranscoder.transcode(asset: asset,
                                                    to: attemptURL,
                                                    fileType: fileType,
                                                    options: VideoTranscodeOptions(codec: options.useHEVC ? .hevc : .h264,
                                                                                   videoBitrate: bitrate,
                                                                                   audioBitrate: plan.audioBitrate,
                                                                                   maxLongSide: options.maxLongSide),
                                                    progress: { value in
                                                        progress((Double(attempt) + value) / Double(attempts))
                                                    })
                lastBytes = (try? attemptURL.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
                if options.preset != .fit || lastBytes <= options.targetBytes {
                    try requireSmaller(lastBytes, than: probe)
                    try FileManager.default.moveItem(at: attemptURL, to: finalTemp)
                    return lastBytes
                }
                let ratio = Double(options.targetBytes) / Double(max(1, lastBytes))
                bitrate = max(100_000, Int(Double(bitrate) * ratio * 0.86))
                if bitrate < plan.floorBitrate, attempt == 0 {
                    throw MediaError.fitImpossible("The measured result cannot reach \(MediaFormatters.bytes(options.targetBytes)) without dropping below a watchable quality floor.")
                }
            }
            throw MediaError.outputTooLarge(lastBytes, options.targetBytes)
        }
        return result.url
    }

    static func trimVideo(_ source: URL, range: ClosedRange<Double>, progress: @escaping @Sendable (Double) -> Void) async throws -> URL {
        let probe = try await MediaProbe.load(source)
        try validate(range: range, duration: probe.duration)
        let format = videoContainerFormat(for: source)
        guard let fileType = format.avFileType else { throw MediaError.unsupported("Unsupported video format.") }
        let result = try await siblingResult(of: source, suffix: "trimmed", ext: format.rawValue) { temp in
            try await writeTrimmedVideo(source, range: range, output: temp, fileType: fileType, progress: progress)
        }
        return result.url
    }

    static func writeTrimmedVideo(_ source: URL, range: ClosedRange<Double>, output: URL, fileType: AVFileType, progress: @escaping @Sendable (Double) -> Void) async throws {
        let asset = AVURLAsset(url: source)
        let cmRange = CMTimeRange(start: CMTime(seconds: range.lowerBound, preferredTimescale: 600), duration: CMTime(seconds: range.upperBound - range.lowerBound, preferredTimescale: 600))
        let probe = try await MediaProbe.load(source)
        let format: MediaFormat = fileType == .mov ? .mov : .mp4
        if MediaExporter.canPassthrough(probe, as: format) {
            try await MediaExporter.export(asset: asset, to: output, fileType: fileType, timeRange: cmRange, progress: progress)
        } else {
            let composition = try await VideoCompositionBuilder.editComposition(for: asset, sourceRange: cmRange)
            try await VideoTranscoder.transcode(asset: composition, to: output, fileType: fileType, options: VideoTranscodeOptions(videoBitrate: editBitrate(probe)), progress: progress)
        }
    }

    static func splitRanges(duration: Double, cuts: [Double]) -> [ClosedRange<Double>] {
        let points = [0] + splitCuts(duration: duration, cuts: cuts) + [duration]
        return zip(points, points.dropFirst()).map { start, end in start...end }
    }

    /// Collapse cuts too close for one whole piece before ranges are made, so no time between them can fall out.
    static func splitCuts(duration: Double, cuts: [Double]) -> [Double] {
        let shortest = minimumPieceLength - pieceTolerance
        guard duration >= shortest * 2 else { return [] }
        let usable = cuts.filter { $0.isFinite && $0 >= shortest && $0 <= duration - shortest }.sorted()
        var merged: [Double] = []
        for cut in usable {
            if let last = merged.last, cut - last < shortest {
                merged[merged.count - 1] = (last + cut) / 2
            } else {
                merged.append(cut)
            }
        }
        return merged
    }

    static func splitVideo(_ source: URL, cuts: [Double], progress: @escaping @Sendable (Double) -> Void) async throws -> [URL] {
        let probe = try await MediaProbe.load(source)
        let ranges = splitRanges(duration: probe.duration, cuts: cuts)
        guard !ranges.isEmpty else { throw MediaError.invalidTimeRange }
        let format = videoContainerFormat(for: source)
        guard let fileType = format.avFileType else { throw MediaError.unsupported("Unsupported video format.") }
        let parent = Output.folder(for: source)
        let folderDestination = Output.free(in: parent, base: source.deletingPathExtension().lastPathComponent + " parts", ext: "")
        let tempFolder = FileManager.default.temporaryDirectory.appendingPathComponent("navring-split-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tempFolder, withIntermediateDirectories: true)
        do {
            var urls: [URL] = []
            for (index, range) in ranges.enumerated() {
                let url = tempFolder.appendingPathComponent(String(format: "part %02d.%@", index + 1, format.rawValue))
                try await writeTrimmedVideo(source, range: range, output: url, fileType: fileType, progress: { value in
                    progress((Double(index) + value) / Double(ranges.count))
                })
                urls.append(url)
            }
            try checkedCancellation()
            try FileManager.default.moveItem(at: tempFolder, to: folderDestination)
            progress(1)
            return urls.map { folderDestination.appendingPathComponent($0.lastPathComponent) }
        } catch {
            try? FileManager.default.removeItem(at: tempFolder)
            throw error
        }
    }

    static func joinVideos(_ sources: [URL], progress: @escaping @Sendable (Double) -> Void) async throws -> URL {
        guard let first = sources.first else { throw MediaError.nothingToDo }
        let joined = try await VideoCompositionBuilder.join(urls: sources)
        var bitrate = 0
        for source in sources { bitrate = max(bitrate, editBitrate(try await MediaProbe.load(source))) }
        let videoBitrate = bitrate
        let result = try await siblingResult(of: first, suffix: "joined", ext: "mp4") { temp in
            try await VideoTranscoder.transcode(asset: joined.composition,
                                                to: temp,
                                                fileType: .mp4,
                                                options: VideoTranscodeOptions(videoBitrate: videoBitrate,
                                                                               videoComposition: joined.videoComposition,
                                                                               renderSize: joined.renderSize),
                                                progress: progress)
        }
        return result.url
    }

    static func speedVideo(_ source: URL, speed: Double, progress: @escaping @Sendable (Double) -> Void) async throws -> URL {
        guard speed >= 0.5, speed <= 2 else { throw MediaError.unsupported("Speed must be between 0.5× and 2×.") }
        let format = videoContainerFormat(for: source)
        guard let fileType = format.avFileType else { throw MediaError.unsupported("Unsupported video format.") }
        let probe = try await MediaProbe.load(source)
        let result = try await siblingResult(of: source, suffix: "\(String(format: "%g", speed))x", ext: format.rawValue) { temp in
            let composition = try await VideoCompositionBuilder.editComposition(for: AVURLAsset(url: source), speed: speed)
            let frameRateComposition = try VideoCompositionBuilder.frameRateComposition(composition: composition, naturalSize: probe.naturalSize, frameRate: probe.frameRate)
            try await VideoTranscoder.transcode(asset: composition,
                                                to: temp,
                                                fileType: fileType,
                                                options: VideoTranscodeOptions(videoBitrate: editBitrate(probe),
                                                                               videoComposition: frameRateComposition,
                                                                               renderSize: probe.naturalSize,
                                                                               outputTransform: probe.preferredTransform,
                                                                               fillFrameRate: speed < 1 ? probe.frameRate : nil,
                                                                               duration: CMTime(seconds: probe.duration / speed, preferredTimescale: 60_000)),
                                                progress: progress)
        }
        return result.url
    }

    static func cropVideo(_ source: URL, crop: CGRect, progress: @escaping @Sendable (Double) -> Void) async throws -> URL {
        let probe = try await MediaProbe.load(source)
        guard probe.hasVideo else { throw MediaError.noVideoTrack }
        let display = CGRect(origin: .zero, size: probe.displaySize)
        // Encoders need even sizes. Rounding down keeps the crop inside the picture instead of adding a black edge.
        var clipped = crop.integral.intersection(display)
        clipped.size = CGSize(width: (clipped.width / 2).rounded(.down) * 2, height: (clipped.height / 2).rounded(.down) * 2)
        let cropped = clipped
        guard clipped.width >= 8, clipped.height >= 8 else { throw MediaError.unsupported("Choose a crop inside the video.") }
        let result = try await siblingResult(of: source, suffix: "cropped", ext: "mp4") { temp in
            let composition = try await VideoCompositionBuilder.editComposition(for: AVURLAsset(url: source))
            let transform = VideoCompositionBuilder.transformForCrop(naturalSize: probe.naturalSize, preferredTransform: probe.preferredTransform, crop: cropped)
            let videoComposition = try VideoCompositionBuilder.singleVideoComposition(composition: composition,
                                                                                      naturalSize: probe.naturalSize,
                                                                                      preferredTransform: probe.preferredTransform,
                                                                                      renderSize: cropped.size,
                                                                                      frameRate: probe.frameRate,
                                                                                      transform: transform)
            try await VideoTranscoder.transcode(asset: composition,
                                                to: temp,
                                                fileType: .mp4,
                                                options: VideoTranscodeOptions(videoBitrate: editBitrate(probe),
                                                                               videoComposition: videoComposition,
                                                                               renderSize: cropped.size),
                                                progress: progress)
        }
        return result.url
    }

    static func extractFrames(_ source: URL, count: Int, format: StillImageFormat, progress: @escaping @Sendable (Double) -> Void) async throws -> [URL] {
        let parent = Output.folder(for: source)
        let folderDestination = Output.free(in: parent, base: source.deletingPathExtension().lastPathComponent + " frames", ext: "")
        let tempFolder = FileManager.default.temporaryDirectory.appendingPathComponent("navring-frames-\(UUID().uuidString)")
        do {
            let urls = try await StillFrames.extract(input: source, folder: tempFolder, count: count, format: format, progress: progress)
            try checkedCancellation()
            try FileManager.default.moveItem(at: tempFolder, to: folderDestination)
            return urls.map { folderDestination.appendingPathComponent($0.lastPathComponent) }
        } catch {
            try? FileManager.default.removeItem(at: tempFolder)
            throw error
        }
    }

    static func muteVideo(_ source: URL, progress: @escaping @Sendable (Double) -> Void) async throws -> URL {
        let probe = try await MediaProbe.load(source)
        guard probe.hasVideo else { throw MediaError.noVideoTrack }
        let format = videoContainerFormat(for: source)
        guard let fileType = format.avFileType else { throw MediaError.unsupported("Unsupported video format.") }
        let result = try await siblingResult(of: source, suffix: "muted", ext: format.rawValue) { temp in
            let composition = try await VideoCompositionBuilder.editComposition(for: AVURLAsset(url: source), includeAudio: false)
            if MediaExporter.canPassthrough(probe, as: format) {
                try await MediaExporter.export(asset: composition, to: temp, fileType: fileType, progress: progress)
            } else {
                try await VideoTranscoder.transcode(asset: composition, to: temp, fileType: fileType, options: VideoTranscodeOptions(videoBitrate: editBitrate(probe), includeAudio: false), progress: progress)
            }
        }
        return result.url
    }

    static func convertAudio(_ source: URL, format: MediaFormat, range: ClosedRange<Double>? = nil, bitrate: Int = 192_000, progress: @escaping @Sendable (Double) -> Void) async throws -> URL {
        guard format.isAudio else { throw MediaError.unsupported("Choose a sound format.") }
        let result = try await siblingResult(of: source, suffix: range == nil ? "converted" : "trimmed", ext: format.rawValue) { temp in
            try await AudioConverter.convert(input: source, output: temp, format: format, bitrate: bitrate, range: range, progress: progress)
        }
        return result.url
    }

    static func audioBitrate(for preset: AudioCompressPreset) -> Int {
        switch preset {
        case .high: 192_000
        case .balanced: 128_000
        case .small: 80_000
        case .fit: 128_000
        }
    }

    /// The bitrate Compress really uses: never above the source, or above what the encoder takes for this sound.
    static func audioCompressBitrate(for probe: MediaProbe, options: AudioCompressOptions) -> Int {
        let wanted = options.preset == .fit
            ? Int(min(1e9, Double(options.targetBytes) * 8 / max(0.1, probe.duration) * 0.9))
            : audioBitrate(for: options.preset)
        let source = probe.audioDataRate > 0 ? Int(probe.audioDataRate) : wanted
        return min(wanted, source, soundBitrateLimit(probe))
    }

    static func soundBitrateLimit(_ probe: MediaProbe) -> Int {
        SoundFormat(sampleRate: probe.audioSampleRate, channels: probe.audioChannels).forAAC.aacBitrates.last ?? 320_000
    }

    /// Trimming and splitting M4A re-encodes it, so stay at or above the source.
    static func editBitrate(forSound probe: MediaProbe) -> Int {
        max(192_000, min(320_000, Int(probe.audioDataRate)))
    }

    private static func requireSmaller(_ bytes: Int, than probe: MediaProbe) throws {
        guard bytes < probe.byteCount else {
            throw MediaError.unsupported("This file is already as small as these settings can make it.")
        }
    }

    static func compressAudio(_ source: URL, options: AudioCompressOptions, progress: @escaping @Sendable (Double) -> Void) async throws -> URL {
        let probe = try await MediaProbe.load(source)
        guard probe.hasAudio else { throw MediaError.noAudioTrack }
        let bitrate = audioCompressBitrate(for: probe, options: options)
        guard options.preset != .fit || bitrate >= min(48_000, soundBitrateLimit(probe)) else {
            throw MediaError.fitImpossible("That target needs under 48 kbps, which is not listenable for music. Choose a larger target or trim the sound.")
        }
        let result = try await siblingResult(of: source, suffix: "compressed", ext: "m4a") { finalTemp in
            var currentBitrate = bitrate
            var lastBytes = 0
            let attempts = options.preset == .fit ? 3 : 1
            for attempt in 0..<attempts {
                let attemptURL = Output.temporary(ext: "m4a")
                defer { try? FileManager.default.removeItem(at: attemptURL) }
                try await AudioConverter.convert(input: source, output: attemptURL, format: .m4a, bitrate: currentBitrate, progress: { value in
                    progress((Double(attempt) + value) / Double(attempts))
                })
                lastBytes = (try? attemptURL.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
                if options.preset != .fit || lastBytes <= options.targetBytes {
                    try requireSmaller(lastBytes, than: probe)
                    try FileManager.default.moveItem(at: attemptURL, to: finalTemp)
                    return lastBytes
                }
                currentBitrate = Int(Double(currentBitrate) * Double(options.targetBytes) / Double(max(1, lastBytes)) * 0.86)
            }
            throw MediaError.outputTooLarge(lastBytes, options.targetBytes)
        }
        return result.url
    }

    static func trimAudio(_ source: URL, range: ClosedRange<Double>, progress: @escaping @Sendable (Double) -> Void) async throws -> URL {
        let probe = try await MediaProbe.load(source)
        try validate(range: range, duration: probe.duration)
        let format = MediaFormat(rawValue: source.pathExtension.lowercased()) ?? .m4a
        return try await convertAudio(source, format: format.isAudio ? format : .m4a, range: range, bitrate: editBitrate(forSound: probe), progress: progress)
    }

    static func splitAudio(_ source: URL, cuts: [Double], progress: @escaping @Sendable (Double) -> Void) async throws -> [URL] {
        let probe = try await MediaProbe.load(source)
        let ranges = splitRanges(duration: probe.duration, cuts: cuts)
        guard !ranges.isEmpty else { throw MediaError.invalidTimeRange }
        let format = MediaFormat(rawValue: source.pathExtension.lowercased()) ?? .m4a
        let resolvedFormat = format.isAudio ? format : .m4a
        let parent = Output.folder(for: source)
        let folderDestination = Output.free(in: parent, base: source.deletingPathExtension().lastPathComponent + " parts", ext: "")
        let tempFolder = FileManager.default.temporaryDirectory.appendingPathComponent("navring-audio-split-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tempFolder, withIntermediateDirectories: true)
        do {
            var urls: [URL] = []
            for (index, range) in ranges.enumerated() {
                let url = tempFolder.appendingPathComponent(String(format: "part %02d.%@", index + 1, resolvedFormat.rawValue))
                try await AudioConverter.convert(input: source, output: url, format: resolvedFormat, bitrate: editBitrate(forSound: probe), range: range, progress: { value in
                    progress((Double(index) + value) / Double(ranges.count))
                })
                urls.append(url)
            }
            try checkedCancellation()
            try FileManager.default.moveItem(at: tempFolder, to: folderDestination)
            progress(1)
            return urls.map { folderDestination.appendingPathComponent($0.lastPathComponent) }
        } catch {
            try? FileManager.default.removeItem(at: tempFolder)
            throw error
        }
    }

    static func joinAudio(_ sources: [URL], progress: @escaping @Sendable (Double) -> Void) async throws -> URL {
        guard let first = sources.first, sources.count > 1 else { throw MediaError.unsupported("Choose at least two sound files to join.") }
        let result = try await siblingResult(of: first, suffix: "joined", ext: "m4a") { temp in
            try await AudioConverter.join(sources, output: temp, progress: progress)
        }
        return result.url
    }

    static func speedAudio(_ source: URL, speed: Double, progress: @escaping @Sendable (Double) -> Void) async throws -> URL {
        guard speed >= 0.5, speed <= 2 else { throw MediaError.unsupported("Speed must be between 0.5× and 2×.") }
        let result = try await siblingResult(of: source, suffix: "\(String(format: "%g", speed))x", ext: "m4a") { temp in
            try await AudioConverter.speed(input: source, output: temp, speed: speed, progress: progress)
        }
        return result.url
    }

    static func validate(range: ClosedRange<Double>, duration: Double) throws {
        guard range.lowerBound >= 0, range.upperBound > range.lowerBound + 0.05, range.upperBound <= duration + 0.05 else {
            throw MediaError.invalidTimeRange
        }
    }

    private static func resizedDisplaySize(probe: MediaProbe, maxLongSide: CGFloat?) -> CGSize {
        guard let maxLongSide else { return probe.displaySize }
        let longest = max(probe.displaySize.width, probe.displaySize.height)
        guard longest > maxLongSide, longest > 0 else { return probe.displaySize }
        let scale = maxLongSide / longest
        return CGSize(width: probe.displaySize.width * scale, height: probe.displaySize.height * scale)
    }
}
