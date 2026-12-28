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
        let audioOK = !probe.hasAudio || ["mp4a", "aac", "alac", "lpcm", "sowt", "twos", "ac-3"].contains(audio)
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
    static func transcode(asset: AVAsset,
                          to output: URL,
                          fileType: AVFileType,
                          options: VideoTranscodeOptions,
                          progress: @escaping @Sendable (Double) -> Void) async throws {
        let tracks = try await asset.load(.tracks)
        guard let videoTrack = tracks.first(where: { $0.mediaType == .video }) else { throw MediaError.noVideoTrack }
        let audioTrack = options.includeAudio ? tracks.first(where: { $0.mediaType == .audio }) : nil
        let duration = try await asset.load(.duration)
        guard duration.seconds > 0 else { throw MediaError.invalidTimeRange }

        let natural = (try? await videoTrack.load(.naturalSize)) ?? .zero
        let preferred = (try? await videoTrack.load(.preferredTransform)) ?? .identity
        let sourceFPS = Double((try? await videoTrack.load(.nominalFrameRate)) ?? 0)
        let fps = max(1, sourceFPS > 0 ? sourceFPS : 30)
        let descriptions = (try? await videoTrack.load(.formatDescriptions)) ?? []
        let composited = options.videoComposition != nil
        var targetSize = composited ? (options.renderSize ?? natural) : natural
        if !composited, let longSide = options.maxLongSide {
            let longest = max(targetSize.width, targetSize.height)
            if longest > longSide, longest > 0 {
                let scale = longSide / longest
                targetSize = CGSize(width: targetSize.width * scale, height: targetSize.height * scale)
            }
        }
        targetSize = evenSize(targetSize)

        let compression: [String: Any] = [
            AVVideoAverageBitRateKey: max(100_000, options.videoBitrate),
            AVVideoMaxKeyFrameIntervalKey: max(1, Int((fps * 2).rounded())),
            AVVideoExpectedSourceFrameRateKey: max(1, Int(fps.rounded())),
        ]
        var videoSettings: [String: Any] = [
            AVVideoCodecKey: options.codec.rawValue,
            AVVideoWidthKey: Int(targetSize.width),
            AVVideoHeightKey: Int(targetSize.height),
            AVVideoCompressionPropertiesKey: compression,
        ]
        if let color = colorProperties(from: descriptions.first) { videoSettings[AVVideoColorPropertiesKey] = color }

        try? FileManager.default.removeItem(at: output)
        let writer = try AVAssetWriter(outputURL: output, fileType: fileType)
        writer.shouldOptimizeForNetworkUse = true
        let videoInput = AVAssetWriterInput(mediaType: .video, outputSettings: videoSettings)
        videoInput.expectsMediaDataInRealTime = false
        if let outputTransform = options.outputTransform {
            videoInput.transform = outputTransform
        } else if !composited {
            videoInput.transform = preferred
        }
        guard writer.canAdd(videoInput) else { throw MediaError.unsupported("The video settings are not supported for this output.") }
        writer.add(videoInput)

        var audioInput: AVAssetWriterInput?
        if audioTrack != nil {
            let audioSettings = try await audioOutputSettings(for: audioTrack!, bitrate: options.audioBitrate)
            let input = AVAssetWriterInput(mediaType: .audio, outputSettings: audioSettings)
            input.expectsMediaDataInRealTime = false
            if writer.canAdd(input) {
                writer.add(input)
                audioInput = input
            }
        }

        let videoAdaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: videoInput, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: Int(targetSize.width),
            kCVPixelBufferHeightKey as String: Int(targetSize.height),
        ])
        guard writer.startWriting() else { throw writer.error ?? MediaError.unsupported("Could not start writing the video.") }
        writer.startSession(atSourceTime: .zero)

        do {
            let videoWeight = audioInput == nil ? 1.0 : 0.82
            if let audioTrack, let audioInput {
                try await withThrowingTaskGroup(of: Void.self) { group in
                    group.addTask {
                        try await writeVideo(asset: asset,
                                             track: videoTrack,
                                             outputWidth: targetSize.width,
                                             outputHeight: targetSize.height,
                                             input: videoInput,
                                             adaptor: videoAdaptor,
                                             composition: options.videoComposition,
                                             duration: duration.seconds,
                                             fillFrameRate: options.fillFrameRate,
                                             progressScale: videoWeight,
                                             progress: progress)
                    }
                    group.addTask {
                        try await writeAudio(asset: asset,
                                             track: audioTrack,
                                             input: audioInput,
                                             duration: duration.seconds,
                                             progressOffset: videoWeight,
                                             progressScale: 1 - videoWeight,
                                             progress: progress)
                    }
                    try await group.waitForAll()
                }
            } else {
                try await writeVideo(asset: asset,
                                     track: videoTrack,
                                     outputWidth: targetSize.width,
                                     outputHeight: targetSize.height,
                                     input: videoInput,
                                     adaptor: videoAdaptor,
                                     composition: options.videoComposition,
                                     duration: duration.seconds,
                                     fillFrameRate: options.fillFrameRate,
                                     progressScale: videoWeight,
                                     progress: progress)
            }
            try await finish(writer)
            progress(1)
        } catch {
            writer.cancelWriting()
            try? FileManager.default.removeItem(at: output)
            throw error
        }
    }

    private static func writeVideo(asset: AVAsset,
                                   track: AVAssetTrack,
                                   outputWidth: CGFloat,
                                   outputHeight: CGFloat,
                                   input: AVAssetWriterInput,
                                   adaptor: AVAssetWriterInputPixelBufferAdaptor,
                                   composition: AVVideoComposition?,
                                   duration: Double,
                                   fillFrameRate: Double?,
                                   progressScale: Double,
                                   progress: @escaping @Sendable (Double) -> Void) async throws {
        let reader = try AVAssetReader(asset: asset)
        let settings: [String: Any] = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA]
        let output: AVAssetReaderOutput
        if let composition {
            let compositionOutput = AVAssetReaderVideoCompositionOutput(videoTracks: [track], videoSettings: settings)
            compositionOutput.videoComposition = composition
            output = compositionOutput
        } else {
            output = AVAssetReaderTrackOutput(track: track, outputSettings: settings)
        }
        output.alwaysCopiesSampleData = false
        guard reader.canAdd(output) else { throw MediaError.unsupported("Could not decode the video track.") }
        reader.add(output)
        guard reader.startReading() else { throw reader.error ?? MediaError.unsupported("Could not read the video track.") }

        let ciContext = CIContext()
        var firstPTS: CMTime?
        let fillInterval = fillFrameRate.map { 1 / max(1, $0) }
        var heldFrame: CVPixelBuffer?
        var heldPTS = CMTime.zero
        defer { reader.cancelReading() }
        while true {
            try checkedCancellation()
            guard let sample = output.copyNextSampleBuffer() else { break }
            guard let pixelBuffer = CMSampleBufferGetImageBuffer(sample) else { continue }
            let pts = CMSampleBufferGetPresentationTimeStamp(sample)
            if firstPTS == nil { firstPTS = pts }
            var localPTS = CMTimeSubtract(pts, firstPTS ?? .zero)
            if localPTS < .zero { localPTS = .zero }
            while !input.isReadyForMoreMediaData {
                if Task.isCancelled { throw CancellationError() }
                try? await Task.sleep(nanoseconds: 2_000_000)
            }
            let frame = try scaledPixelBuffer(pixelBuffer, width: Int(outputWidth), height: Int(outputHeight), adaptor: adaptor, context: ciContext)
            if let fillInterval, let heldFrame {
                var fillTime = CMTimeAdd(heldPTS, CMTime(seconds: fillInterval, preferredTimescale: 600))
                while fillTime.seconds < localPTS.seconds - fillInterval * 0.25 {
                    while !input.isReadyForMoreMediaData {
                        if Task.isCancelled { throw CancellationError() }
                        try? await Task.sleep(nanoseconds: 2_000_000)
                    }
                    if !adaptor.append(heldFrame, withPresentationTime: fillTime) {
                        throw MediaError.unsupported("Could not encode the video track.")
                    }
                    fillTime = CMTimeAdd(fillTime, CMTime(seconds: fillInterval, preferredTimescale: 600))
                }
            }
            while !input.isReadyForMoreMediaData {
                if Task.isCancelled { throw CancellationError() }
                try? await Task.sleep(nanoseconds: 2_000_000)
            }
            if !adaptor.append(frame, withPresentationTime: localPTS) {
                throw MediaError.unsupported("Could not encode the video track.")
            }
            if fillInterval != nil {
                heldFrame = frame
                heldPTS = localPTS
            }
            progress(min(0.999, localPTS.seconds / max(0.001, duration)) * progressScale)
        }
        if let fillInterval, let heldFrame {
            var fillTime = CMTimeAdd(heldPTS, CMTime(seconds: fillInterval, preferredTimescale: 600))
            while fillTime.seconds < duration - fillInterval * 0.25 {
                while !input.isReadyForMoreMediaData {
                    if Task.isCancelled { throw CancellationError() }
                    try? await Task.sleep(nanoseconds: 2_000_000)
                }
                if !adaptor.append(heldFrame, withPresentationTime: fillTime) {
                    throw MediaError.unsupported("Could not encode the video track.")
                }
                fillTime = CMTimeAdd(fillTime, CMTime(seconds: fillInterval, preferredTimescale: 600))
            }
        }
        if reader.status == .failed { throw reader.error ?? MediaError.unsupported("Could not decode the video track.") }
        input.markAsFinished()
    }

    private static func scaledPixelBuffer(_ source: CVPixelBuffer,
                                          width: Int,
                                          height: Int,
                                          adaptor: AVAssetWriterInputPixelBufferAdaptor,
                                          context: CIContext) throws -> CVPixelBuffer {
        if CVPixelBufferGetWidth(source) == width && CVPixelBufferGetHeight(source) == height { return source }
        guard let pool = adaptor.pixelBufferPool else { throw MediaError.unsupported("Could not resize the video frames.") }
        var optionalOutput: CVPixelBuffer?
        let status = CVPixelBufferPoolCreatePixelBuffer(kCFAllocatorDefault, pool, &optionalOutput)
        guard status == kCVReturnSuccess, let output = optionalOutput else {
            throw MediaError.unsupported("Could not resize the video frames.")
        }
        let image = CIImage(cvPixelBuffer: source)
        let scale = CGAffineTransform(scaleX: CGFloat(width) / max(1, image.extent.width), y: CGFloat(height) / max(1, image.extent.height))
        let resized = image.transformed(by: scale)
        context.render(resized, to: output, bounds: CGRect(x: 0, y: 0, width: width, height: height), colorSpace: CGColorSpaceCreateDeviceRGB())
        return output
    }

    private static func writeAudio(asset: AVAsset,
                                   track: AVAssetTrack,
                                   input: AVAssetWriterInput,
                                   duration: Double,
                                   progressOffset: Double,
                                   progressScale: Double,
                                   progress: @escaping @Sendable (Double) -> Void) async throws {
        let reader = try AVAssetReader(asset: asset)
        let output = AVAssetReaderTrackOutput(track: track, outputSettings: [AVFormatIDKey: kAudioFormatLinearPCM])
        output.alwaysCopiesSampleData = false
        output.audioTimePitchAlgorithm = .spectral
        guard reader.canAdd(output) else { throw MediaError.unsupported("Could not decode the sound track.") }
        reader.add(output)
        guard reader.startReading() else { throw reader.error ?? MediaError.unsupported("Could not read the sound track.") }
        defer { reader.cancelReading() }
        while true {
            try checkedCancellation()
            guard let sample = output.copyNextSampleBuffer() else { break }
            while !input.isReadyForMoreMediaData {
                if Task.isCancelled { throw CancellationError() }
                try? await Task.sleep(nanoseconds: 2_000_000)
            }
            if !input.append(sample) { throw MediaError.unsupported("Could not encode the sound track.") }
            let end = CMSampleBufferGetPresentationTimeStamp(sample) + CMSampleBufferGetDuration(sample)
            progress(progressOffset + min(0.999, end.seconds / max(0.001, duration)) * progressScale)
        }
        if reader.status == .failed { throw reader.error ?? MediaError.unsupported("Could not decode the sound track.") }
        input.markAsFinished()
    }

    private static func audioOutputSettings(for track: AVAssetTrack, bitrate: Int) async throws -> [String: Any] {
        let descriptions = (try? await track.load(.formatDescriptions)) ?? []
        var sampleRate = 44100.0
        var channels = 2
        if let first = descriptions.first, let stream = CMAudioFormatDescriptionGetStreamBasicDescription(first)?.pointee {
            sampleRate = stream.mSampleRate > 0 ? stream.mSampleRate : sampleRate
            channels = stream.mChannelsPerFrame > 0 ? Int(stream.mChannelsPerFrame) : channels
        }
        return [
            AVFormatIDKey: kAudioFormatMPEG4AAC,
            AVSampleRateKey: sampleRate,
            AVNumberOfChannelsKey: channels,
            AVEncoderBitRateKey: max(48_000, bitrate),
        ]
    }

    private static func colorProperties(from description: CMFormatDescription?) -> [String: String]? {
        guard let description else { return nil }
        guard let extensions = CMFormatDescriptionGetExtensions(description) as? [String: Any] else { return nil }
        let primaries = extensions[kCMFormatDescriptionExtension_ColorPrimaries as String] as? String
        let transfer = extensions[kCMFormatDescriptionExtension_TransferFunction as String] as? String
        let matrix = extensions[kCMFormatDescriptionExtension_YCbCrMatrix as String] as? String
        let resolvedPrimaries = primaries ?? AVVideoColorPrimaries_ITU_R_709_2
        let resolvedTransfer = transfer ?? AVVideoTransferFunction_ITU_R_709_2
        let resolvedMatrix = matrix ?? AVVideoYCbCrMatrix_ITU_R_709_2
        return [
            AVVideoColorPrimariesKey: resolvedPrimaries,
            AVVideoTransferFunctionKey: resolvedTransfer,
            AVVideoYCbCrMatrixKey: resolvedMatrix,
        ]
    }

    private static func finish(_ writer: AVAssetWriter) async throws {
        let boxedWriter = SendableBox(writer)
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            boxedWriter.value.finishWriting {
                if boxedWriter.value.status == .completed {
                    continuation.resume()
                } else if boxedWriter.value.status == .cancelled {
                    continuation.resume(throwing: CancellationError())
                } else {
                    continuation.resume(throwing: boxedWriter.value.error ?? MediaError.unsupported("Could not finish the video file."))
                }
            }
        }
    }
}
