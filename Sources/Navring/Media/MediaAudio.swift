import AVFoundation
import Foundation

struct AudioConvertOptions {
    var format: MediaFormat
    var bitrate: Int = 128_000
    var timeRange: ClosedRange<Double>? = nil
}

enum AudioConverter {
    static func outputSettings(format: MediaFormat, sampleRate: Double, channels: Int, bitrate: Int) throws -> [String: Any] {
        switch format {
        case .m4a:
            return [
                AVFormatIDKey: kAudioFormatMPEG4AAC,
                AVSampleRateKey: sampleRate,
                AVNumberOfChannelsKey: channels,
                AVEncoderBitRateKey: max(48_000, bitrate),
            ]
        case .wav:
            return [
                AVFormatIDKey: kAudioFormatLinearPCM,
                AVSampleRateKey: sampleRate,
                AVNumberOfChannelsKey: channels,
                AVLinearPCMBitDepthKey: 16,
                AVLinearPCMIsFloatKey: false,
                AVLinearPCMIsBigEndianKey: false,
                AVLinearPCMIsNonInterleaved: false,
            ]
        case .aiff:
            return [
                AVFormatIDKey: kAudioFormatLinearPCM,
                AVSampleRateKey: sampleRate,
                AVNumberOfChannelsKey: channels,
                AVLinearPCMBitDepthKey: 16,
                AVLinearPCMIsFloatKey: false,
                AVLinearPCMIsBigEndianKey: true,
                AVLinearPCMIsNonInterleaved: false,
            ]
        case .flac:
            return [
                AVFormatIDKey: kAudioFormatFLAC,
                AVSampleRateKey: sampleRate,
                AVNumberOfChannelsKey: channels,
                AVLinearPCMBitDepthKey: 24,
            ]
        case .mp4, .mov, .gif:
            throw MediaError.unsupported("Choose a sound format.")
        }
    }

    /// Chunked AVAudioFile conversion. FLAC and AIFF use the same system codecs, while memory stays bounded to one buffer.
    static func convert(input: URL, output: URL, options: AudioConvertOptions, progress: @escaping @Sendable (Double) -> Void) async throws {
        try? FileManager.default.removeItem(at: output)
        let encodedURL = options.format == .m4a ? Output.temporary(ext: "m4a") : output
        defer {
            if encodedURL != output { try? FileManager.default.removeItem(at: encodedURL) }
        }
        do {
            try writeConverted(input: input, output: encodedURL, options: options, progress: progress)
            if options.format == .m4a {
                progress(0.82)
                try await MediaExporter.export(asset: AVURLAsset(url: encodedURL), to: output, fileType: .m4a, progress: { value in
                    progress(0.82 + value * 0.18)
                })
                progress(1)
            }
        } catch {
            try? FileManager.default.removeItem(at: output)
            throw error
        }
    }

