import AVFoundation
import Foundation

/// The sound format a track is decoded to and written from. Every audio path uses this, so the limits live in one place.
struct SoundFormat {
    var sampleRate = 44_100.0
    var channels = 2
    var layout: Data?
    var bitDepth = 16

    /// Joined tracks carry one description per part. Taking the best of them stops a voice memo from downgrading the rest.
    static func load(_ track: AVAssetTrack) async throws -> SoundFormat {
        var best = SoundFormat(sampleRate: 0, channels: 0)
        for description in try await track.load(.formatDescriptions) {
            guard let stream = CMAudioFormatDescriptionGetStreamBasicDescription(description)?.pointee else { continue }
            best.sampleRate = max(best.sampleRate, stream.mSampleRate)
            best.bitDepth = max(best.bitDepth, sourceBitDepth(stream) > 16 ? 24 : 16)
            if Int(stream.mChannelsPerFrame) > best.channels {
                best.channels = Int(stream.mChannelsPerFrame)
                var size = 0
                best.layout = CMAudioFormatDescriptionGetChannelLayout(description, sizeOut: &size).map { Data(bytes: $0, count: size) }
            }
        }
        if best.sampleRate <= 0 { best.sampleRate = 44_100 }
        if best.channels <= 0 { best.channels = 2 }
        // AVFoundation throws an uncatchable exception for more than two channels without a layout.
        if best.channels <= 2 || best.layout == nil { best = best.stereo }
        return best
    }

    private static func sourceBitDepth(_ stream: AudioStreamBasicDescription) -> Int {
        switch stream.mFormatID {
        case kAudioFormatLinearPCM: return Int(stream.mBitsPerChannel)
        case kAudioFormatAppleLossless, kAudioFormatFLAC:
            return stream.mFormatFlags == kAppleLosslessFormatFlag_16BitSourceData ? 16 : 24
        default: return 16
        }
    }

    private var stereo: SoundFormat {
        SoundFormat(sampleRate: sampleRate, channels: min(2, channels), layout: nil, bitDepth: bitDepth)
    }

    /// AAC goes up to 48 kHz and is written as mono or stereo.
    var forAAC: SoundFormat {
        var format = stereo
        let rates: [Double] = [8000, 11_025, 12_000, 16_000, 22_050, 24_000, 32_000, 44_100, 48_000]
        format.sampleRate = rates.first { $0 >= sampleRate } ?? 48_000
        return format
    }

    var readerSettings: [String: Any] {
        withLayout([
            AVFormatIDKey: kAudioFormatLinearPCM,
            AVSampleRateKey: sampleRate,
            AVNumberOfChannelsKey: channels,
            AVLinearPCMBitDepthKey: 32,
            AVLinearPCMIsFloatKey: true,
            AVLinearPCMIsBigEndianKey: false,
            AVLinearPCMIsNonInterleaved: false,
        ])
    }

    func pcmSettings(bigEndian: Bool) -> [String: Any] {
        withLayout([
            AVFormatIDKey: kAudioFormatLinearPCM,
            AVSampleRateKey: sampleRate,
            AVNumberOfChannelsKey: channels,
            AVLinearPCMBitDepthKey: bitDepth,
            AVLinearPCMIsFloatKey: false,
            AVLinearPCMIsBigEndianKey: bigEndian,
            AVLinearPCMIsNonInterleaved: false,
        ])
    }

    /// Call on a `forAAC` format.
    func aacSettings(bitrate: Int) -> [String: Any] {
        [
            AVFormatIDKey: kAudioFormatMPEG4AAC,
            AVSampleRateKey: sampleRate,
            AVNumberOfChannelsKey: channels,
            AVEncoderBitRateKey: allowedBitrate(bitrate),
        ]
    }

    /// The encoder rejects bitrates outside a list that depends on rate and channels: 24 kbps is the most for 8 kHz mono.
    func allowedBitrate(_ wanted: Int) -> Int {
        let allowed = aacBitrates
        return allowed.last { $0 <= wanted } ?? allowed.first ?? wanted
    }

