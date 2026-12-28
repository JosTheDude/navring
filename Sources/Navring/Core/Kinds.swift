import Foundation
import UniformTypeIdentifiers

/// The six rings. Every item belongs to one or more of them.
enum RingKind: String, CaseIterable, Codable, Identifiable {
    case image, video, audio, pdf, file, starter
    var id: String { rawValue }

    var title: String {
        switch self {
        case .image: "Images"
        case .video: "Video"
        case .audio: "Audio"
        case .pdf: "PDF"
        case .file: "Files"
        case .starter: "Starter"
        }
    }

    /// The ring for a drag. A mixed selection gets the file ring.
    static func ring(for urls: [URL]) -> RingKind {
        let kinds = Set(urls.map(kind(of:)))
        return kinds.count == 1 ? kinds.first! : (urls.isEmpty ? .starter : .file)
    }

    private static func kind(of url: URL) -> RingKind {
        let type = (try? url.resourceValues(forKeys: [.contentTypeKey]))?.contentType
            ?? UTType(filenameExtension: url.pathExtension)
        guard let type else { return .file }
        if type.conforms(to: .pdf) { return .pdf }
        if type.conforms(to: .image) { return .image }
        if type.conforms(to: .audio) { return .audio }
        if type.conforms(to: .movie) || type.conforms(to: .video) { return .video }
        return .file
    }
}