    private static func writeConverted(input: URL, output: URL, options: AudioConvertOptions, progress: @escaping @Sendable (Double) -> Void) throws {
        let inputFile = try AVAudioFile(forReading: input)
        let inputFormat = inputFile.processingFormat
        let settings = try outputSettings(format: options.format, sampleRate: inputFormat.sampleRate, channels: Int(inputFormat.channelCount), bitrate: options.bitrate)
        try? FileManager.default.removeItem(at: output)
        let outputFile = try AVAudioFile(forWriting: output, settings: settings, commonFormat: inputFormat.commonFormat, interleaved: inputFormat.isInterleaved)

        let totalFrames = inputFile.length
        var startFrame: AVAudioFramePosition = 0
        var endFrame = totalFrames
        if let range = options.timeRange {
            startFrame = max(0, AVAudioFramePosition((range.lowerBound * inputFormat.sampleRate).rounded()))
            endFrame = min(totalFrames, AVAudioFramePosition((range.upperBound * inputFormat.sampleRate).rounded()))
        }
        guard endFrame > startFrame else { throw MediaError.invalidTimeRange }
        inputFile.framePosition = startFrame

        let capacity: AVAudioFrameCount = 65_536
        guard let buffer = AVAudioPCMBuffer(pcmFormat: inputFormat, frameCapacity: capacity) else {
            throw MediaError.unsupported("Could not allocate the sound buffer.")
        }

        let framesToWrite = endFrame - startFrame
        var written: AVAudioFramePosition = 0
        let outputProcessingFormat = outputFile.processingFormat
        guard let formatConverter = AVAudioConverter(from: inputFormat, to: outputProcessingFormat) else {
            throw MediaError.unsupported("Could not convert the sound format.")
        }
        let progressScale = options.format == .m4a ? 0.8 : 1.0
        do {
            while inputFile.framePosition < endFrame {
                try checkedCancellation()
                let remaining = AVAudioFrameCount(min(AVAudioFramePosition(capacity), endFrame - inputFile.framePosition))
                buffer.frameLength = remaining
                try inputFile.read(into: buffer, frameCount: remaining)
                if buffer.frameLength == 0 { break }

                let outputCapacity = AVAudioFrameCount((Double(buffer.frameLength) * outputProcessingFormat.sampleRate / inputFormat.sampleRate).rounded(.up))
                guard let converted = AVAudioPCMBuffer(pcmFormat: outputProcessingFormat, frameCapacity: outputCapacity) else {
                    throw MediaError.unsupported("Could not allocate the conversion buffer.")
                }
                var conversionError: NSError?
                var inputSupplied = false
                let status = formatConverter.convert(to: converted, error: &conversionError) { _, outStatus in
                    if inputSupplied {
                        outStatus.pointee = .endOfStream
                        return nil
                    }
                    inputSupplied = true
                    outStatus.pointee = .haveData
                    return buffer
                }
                if let conversionError { throw conversionError }
                guard status != .error, converted.frameLength > 0 else {
                    throw MediaError.unsupported("Could not convert the sound format.")
                }
                try outputFile.write(from: converted)
                written += AVAudioFramePosition(buffer.frameLength)
                progress(min(progressScale, Double(written) / Double(max(1, framesToWrite)) * progressScale))
            }
            progress(progressScale)
        } catch {
            try? FileManager.default.removeItem(at: output)
            throw error
        }
    }


    static func speed(input: URL, output: URL, speed: Double, bitrate: Int = 128_000, progress: @escaping @Sendable (Double) -> Void) async throws {
        try? FileManager.default.removeItem(at: output)
        let encodedURL = Output.temporary(ext: "m4a")
        defer { try? FileManager.default.removeItem(at: encodedURL) }
        do {
            try renderTimePitch(input: input, output: encodedURL, speed: speed, bitrate: bitrate, progress: progress)
            progress(0.82)
            try await MediaExporter.export(asset: AVURLAsset(url: encodedURL), to: output, fileType: .m4a, progress: { value in
                progress(0.82 + value * 0.18)
            })
            progress(1)
        } catch {
            try? FileManager.default.removeItem(at: output)
            throw error
        }
    }