    var aacBitrates: [Int] {
        guard let pcm = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: AVAudioChannelCount(channels)),
              let aac = AVAudioFormat(settings: [AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: sampleRate, AVNumberOfChannelsKey: channels]),
              let rates = AVAudioConverter(from: pcm, to: aac)?.applicableEncodeBitRates else { return [] }
        return rates.map(\.intValue).sorted()
    }

    private func withLayout(_ settings: [String: Any]) -> [String: Any] {
        guard let layout else { return settings }
        return settings.merging([AVChannelLayoutKey: layout]) { $1 }
    }
}

enum AudioConverter {
    static func convert(input: URL,
                        output: URL,
                        format: MediaFormat,
                        bitrate: Int = 128_000,
                        range: ClosedRange<Double>? = nil,
                        progress: @escaping @Sendable (Double) -> Void) async throws {
        if format == .flac {
            try await writeFLAC(input: input, output: output, range: range, progress: progress)
        } else {
            try await AudioExtractor.extract(asset: AVURLAsset(url: input), output: output, format: format, bitrate: bitrate, range: range, progress: progress)
        }
    }

    /// AVAssetWriter has no FLAC container, so this one goes through AVAudioFile. Memory stays bounded to one buffer.
    private static func writeFLAC(input: URL, output: URL, range: ClosedRange<Double>?, progress: @escaping @Sendable (Double) -> Void) async throws {
        guard let track = try await AVURLAsset(url: input).loadTracks(withMediaType: .audio).first else { throw MediaError.noAudioTrack }
        let bitDepth = try await SoundFormat.load(track).bitDepth
        let inputFile = try AVAudioFile(forReading: input)
        let format = inputFile.processingFormat
        let settings: [String: Any] = [
            AVFormatIDKey: kAudioFormatFLAC,
            AVSampleRateKey: format.sampleRate,
            AVNumberOfChannelsKey: Int(format.channelCount),
            AVLinearPCMBitDepthKey: bitDepth,
        ]
        let outputFile = try AVAudioFile(forWriting: output, settings: settings, commonFormat: format.commonFormat, interleaved: format.isInterleaved)
        var start: AVAudioFramePosition = 0
        var end = inputFile.length
        if let range {
            start = max(0, AVAudioFramePosition((range.lowerBound * format.sampleRate).rounded()))
            end = min(end, AVAudioFramePosition((range.upperBound * format.sampleRate).rounded()))
        }
        guard end > start else { throw MediaError.invalidTimeRange }
        inputFile.framePosition = start
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 65_536) else {
            throw MediaError.unsupported("Could not allocate the sound buffer.")
        }
        while inputFile.framePosition < end {
            try checkedCancellation()
            try inputFile.read(into: buffer, frameCount: AVAudioFrameCount(min(65_536, end - inputFile.framePosition)))
            if buffer.frameLength == 0 { break }
            try outputFile.write(from: buffer)
            progress(Double(inputFile.framePosition - start) / Double(end - start))
        }
    }

    static func speed(input: URL, output: URL, speed: Double, progress: @escaping @Sendable (Double) -> Void) async throws {
        let asset = AVURLAsset(url: input)
        let length = try await asset.load(.duration).seconds / speed
        let composition = try await VideoCompositionBuilder.editComposition(for: asset, speed: speed, includeVideo: false)
        try await AudioExtractor.extract(asset: composition, output: output, format: .m4a, bitrate: 192_000, range: 0...length, progress: progress)
    }

    static func join(_ urls: [URL], output: URL, progress: @escaping @Sendable (Double) -> Void) async throws {
        let composition = AVMutableComposition()
        guard let track = composition.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid) else {
            throw MediaError.unsupported("Could not build the sound edit.")
        }
        var cursor = CMTime.zero
        for url in urls {
            let asset = AVURLAsset(url: url)
            guard let audio = try await asset.loadTracks(withMediaType: .audio).first else { throw MediaError.noAudioTrack }
            let duration = try await asset.load(.duration)
            try track.insertTimeRange(CMTimeRange(start: .zero, duration: duration), of: audio, at: cursor)
            cursor = cursor + duration
        }
        try await AudioExtractor.extract(asset: composition, output: output, format: .m4a, bitrate: 192_000, progress: progress)
    }
}

