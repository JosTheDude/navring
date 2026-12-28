import AppKit
import SwiftUI

enum ImagesModule: Module {
    private static let rings: Set<RingKind> = [.image]

    static var items: [RingItem] {
        [
            RingItem(id: "image.convert", title: "Convert", symbol: "arrow.triangle.2.circlepath", rings: rings, children: [
                convertChild("jpg", title: "JPG", format: .jpg),
                convertChild("png", title: "PNG", format: .png),
                convertChild("heic", title: "HEIC", format: .heic),
                convertChild("tiff", title: "TIFF", format: .tiff),
                RingItem(id: "image.convert.pdf", title: "PDF", symbol: "doc.richtext", rings: rings, run: { context in
                    ToolWindow.show("Images to PDF", size: CGSize(width: 560, height: 520)) {
                        ConvertPDFToolView(urls: context.urls)
                    }
                }),
            ]),
            RingItem(id: "image.compress", title: "Compress", symbol: "arrow.down.doc", rings: rings, run: { context in
                ToolWindow.show("Compress images", size: CGSize(width: 900, height: 680)) {
                    CompressToolView(urls: context.urls)
                }
            }),
            RingItem(id: "image.resize", title: "Resize", symbol: "arrow.up.left.and.arrow.down.right", rings: rings, children: [
                RingItem(id: "image.resize.50percent", title: "50%", symbol: "percent", rings: rings, run: { context in
                    Jobs.run("Resize images") { progress in try await resizeHalf(context.urls, progress: progress) }
                }),
                resizeChild("1080", dimension: 1080),
                resizeChild("1920", dimension: 1920),
                RingItem(id: "image.resize.4k", title: "4K", symbol: "4k.tv", rings: rings, run: { context in
                    Jobs.run("Resize images") { progress in
                        try await ImageEngine.resizeAndWrite(context.urls, maxDimension: 3840, suffix: "4k", progress: progress)
                    }
                }),
                RingItem(id: "image.resize.exact", title: "Exact size", symbol: "rectangle.expand.vertical", rings: rings, run: { context in
                    ToolWindow.show("Resize exactly", size: CGSize(width: 860, height: 650)) {
                        ResizeExactToolView(urls: context.urls)
                    }
                }),
            ]),
            RingItem(id: "image.background", title: "Background", symbol: "person.crop.rectangle", rings: rings, children: [
                RingItem(id: "image.background.remove", title: "Remove", symbol: "person.crop.circle.badge.minus", rings: rings, accepts: { $0.count == 1 }, run: { context in
                    guard let url = context.urls.first else { return }
                    ToolWindow.show("Remove background", size: CGSize(width: 860, height: 650)) {
                        BackgroundRemoveToolView(url: url)
                    }
                }),
                RingItem(id: "image.background.add", title: "Add", symbol: "rectangle.fill.badge.plus", rings: rings, accepts: { $0.count == 1 }, run: { context in
                    guard let url = context.urls.first else { return }
                    ToolWindow.show("Add background", size: CGSize(width: 900, height: 680)) {
                        BackgroundAddToolView(url: url)
                    }
                }),
            ]),
            RingItem(id: "image.crop", title: "Crop", symbol: "crop", rings: rings, accepts: { $0.count == 1 }, run: { context in
                guard let url = context.urls.first else { return }
                ToolWindow.show("Crop image", size: CGSize(width: 920, height: 700)) {
                    CropToolView(url: url)
                }
            }),
            RingItem(id: "image.annotate", title: "Annotate", symbol: "pencil.tip.crop.circle", rings: rings, accepts: { $0.count == 1 }, run: { context in
                guard let url = context.urls.first else { return }
                ToolWindow.show("Annotate image", size: CGSize(width: 980, height: 740)) {
                    AnnotateToolView(url: url)
                }
            }),
            RingItem(id: "image.redact", title: "Redact", symbol: "eye.slash", rings: rings, accepts: { $0.count == 1 }, run: { context in
                guard let url = context.urls.first else { return }
                ToolWindow.show("Redact image", size: CGSize(width: 980, height: 720)) {
                    RedactToolView(url: url)
                }
            }),
            RingItem(id: "image.shareSafely", title: "Share Safely", symbol: "checkmark.shield", rings: rings, accepts: { $0.count == 1 }, run: { context in
                guard let url = context.urls.first else { return }
                ToolWindow.show("Share Safely", size: CGSize(width: 1020, height: 740)) {
                    ShareSafelyToolView(url: url)
                }
            }),
            RingItem(id: "image.collage", title: "Collage", symbol: "square.grid.2x2", rings: rings, accepts: { $0.count >= 2 }, run: { context in
                ToolWindow.show("Make collage", size: CGSize(width: 940, height: 700)) {
                    CollageToolView(urls: context.urls)
                }
            }),
            RingItem(id: "image.readQR", title: "Read QR", symbol: "qrcode.viewfinder", rings: rings, accepts: { $0.count == 1 }, run: { context in
                guard let url = context.urls.first else { return }
                ToolWindow.show("Read QR code", size: CGSize(width: 820, height: 620)) {
                    ReadQRToolView(url: url)
                }
            }),
            RingItem(id: "image.copyText", title: "Copy Text", symbol: "text.viewfinder", rings: rings, accepts: { $0.count == 1 }, run: { context in
                guard let url = context.urls.first else { return }
                ToolWindow.show("Copy text from image", size: CGSize(width: 980, height: 680)) {
                    CopyTextToolView(url: url)
                }
            }),
        ]
    }