    private static func renderTimePitch(input: URL, output: URL, speed: Double, bitrate: Int, progress: @escaping @Sendable (Double) -> Void) throws {
        let inputFile = try AVAudioFile(forReading: input)
        let format = inputFile.processingFormat
        let settings = try outputSettings(format: .m4a, sampleRate: format.sampleRate, channels: Int(format.channelCount), bitrate: bitrate)
        try? FileManager.default.removeItem(at: output)
        let outputFile = try AVAudioFile(forWriting: output, settings: settings, commonFormat: format.commonFormat, interleaved: format.isInterleaved)
        guard outputFile.processingFormat.sampleRate == format.sampleRate,
              outputFile.processingFormat.channelCount == format.channelCount,
              outputFile.processingFormat.commonFormat == format.commonFormat else {
            throw MediaError.unsupported("Could not convert the sound format for speed processing.")
        }

        let engine = AVAudioEngine()
        let player = AVAudioPlayerNode()
        let timePitch = AVAudioUnitTimePitch()
        timePitch.rate = Float(speed)
        timePitch.pitch = 0
        engine.attach(player)
        engine.attach(timePitch)
        engine.connect(player, to: timePitch, format: format)
        engine.connect(timePitch, to: engine.mainMixerNode, format: format)
        player.scheduleFile(inputFile, at: nil)

        let maximumFrames: AVAudioFrameCount = 4096
        try engine.enableManualRenderingMode(.offline, format: format, maximumFrameCount: maximumFrames)
        try engine.start()
        player.play()
        defer {
            player.stop()
            engine.stop()
        }

        guard let buffer = AVAudioPCMBuffer(pcmFormat: engine.manualRenderingFormat, frameCapacity: engine.manualRenderingMaximumFrameCount) else {
            throw MediaError.unsupported("Could not allocate the speed processing buffer.")
        }
        let targetFrames = max(1, AVAudioFramePosition((Double(inputFile.length) / speed).rounded(.up)))
        var rendered: AVAudioFramePosition = 0
        do {
            while rendered < targetFrames {
                try checkedCancellation()
                let framesToRender = min(engine.manualRenderingMaximumFrameCount, AVAudioFrameCount(targetFrames - rendered))
                let status = try engine.renderOffline(framesToRender, to: buffer)
                switch status {
                case .success:
                    guard buffer.frameLength > 0 else { throw MediaError.unsupported("The speed render produced no sound.") }
                    try outputFile.write(from: buffer)
                    rendered += AVAudioFramePosition(buffer.frameLength)
                    progress(min(0.8, Double(rendered) / Double(targetFrames) * 0.8))
                case .insufficientDataFromInputNode:
                    throw MediaError.unsupported("The sound ended before the speed render finished.")
                case .cannotDoInCurrentContext:
                    throw MediaError.unsupported("The speed render could not run in the offline engine.")
                case .error:
                    throw MediaError.unsupported("The speed render failed.")
                @unknown default:
                    throw MediaError.unsupported("The speed render failed.")
                }
            }
            progress(0.8)
        } catch {
            try? FileManager.default.removeItem(at: output)
            throw error
        }
    }

    static func composition(urls: [URL]) async throws -> AVMutableComposition {
        let composition = AVMutableComposition()
        guard let track = composition.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid) else {
            throw MediaError.unsupported("Could not build the sound edit.")
        }
        var cursor = CMTime.zero
        for url in urls {
            let asset = AVURLAsset(url: url)
            let tracks = try await asset.load(.tracks)
            guard let audio = tracks.first(where: { $0.mediaType == .audio }) else { throw MediaError.noAudioTrack }
            let duration = try await asset.load(.duration)
            try track.insertTimeRange(CMTimeRange(start: .zero, duration: duration), of: audio, at: cursor)
            cursor = cursor + duration
        }
        return composition
    }

    static func exportComposition(_ composition: AVAsset, to output: URL, format: MediaFormat, progress: @escaping @Sendable (Double) -> Void) async throws {
        guard let fileType = format.avFileType else {
            throw MediaError.unsupported("FLAC cannot be written by the container exporter; use Convert instead.")
        }
        let preset = format == .m4a ? AVAssetExportPresetAppleM4A : AVAssetExportPresetPassthrough
        try await MediaExporter.export(asset: composition, to: output, fileType: fileType, preset: preset, progress: progress)
    }
}

private struct AudioSendableBox<T>: @unchecked Sendable {
    let value: T
    init(_ value: T) { self.value = value }
}

