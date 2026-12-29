import AVFoundation
import CoreMedia
import Foundation
import ImageIO
import UniformTypeIdentifiers

enum MediaFormat: String, CaseIterable, Identifiable {
    case mp4, mov, gif, m4a, wav, aiff, flac

    var id: String { rawValue }
    var title: String { rawValue.uppercased() }
    var isVideoContainer: Bool { self == .mp4 || self == .mov }
    var isAudio: Bool { self == .m4a || self == .wav || self == .aiff || self == .flac }

    var avFileType: AVFileType? {
        switch self {
        case .mp4: .mp4
        case .mov: .mov
        case .m4a: .m4a
        case .wav: .wav
        case .aiff: .aiff
        case .gif, .flac: nil
        }
    }
}

enum MediaError: LocalizedError {
    case noVideoTrack
    case noAudioTrack
    case unsupported(String)
    case cancelled
    case fitImpossible(String)
    case outputTooLarge(Int, Int)
    case invalidTimeRange
    case nothingToDo

    var errorDescription: String? {
        switch self {
        case .noVideoTrack: "This file has no video track."
        case .noAudioTrack: "This file has no sound track."
        case .unsupported(let message): message
        case .cancelled: "Cancelled."
        case .fitImpossible(let message): message
        case .outputTooLarge(let bytes, let limit):
            "The smallest watchable result is \(MediaFormatters.bytes(bytes)), over the \(MediaFormatters.bytes(limit)) limit."
        case .invalidTimeRange: "Choose a range inside the media's duration."
        case .nothingToDo: "There is nothing to export."
        }
    }
}

enum MediaFormatters {
    static func bytes(_ count: Int) -> String {
        ByteCountFormatter.string(fromByteCount: Int64(count), countStyle: .file)
    }

    static func time(_ seconds: Double) -> String {
        guard seconds.isFinite else { return "0:00" }
        let total = Int(min(max(0, seconds), 359_999).rounded()) // up to 99:59:59, and never past what an Int holds
        let hours = total / 3600
        let minutes = total / 60 % 60
        let secs = total % 60
        return hours > 0 ? "\(hours):\(String(format: "%02d", minutes)):\(String(format: "%02d", secs))" : "\(minutes):\(String(format: "%02d", secs))"
    }

    static func preciseTime(_ seconds: Double) -> String {
        String(format: "%.3f", max(0, seconds))
    }
}

struct MediaProbe {
    var duration: Double
    var byteCount: Int
    var hasVideo: Bool
    var hasAudio: Bool
    var naturalSize: CGSize = .zero
    var displaySize: CGSize = .zero
    var preferredTransform: CGAffineTransform = .identity
    var frameRate: Double = 0
    var videoCodec: String = ""
    var audioCodec: String = ""
    var videoDataRate: Double = 0
    var audioDataRate: Double = 0
    var audioSampleRate: Double = 44100
    var audioChannels: Int = 2

    static func load(_ url: URL) async throws -> MediaProbe {
        let asset = AVURLAsset(url: url)
        let duration = try await asset.load(.duration)
        let tracks = try await asset.load(.tracks)
        var probe = MediaProbe(duration: max(0, duration.seconds), byteCount: 0, hasVideo: false, hasAudio: false)
        probe.byteCount = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0

        for track in tracks {
            let type = track.mediaType
            let descriptions = (try? await track.load(.formatDescriptions)) ?? []
            if type == .video {
                probe.hasVideo = true
                probe.naturalSize = (try? await track.load(.naturalSize)) ?? .zero
                probe.preferredTransform = (try? await track.load(.preferredTransform)) ?? .identity
                probe.displaySize = displaySize(naturalSize: probe.naturalSize, transform: probe.preferredTransform)
                probe.frameRate = Double((try? await track.load(.nominalFrameRate)) ?? 0)
                probe.videoDataRate = Double((try? await track.load(.estimatedDataRate)) ?? 0)
                probe.videoCodec = descriptions.first.map(codecName) ?? "video"
            } else if type == .audio {
                probe.hasAudio = true
                probe.audioDataRate = Double((try? await track.load(.estimatedDataRate)) ?? 0)
                probe.audioCodec = descriptions.first.map(codecName) ?? "audio"
                if let stream = audioStreamDescription(from: descriptions.first) {
                    probe.audioSampleRate = stream.mSampleRate
                    probe.audioChannels = Int(stream.mChannelsPerFrame)
                }
            }
        }
        return probe
    }

    /// The first of several files that can be used, so one bad file does not hide the facts about the others.
    static func firstReadable(of urls: [URL]) async throws -> MediaProbe {
        var failure: Error = MediaError.nothingToDo
        for url in urls {
            do {
                let probe = try await load(url)
                guard probe.duration > 0, probe.hasVideo || probe.hasAudio else { throw MediaError.unsupported("It has no picture or sound.") }
                return probe
            } catch { failure = error }
        }
        throw failure
    }

    static func displaySize(naturalSize: CGSize, transform: CGAffineTransform) -> CGSize {
        let rect = CGRect(origin: .zero, size: naturalSize).applying(transform)
        return CGSize(width: abs(rect.width), height: abs(rect.height))
    }

    static func normalizedTransform(naturalSize: CGSize, transform: CGAffineTransform) -> CGAffineTransform {
        let rect = CGRect(origin: .zero, size: naturalSize).applying(transform)
        return transform.concatenating(CGAffineTransform(translationX: -rect.minX, y: -rect.minY))
    }

    private static func codecName(_ description: CMFormatDescription) -> String {
        let code = CMFormatDescriptionGetMediaSubType(description)
        return fourCC(code)
    }

    private static func audioStreamDescription(from description: CMFormatDescription?) -> AudioStreamBasicDescription? {
        guard let description, let pointer = CMAudioFormatDescriptionGetStreamBasicDescription(description) else { return nil }
        return pointer.pointee
    }
}

func fourCC(_ code: FourCharCode) -> String {
    let bytes = [UInt8((code >> 24) & 255), UInt8((code >> 16) & 255), UInt8((code >> 8) & 255), UInt8(code & 255)]
    return String(bytes: bytes, encoding: .ascii) ?? String(format: "%08x", code)
}

func evenSize(_ size: CGSize, minimum: CGFloat = 2) -> CGSize {
    func even(_ value: CGFloat) -> Int {
        max(Int(minimum), Int((value / 2).rounded()) * 2)
    }
    return CGSize(width: even(size.width), height: even(size.height))
}

func fitSize(_ size: CGSize, inside limit: CGSize) -> CGSize {
    guard size.width > 0, size.height > 0 else { return evenSize(limit) }
    let scale = min(limit.width / size.width, limit.height / size.height, 1)
    return evenSize(CGSize(width: size.width * scale, height: size.height * scale))
}

func checkedCancellation() throws {
    if Task.isCancelled { throw CancellationError() }
}