    private static func convertChild(_ suffix: String, title: String, format: ImageFormat) -> RingItem {
        RingItem(id: "image.convert.\(suffix)", title: title, symbol: "doc", rings: rings, run: { context in
            Jobs.run("Convert images") { progress in try await ImageEngine.convert(context.urls, to: format, progress: progress) }
        })
    }

    private static func resizeChild(_ suffix: String, dimension: Int) -> RingItem {
        RingItem(id: "image.resize.\(suffix)", title: "\(dimension) px", symbol: "arrow.down.right.and.arrow.up.left", rings: rings, run: { context in
            Jobs.run("Resize images") { progress in
                try await ImageEngine.resizeAndWrite(context.urls, maxDimension: dimension, suffix: "\(dimension)", progress: progress)
            }
        })
    }

    private static func resizeHalf(_ urls: [URL], progress: @escaping @Sendable (Double) -> Void) async throws -> JobResult {
        var written: [URL] = []
        for (index, url) in urls.enumerated() {
            try Task.checkCancellation()
            var image = try ImageEngine.load(url)
            image = try ImageEngine.resized(image, maxDimension: max(1, max(image.width, image.height) / 2))
            let destination = Output.sibling(of: url, suffix: "half", ext: format(for: url).ext)
            let metadata = ImageEngine.cleanedMetadata((try? ImageEngine.metadata(from: url)) ?? [:], stripAll: false)
            try await ImageEngine.write(image, format: format(for: url), to: destination, metadata: metadata)
            written.append(destination)
            progress(Double(index + 1) / Double(urls.count))
        }
        return JobResult(message: written.count == 1 ? "Image resized" : "\(written.count) images resized", urls: written)
    }

    @MainActor private static func snapshotDemoURL(_ image: CGImage?) -> URL {
        let url = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("navring-snapshot-demo.png")
        if let image, let data = try? ImageEngine.encode(image, format: .png) {
            try? data.write(to: url, options: .atomic)
        }
        return url
    }

    @MainActor static var snapshots: [Snapshot] {
        let demo = DemoImage.make()
        let demoURL = snapshotDemoURL(demo)
        let secondURL = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("navring-snapshot-second.png")
        if let demo, let data = try? ImageEngine.encode(demo, format: .png) { try? data.write(to: secondURL, options: .atomic) }
        let demoCutout = demo.flatMap { try? ImageEngine.removeBackground($0) }
        let redactions = [
            RedactionRegion(rect: CGRect(x: 0.12, y: 0.18, width: 0.25, height: 0.28), kind: .face, text: "Face"),
            RedactionRegion(rect: CGRect(x: 0.5, y: 0.48, width: 0.34, height: 0.2), kind: .email, text: "person@example.com", style: .solid),
        ]
        let annotations = [
            Annotation(kind: .arrow, start: CGPoint(x: 0.2, y: 0.25), end: CGPoint(x: 0.55, y: 0.48), colorHex: "#FF3B30", width: 5),
            Annotation(kind: .box, start: CGPoint(x: 0.52, y: 0.35), end: CGPoint(x: 0.82, y: 0.68), colorHex: "#FFD60A", width: 4),
            Annotation(kind: .step, start: CGPoint(x: 0.67, y: 0.34), end: CGPoint(x: 0.67, y: 0.34), step: 1, colorHex: "#0A84FF", width: 5),
        ]
        return [
            Snapshot(name: "images-convert-pdf", size: CGSize(width: 560, height: 520)) {
                AnyView(ConvertPDFToolView(urls: [demoURL, secondURL]))
            },
            Snapshot(name: "images-compress", size: CGSize(width: 900, height: 680)) {
                AnyView(CompressToolView(urls: [demoURL], initialImage: demo))
            },
            Snapshot(name: "images-resize-exact", size: CGSize(width: 860, height: 650)) {
                AnyView(ResizeExactToolView(urls: [demoURL], initialImage: demo))
            },
            Snapshot(name: "images-background-remove", size: CGSize(width: 860, height: 650)) {
                AnyView(BackgroundRemoveToolView(url: demoURL, initialImage: demo, initialCutout: demoCutout ?? demo))
            },
            Snapshot(name: "images-background-add", size: CGSize(width: 900, height: 680)) {
                AnyView(BackgroundAddToolView(url: demoURL, initialImage: demo))
            },
            Snapshot(name: "images-crop", size: CGSize(width: 920, height: 700)) {
                AnyView(CropToolView(url: demoURL, initialImage: demo))
            },
            Snapshot(name: "images-annotate", size: CGSize(width: 980, height: 740)) {
                AnyView(AnnotateToolView(url: demoURL, initialImage: demo, initialAnnotations: annotations))
            },
            Snapshot(name: "images-redact", size: CGSize(width: 980, height: 720)) {
                AnyView(RedactToolView(url: demoURL, initialImage: demo, initialRegions: redactions))
            },
            Snapshot(name: "images-share-safely", size: CGSize(width: 1020, height: 740)) {
                AnyView(ShareSafelyToolView(url: demoURL, initialImage: demo, initialRegions: redactions))
            },
            Snapshot(name: "images-collage", size: CGSize(width: 940, height: 700)) {
                AnyView(CollageToolView(urls: [demoURL, demoURL], initialImages: demo.map { [$0, $0, $0, $0] } ?? []))
            },
            Snapshot(name: "images-read-qr", size: CGSize(width: 820, height: 620)) {
                AnyView(ReadQRToolView(url: demoURL, initialImage: demo, initialValues: ["https://example.com"]))
            },
            Snapshot(name: "images-copy-text", size: CGSize(width: 980, height: 680)) {
                AnyView(CopyTextToolView(url: demoURL, initialImage: demo, initialText: "A small amount of recognized text."))
            },
        ]
    }
}
