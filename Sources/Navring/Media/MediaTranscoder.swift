import AVFoundation
import CoreImage
import CoreMedia
import CoreVideo
import Foundation

private struct SendableBox<T>: @unchecked Sendable {
    let value: T
    init(_ value: T) { self.value = value }
}

struct VideoTranscodeOptions {
    var codec: AVVideoCodecType = .h264
    var videoBitrate: Int = 4_000_000
    var audioBitrate: Int = 128_000
    var maxLongSide: CGFloat? = nil
    var includeAudio = true
    var videoComposition: AVVideoComposition? = nil
    var renderSize: CGSize? = nil
    var outputTransform: CGAffineTransform? = nil
    var fillFrameRate: Double? = nil
    /// Where to stop, when the asset runs on past the part to save.
    var duration: CMTime? = nil
}

enum MediaExporter {
    /// Uses the system's container copier when the codecs can move across unchanged. This keeps quality and is fast.
    static func export(asset: AVAsset,
                       to output: URL,
                       fileType: AVFileType,
                       preset: String = AVAssetExportPresetPassthrough,
                       timeRange: CMTimeRange? = nil,
                       progress: @escaping @Sendable (Double) -> Void) async throws {
        guard let session = AVAssetExportSession(asset: asset, presetName: preset) else {
            throw MediaError.unsupported("This file cannot be exported as \(fileType.rawValue).")
        }
        session.outputURL = output
        session.outputFileType = fileType
        session.shouldOptimizeForNetworkUse = true
        if let timeRange { session.timeRange = timeRange }
        session.audioTimePitchAlgorithm = .spectral

        let boxedSession = SendableBox(session)
        let reporter = Task {
            while !Task.isCancelled {
                if boxedSession.value.status == .exporting || boxedSession.value.status == .waiting { progress(Double(boxedSession.value.progress)) }
                if boxedSession.value.status == .completed || boxedSession.value.status == .failed || boxedSession.value.status == .cancelled { break }
                try? await Task.sleep(nanoseconds: 80_000_000)
            }
        }
        defer { reporter.cancel() }

        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
                boxedSession.value.exportAsynchronously {
                    switch boxedSession.value.status {
                    case .completed:
                        progress(1)
                        continuation.resume()
                    case .cancelled:
                        continuation.resume(throwing: CancellationError())
                    case .failed:
                        continuation.resume(throwing: boxedSession.value.error ?? MediaError.unsupported("The export failed."))
                    default:
                        continuation.resume(throwing: MediaError.unsupported("The export did not finish."))
                    }
                }
            }
        } onCancel: {
            boxedSession.value.cancelExport()
        }
    }

    static func canPassthrough(_ probe: MediaProbe, as format: MediaFormat) -> Bool {
        let video = probe.videoCodec.lowercased().trimmingCharacters(in: .whitespaces)
        let audio = probe.audioCodec.lowercased().trimmingCharacters(in: .whitespaces)
        let videoOK: Bool
        let audioOK = !probe.hasAudio || (["mp4a", "aac", "alac", "ac-3"].contains(audio)
            // Players outside QuickTime cannot open uncompressed sound in an MP4.
            || (format == .mov && ["lpcm", "sowt", "twos", "in24"].contains(audio)))
        if !probe.hasVideo { return format.isAudio || format.isVideoContainer }
        switch format {
        case .mov:
            videoOK = ["avc1", "hvc1", "hev1", "apch", "apcn", "apcs", "apco", "ap4h", "ap4x"].contains(video)
        case .mp4:
            videoOK = ["avc1", "hvc1", "hev1"].contains(video)
        default:
            return false
        }
        return videoOK && audioOK
    }
}

enum VideoTranscoder {
    private static let bt709 = [
        AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_709_2,
        AVVideoTransferFunctionKey: AVVideoTransferFunction_ITU_R_709_2,
        AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_709_2,
    ]

