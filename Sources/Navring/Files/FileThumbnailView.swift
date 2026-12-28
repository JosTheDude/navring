import ImageIO
import SwiftUI
import UniformTypeIdentifiers

struct FileThumbnailView: View {
    let url: URL
    var size: CGFloat = 48
    @State private var thumbnail: NSImage?

    var body: some View {
        Group {
            if isImage {
                if let thumbnail {
                    Image(nsImage: thumbnail)
                        .resizable()
                        .scaledToFill()
                } else {
                    icon
                }
            } else {
                icon
            }
        }
        .frame(width: size, height: size)
        .background(.quaternary.opacity(0.35))
        .clipShape(RoundedRectangle(cornerRadius: max(5, size * 0.14), style: .continuous))
        .task(id: url) {
            guard isImage, thumbnail == nil else { return }
            let url = self.url
            let pixelSize = max(32, Int(size * 2))
            thumbnail = await Task.detached(priority: .utility) {
                FileThumbnailMaker.make(url: url, maximumPixelSize: pixelSize)
            }.value
        }
    }

    private var icon: some View {
        Image(nsImage: NSWorkspace.shared.icon(forFile: url.path))
            .resizable()
            .scaledToFit()
            .padding(size * 0.08)
    }

    private var isImage: Bool {
        let type = (try? url.resourceValues(forKeys: [.contentTypeKey]))?.contentType
            ?? UTType(filenameExtension: url.pathExtension)
        return type?.conforms(to: .image) == true
    }
}

enum FileThumbnailMaker {
    static func make(url: URL, maximumPixelSize: Int) -> NSImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceShouldCache: false,
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maximumPixelSize,
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        return NSImage(cgImage: image, size: NSSize(width: image.width, height: image.height))
    }
}