enum AudioExtractor {
    /// Decodes the sound track once and writes it explicitly. Used for video → sound and precise sound edits.
    static func extract(asset: AVAsset,
                        output: URL,
                        format: MediaFormat,
                        bitrate: Int = 128_000,
                        progress: @escaping @Sendable (Double) -> Void) async throws {
        guard format == .m4a || format == .wav || format == .aiff else {
            throw MediaError.unsupported("Sound from video can be written as M4A, WAV or AIFF.")
        }
        guard let fileType = format.avFileType else { throw MediaError.unsupported("Unsupported sound format.") }
        let tracks = try await asset.load(.tracks)
        guard let track = tracks.first(where: { $0.mediaType == .audio }) else { throw MediaError.noAudioTrack }
        let duration = try await asset.load(.duration)
        let descriptions = (try? await track.load(.formatDescriptions)) ?? []
        var sampleRate = 44100.0
        var channels = 2
        if let first = descriptions.first, let stream = CMAudioFormatDescriptionGetStreamBasicDescription(first)?.pointee {
            sampleRate = stream.mSampleRate > 0 ? stream.mSampleRate : sampleRate
            channels = stream.mChannelsPerFrame > 0 ? Int(stream.mChannelsPerFrame) : channels
        }

        let settings: [String: Any]
        if format == .m4a {
            settings = [
                AVFormatIDKey: kAudioFormatMPEG4AAC,
                AVSampleRateKey: sampleRate,
                AVNumberOfChannelsKey: channels,
                AVEncoderBitRateKey: max(48_000, bitrate),
            ]
        } else {
            settings = [
                AVFormatIDKey: kAudioFormatLinearPCM,
                AVSampleRateKey: sampleRate,
                AVNumberOfChannelsKey: channels,
                AVLinearPCMBitDepthKey: 16,
                AVLinearPCMIsFloatKey: false,
                AVLinearPCMIsBigEndianKey: format == .aiff,
                AVLinearPCMIsNonInterleaved: false,
            ]
        }

        let reader = try AVAssetReader(asset: asset)
        let readerOutput = AVAssetReaderTrackOutput(track: track, outputSettings: [AVFormatIDKey: kAudioFormatLinearPCM])
        readerOutput.alwaysCopiesSampleData = false
        readerOutput.audioTimePitchAlgorithm = .spectral
        guard reader.canAdd(readerOutput) else { throw MediaError.unsupported("Could not decode the sound track.") }
        reader.add(readerOutput)

        try? FileManager.default.removeItem(at: output)
        let writer = try AVAssetWriter(outputURL: output, fileType: fileType)
        let input = AVAssetWriterInput(mediaType: .audio, outputSettings: settings)
        input.expectsMediaDataInRealTime = false
        guard writer.canAdd(input) else { throw MediaError.unsupported("The sound settings are not supported for this output.") }
        writer.add(input)
        guard writer.startWriting() else { throw writer.error ?? MediaError.unsupported("Could not start writing the sound file.") }
        writer.startSession(atSourceTime: .zero)
        guard reader.startReading() else { throw reader.error ?? MediaError.unsupported("Could not read the sound track.") }

        do {
            while let sample = readerOutput.copyNextSampleBuffer() {
                try checkedCancellation()
                while !input.isReadyForMoreMediaData {
                    if Task.isCancelled { throw CancellationError() }
                    try? await Task.sleep(nanoseconds: 2_000_000)
                }
                if !input.append(sample) { throw MediaError.unsupported("Could not encode the sound file.") }
                let end = CMSampleBufferGetPresentationTimeStamp(sample) + CMSampleBufferGetDuration(sample)
                progress(min(0.999, end.seconds / max(0.001, duration.seconds)))
            }
            if reader.status == .failed { throw reader.error ?? MediaError.unsupported("Could not decode the sound track.") }
            input.markAsFinished()
            try await finishWriting(writer)
            progress(1)
        } catch {
            reader.cancelReading()
            writer.cancelWriting()
            try? FileManager.default.removeItem(at: output)
            throw error
        }
        reader.cancelReading()
    }

    private static func finishWriting(_ writer: AVAssetWriter) async throws {
        let boxed = AudioSendableBox(writer)
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            boxed.value.finishWriting {
                if boxed.value.status == .completed {
                    continuation.resume()
                } else if boxed.value.status == .cancelled {
                    continuation.resume(throwing: CancellationError())
                } else {
                    continuation.resume(throwing: boxed.value.error ?? MediaError.unsupported("Could not finish the sound file."))
                }
            }
        }
    }
}