enum AudioExtractor {
    /// Decodes the first sound track and writes it as M4A, WAV or AIFF.
    static func extract(asset: AVAsset,
                        output: URL,
                        format: MediaFormat,
                        bitrate: Int = 128_000,
                        range: ClosedRange<Double>? = nil,
                        progress: @escaping @Sendable (Double) -> Void) async throws {
        guard format.isAudio, let fileType = format.avFileType else {
            throw MediaError.unsupported("Sound can be written as M4A, WAV or AIFF.")
        }
        guard let track = try await asset.loadTracks(withMediaType: .audio).first else { throw MediaError.noAudioTrack }
        let source = try await SoundFormat.load(track)
        let sound = format == .m4a ? source.forAAC : source
        let settings = format == .m4a ? sound.aacSettings(bitrate: bitrate) : sound.pcmSettings(bigEndian: format == .aiff)
        let whole = CMTimeRange(start: .zero, duration: try await asset.load(.duration))
        let timeRange = range.map {
            CMTimeRange(start: CMTime(seconds: $0.lowerBound, preferredTimescale: 48_000), end: CMTime(seconds: $0.upperBound, preferredTimescale: 48_000)).intersection(whole)
        } ?? whole
        guard timeRange.duration.seconds > 0 else { throw MediaError.invalidTimeRange }

        let reader = try AVAssetReader(asset: asset)
        // Reads past the end and stops there itself, so the time stretcher's tail is not cut short.
        reader.timeRange = CMTimeRange(start: timeRange.start, end: whole.end)
        let readerOutput = AVAssetReaderTrackOutput(track: track, outputSettings: sound.readerSettings)
        readerOutput.alwaysCopiesSampleData = false
        readerOutput.audioTimePitchAlgorithm = .spectral
        guard reader.canAdd(readerOutput) else { throw MediaError.unsupported("Could not decode the sound track.") }
        reader.add(readerOutput)

        let writer = try AVAssetWriter(outputURL: output, fileType: fileType)
        guard writer.canApply(outputSettings: settings, forMediaType: .audio) else {
            throw MediaError.unsupported("The sound settings are not supported for this output.")
        }
        let input = AVAssetWriterInput(mediaType: .audio, outputSettings: settings)
        input.expectsMediaDataInRealTime = false
        writer.add(input)
        guard reader.startReading() else { throw reader.error ?? MediaError.unsupported("Could not read the sound track.") }
        defer { reader.cancelReading() }
        guard writer.startWriting() else { throw writer.error ?? MediaError.unsupported("Could not start writing the sound file.") }
        writer.startSession(atSourceTime: timeRange.start)

        do {
            while let sample = try readerOutput.copyNextSampleBuffer()?.cut(at: timeRange.end) {
                try await input.waitUntilReady(writer)
                guard input.append(sample) else { throw writer.error ?? MediaError.unsupported("Could not encode the sound file.") }
                let end = CMSampleBufferGetPresentationTimeStamp(sample) + CMSampleBufferGetDuration(sample) - timeRange.start
                progress(min(0.999, max(0, end.seconds / timeRange.duration.seconds)))
            }
            if reader.status == .failed { throw reader.error ?? MediaError.unsupported("Could not decode the sound track.") }
            input.markAsFinished()
            writer.endSession(atSourceTime: timeRange.end)
            await writer.finishWriting()
            guard writer.status == .completed else { throw writer.error ?? MediaError.unsupported("Could not finish the sound file.") }
            progress(1)
        } catch {
            writer.cancelWriting()
            throw error
        }
    }
}

extension CMSampleBuffer {
    /// Uncompressed sound arrives in chunks that can run past `end`. Nil when nothing of this one is left.
    func cut(at end: CMTime) throws -> CMSampleBuffer? {
        guard let rate = formatDescription?.audioStreamBasicDescription?.mSampleRate else { return self }
        let frames = Int(((end - presentationTimeStamp).seconds * rate).rounded())
        if frames >= numSamples { return self }
        return frames > 0 ? try CMSampleBuffer(copying: self, forRange: 0..<frames) : nil
    }
}

extension AVAssetWriterInput {
    /// A failed writer never becomes ready again, so waiting has to watch for that as well as for Cancel.
    func waitUntilReady(_ writer: AVAssetWriter) async throws {
        try checkedCancellation()
        while !isReadyForMoreMediaData {
            guard writer.status == .writing else { throw writer.error ?? MediaError.unsupported("The file could not be written.") }
            try await Task.sleep(nanoseconds: 2_000_000)
        }
    }
}