    static func transcode(asset: AVAsset,
                          to output: URL,
                          fileType: AVFileType,
                          options: VideoTranscodeOptions,
                          progress: @escaping @Sendable (Double) -> Void) async throws {
        guard let videoTrack = try await asset.loadTracks(withMediaType: .video).first else { throw MediaError.noVideoTrack }
        var audioTrack = options.includeAudio ? try await asset.loadTracks(withMediaType: .audio).first : nil
        // A sound track with nothing in it would leave the writer waiting for sound forever.
        if let track = audioTrack, try await track.load(.timeRange).duration.seconds <= 0 { audioTrack = nil }
        let assetDuration = try await asset.load(.duration)
        let duration = options.duration ?? assetDuration
        guard duration.seconds > 0 else { throw MediaError.invalidTimeRange }

        let natural = try await videoTrack.load(.naturalSize)
        let preferred = try await videoTrack.load(.preferredTransform)
        let sourceFPS = Double(try await videoTrack.load(.nominalFrameRate))
        let fps = max(1, sourceFPS > 0 ? sourceFPS : 30)
        let source = colorProperties(from: try await videoTrack.load(.formatDescriptions).first)
        // Frames are 8-bit, too coarse for HDR, so HDR is converted to standard range and labelled as such.
        let isHDR = [AVVideoTransferFunction_ITU_R_2100_HLG, AVVideoTransferFunction_SMPTE_ST_2084_PQ].contains(source[AVVideoTransferFunctionKey])
        let color = isHDR ? bt709 : source
        let composition = options.videoComposition?.mutableCopy() as? AVMutableVideoComposition
        if isHDR, let composition {
            composition.colorPrimaries = color[AVVideoColorPrimariesKey]
            composition.colorTransferFunction = color[AVVideoTransferFunctionKey]
            composition.colorYCbCrMatrix = color[AVVideoYCbCrMatrixKey]
        }

        var targetSize = composition == nil ? natural : (options.renderSize ?? natural)
        if composition == nil, let longSide = options.maxLongSide {
            let scale = min(1, longSide / max(1, targetSize.width, targetSize.height))
            targetSize = CGSize(width: targetSize.width * scale, height: targetSize.height * scale)
        }
        targetSize = evenSize(targetSize)

        let videoSettings: [String: Any] = [
            AVVideoCodecKey: options.codec.rawValue,
            AVVideoWidthKey: Int(targetSize.width),
            AVVideoHeightKey: Int(targetSize.height),
            AVVideoColorPropertiesKey: color,
            AVVideoCompressionPropertiesKey: [
                AVVideoAverageBitRateKey: max(100_000, options.videoBitrate),
                AVVideoMaxKeyFrameIntervalKey: max(1, Int((fps * 2).rounded())),
                AVVideoExpectedSourceFrameRateKey: max(1, Int(fps.rounded())),
            ],
        ]

        let writer = try AVAssetWriter(outputURL: output, fileType: fileType)
        writer.shouldOptimizeForNetworkUse = true
        guard writer.canApply(outputSettings: videoSettings, forMediaType: .video) else {
            throw MediaError.unsupported("The video settings are not supported for this output.")
        }
        let videoInput = AVAssetWriterInput(mediaType: .video, outputSettings: videoSettings)
        videoInput.expectsMediaDataInRealTime = false
        videoInput.transform = options.outputTransform ?? (composition == nil ? preferred : .identity)
        writer.add(videoInput)

        var audio: (track: AVAssetTrack, input: AVAssetWriterInput, format: SoundFormat)?
        if let audioTrack {
            let format = try await SoundFormat.load(audioTrack).forAAC
            let input = AVAssetWriterInput(mediaType: .audio, outputSettings: format.aacSettings(bitrate: options.audioBitrate))
            input.expectsMediaDataInRealTime = false
            guard writer.canAdd(input) else { throw MediaError.unsupported("The sound settings are not supported for this output.") }
            writer.add(input)
            audio = (audioTrack, input, format)
        }

        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: videoInput, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: Int(targetSize.width),
            kCVPixelBufferHeightKey as String: Int(targetSize.height),
        ])
        guard writer.startWriting() else { throw writer.error ?? MediaError.unsupported("Could not start writing the video.") }
        writer.startSession(atSourceTime: .zero)

        do {
            var producers: [() async throws -> Void] = [{
                try await writeVideo(asset: asset,
                                     track: videoTrack,
                                     writer: writer,
                                     input: videoInput,
                                     adaptor: adaptor,
                                     size: targetSize,
                                     composition: composition,
                                     convertTo: isHDR ? color : nil,
                                     duration: duration.seconds,
                                     fillFrameRate: options.fillFrameRate,
                                     progress: progress)
            }]
            if let audio {
                producers.append {
                    try await writeAudio(asset: asset, track: audio.track, writer: writer, input: audio.input, format: audio.format, until: duration)
                }
            }
            try await runTogether(producers)
            writer.endSession(atSourceTime: duration)
            await writer.finishWriting()
            guard writer.status == .completed else { throw writer.error ?? MediaError.unsupported("Could not finish the video file.") }
            progress(1)
        } catch {
            writer.cancelWriting()
            throw error
        }
    }

    /// Stops the others as soon as one fails. `waitForAll` would leave them waiting on a writer that never gets the missing track.
    static func runTogether(_ producers: [() async throws -> Void]) async throws {
        try await withThrowingTaskGroup(of: Void.self) { group in
            for producer in producers { group.addTask { try await producer() } }
            for try await _ in group {}
        }
    }

    private static func writeVideo(asset: AVAsset,
                                   track: AVAssetTrack,
                                   writer: AVAssetWriter,
                                   input: AVAssetWriterInput,
                                   adaptor: AVAssetWriterInputPixelBufferAdaptor,
                                   size: CGSize,
                                   composition: AVVideoComposition?,
                                   convertTo color: [String: String]?,
                                   duration: Double,
                                   fillFrameRate: Double?,
                                   progress: @escaping @Sendable (Double) -> Void) async throws {
        let reader = try AVAssetReader(asset: asset)
        var settings: [String: Any] = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA]
        let output: AVAssetReaderOutput
        if let composition {
            let compositionOutput = AVAssetReaderVideoCompositionOutput(videoTracks: [track], videoSettings: settings)
            compositionOutput.videoComposition = composition
            output = compositionOutput
        } else {
            if let color { settings[AVVideoColorPropertiesKey] = color }
            output = AVAssetReaderTrackOutput(track: track, outputSettings: settings)
        }
        output.alwaysCopiesSampleData = false
        guard reader.canAdd(output) else { throw MediaError.unsupported("Could not decode the video track.") }
        reader.add(output)
        guard reader.startReading() else { throw reader.error ?? MediaError.unsupported("Could not read the video track.") }
        defer { reader.cancelReading() }

        func append(_ frame: CVPixelBuffer, at time: CMTime) async throws {
            try await input.waitUntilReady(writer)
            guard adaptor.append(frame, withPresentationTime: time) else {
                throw writer.error ?? MediaError.unsupported("Could not encode the video track.")
            }
        }

        // Frames pass through untouched, so scaling must not colour-convert either.
        let context = CIContext(options: [.workingColorSpace: NSNull()])
        let interval = fillFrameRate.map { 1 / max(1, $0) }
        var held: (frame: CVPixelBuffer, time: CMTime)?
        /// Repeats the last frame so slowed-down video keeps its frame rate.
        func fill(until end: Double) async throws {
            guard let interval, let last = held else { return }
            let step = CMTime(seconds: interval, preferredTimescale: 60_000)
            var time = last.time + step
            while time.seconds < end - interval * 0.25 {
                try await append(last.frame, at: time)
                time = time + step
            }
        }

        while let sample = output.copyNextSampleBuffer() {
            var time = CMSampleBufferGetPresentationTimeStamp(sample)
            if time.seconds >= duration { break }
            guard let pixelBuffer = CMSampleBufferGetImageBuffer(sample) else { continue }
            if held == nil { time = snappingFirstFrameNoise(from: time) }
            if let held, time <= held.time { continue }
            let frame = try scaled(pixelBuffer, to: size, adaptor: adaptor, context: context)
            try await fill(until: time.seconds)
            try await append(frame, at: time)
            held = (frame, time)
            progress(min(0.999, time.seconds / duration))
        }
        if reader.status == .failed { throw reader.error ?? MediaError.unsupported("Could not decode the video track.") }
        try await fill(until: duration)
        input.markAsFinished()
    }

    /// Only a timestamp within one tick of its own timebase is rounding noise. Real sound-and-picture offsets stay.
    static func snappingFirstFrameNoise(from time: CMTime) -> CMTime {
        guard time.timescale > 0, abs(time.seconds) <= 1 / Double(time.timescale) + 1e-9 else { return time }
        return .zero
    }

    private static func scaled(_ source: CVPixelBuffer, to size: CGSize, adaptor: AVAssetWriterInputPixelBufferAdaptor, context: CIContext) throws -> CVPixelBuffer {
        let width = CGFloat(CVPixelBufferGetWidth(source)), height = CGFloat(CVPixelBufferGetHeight(source))
        if width == size.width, height == size.height { return source }
        var created: CVPixelBuffer?
        if let pool = adaptor.pixelBufferPool { CVPixelBufferPoolCreatePixelBuffer(kCFAllocatorDefault, pool, &created) }
        guard let output = created else { throw MediaError.unsupported("Could not resize the video frames.") }
        let image = CIImage(cvPixelBuffer: source, options: [.colorSpace: NSNull()])
            .clampedToExtent()
            .transformed(by: CGAffineTransform(scaleX: size.width / width, y: size.height / height))
        context.render(image, to: output, bounds: CGRect(origin: .zero, size: size), colorSpace: nil)
        CVBufferPropagateAttachments(source, output)
        return output
    }

    private static func writeAudio(asset: AVAsset, track: AVAssetTrack, writer: AVAssetWriter, input: AVAssetWriterInput, format: SoundFormat, until end: CMTime) async throws {
        let reader = try AVAssetReader(asset: asset)
        let output = AVAssetReaderTrackOutput(track: track, outputSettings: format.readerSettings)
        output.alwaysCopiesSampleData = false
        output.audioTimePitchAlgorithm = .spectral
        guard reader.canAdd(output) else { throw MediaError.unsupported("Could not decode the sound track.") }
        reader.add(output)
        guard reader.startReading() else { throw reader.error ?? MediaError.unsupported("Could not read the sound track.") }
        defer { reader.cancelReading() }
        while let sample = try output.copyNextSampleBuffer()?.cut(at: end) {
            try await input.waitUntilReady(writer)
            guard input.append(sample) else { throw writer.error ?? MediaError.unsupported("Could not encode the sound track.") }
        }
        if reader.status == .failed { throw reader.error ?? MediaError.unsupported("Could not decode the sound track.") }
        input.markAsFinished()
    }

    private static func colorProperties(from description: CMFormatDescription?) -> [String: String] {
        let extensions = description.flatMap { CMFormatDescriptionGetExtensions($0) as? [String: Any] } ?? [:]
        func value(_ key: CFString, _ fallback: String) -> String { extensions[key as String] as? String ?? bt709[fallback]! }
        return [
            AVVideoColorPrimariesKey: value(kCMFormatDescriptionExtension_ColorPrimaries, AVVideoColorPrimariesKey),
            AVVideoTransferFunctionKey: value(kCMFormatDescriptionExtension_TransferFunction, AVVideoTransferFunctionKey),
            AVVideoYCbCrMatrixKey: value(kCMFormatDescriptionExtension_YCbCrMatrix, AVVideoYCbCrMatrixKey),
        ]
    }
}
