import AppKit
import CoreImage
import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers
@testable import Navring

@Suite struct ImagesTests {
    enum Fixture {
        static func folder() throws -> URL {
            let url = FileManager.default.temporaryDirectory.appendingPathComponent("navring-images-tests-\(UUID().uuidString)")
            try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
            return url
        }

        static func cleanup(_ url: URL) {
            try? FileManager.default.removeItem(at: url)
        }

        static func context(width: Int, height: Int, colorSpace: CGColorSpace? = nil) throws -> CGContext {
            try ImageEngine.bitmapContext(width: width, height: height, colorSpace: colorSpace)
        }

        static func quadrants(width: Int = 200, height: Int = 160) throws -> CGImage {
            let context = try context(width: width, height: height)
            let w = CGFloat(width), h = CGFloat(height)
            // Quartz y is upward, so these are visual top-left, top-right, bottom-left and bottom-right.
            context.setFillColor(CGColor(srgbRed: 1, green: 0, blue: 0, alpha: 1))
            context.fill(CGRect(x: 0, y: h / 2, width: w / 2, height: h / 2))
            context.setFillColor(CGColor(srgbRed: 0, green: 0.8, blue: 0, alpha: 1))
            context.fill(CGRect(x: w / 2, y: h / 2, width: w / 2, height: h / 2))
            context.setFillColor(CGColor(srgbRed: 0, green: 0, blue: 1, alpha: 1))
            context.fill(CGRect(x: 0, y: 0, width: w / 2, height: h / 2))
            context.setFillColor(CGColor(srgbRed: 1, green: 1, blue: 0, alpha: 1))
            context.fill(CGRect(x: w / 2, y: 0, width: w / 2, height: h / 2))
            return try #require(context.makeImage())
        }

        static func noisy(width: Int = 800, height: Int = 800) throws -> CGImage {
            let context = try context(width: width, height: height)
            var seed: UInt32 = 42
            func random() -> CGFloat {
                seed = seed &* 1664525 &+ 1013904223
                return CGFloat(seed % 255) / 255
            }
            for y in stride(from: 0, to: height, by: 8) {
                for x in stride(from: 0, to: width, by: 8) {
                    context.setFillColor(CGColor(srgbRed: random(), green: random(), blue: random(), alpha: 1))
                    context.fill(CGRect(x: x, y: y, width: 8, height: 8))
                }
            }
            return try #require(context.makeImage())
        }

        static func transparent() throws -> CGImage {
            let context = try context(width: 80, height: 80)
            context.clear(CGRect(x: 0, y: 0, width: 80, height: 80))
            context.setFillColor(CGColor(srgbRed: 1, green: 0, blue: 0, alpha: 0.6))
            context.fillEllipse(in: CGRect(x: 10, y: 10, width: 60, height: 60))
            return try #require(context.makeImage())
        }

        static func transparentStrokes(width: Int = 120, height: Int = 120) throws -> CGImage {
            let context = try context(width: width, height: height)
            context.clear(CGRect(x: 0, y: 0, width: width, height: height))
            context.setFillColor(CGColor(srgbRed: 1, green: 0, blue: 0, alpha: 1))
            for x in [35, 40, 55, 79, 84] {
                context.fill(CGRect(x: x, y: 0, width: 1, height: height))
            }
            for y in [35, 40, 55, 79, 84] {
                context.fill(CGRect(x: 0, y: y, width: width, height: 1))
            }
            return try #require(context.makeImage())
        }

        static func text(_ text: String, width: Int = 1000, height: Int = 360) throws -> CGImage {
            let image = NSImage(size: NSSize(width: width, height: height))
            image.lockFocus()
            NSColor.white.setFill()
            NSRect(x: 0, y: 0, width: width, height: height).fill()
            let attributes: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: 54, weight: .medium),
                .foregroundColor: NSColor.black,
            ]
            (text as NSString).draw(in: NSRect(x: 34, y: 120, width: width - 68, height: 180), withAttributes: attributes)
            image.unlockFocus()
            var rect = NSRect(x: 0, y: 0, width: width, height: height)
            return try #require(image.cgImage(forProposedRect: &rect, context: nil, hints: nil))
        }

        static func write(_ image: CGImage, to url: URL, format: ImageFormat = .png, metadata: [String: Any] = [:]) throws {
            let data = try ImageEngine.encode(image, format: format, metadata: metadata as CFDictionary)
            try data.write(to: url)
        }

        static func pixel(_ image: CGImage, x: Int, y: Int) throws -> (red: Int, green: Int, blue: Int, alpha: Int) {
            let rep = NSBitmapImageRep(cgImage: image)
            let color = try #require(rep.colorAt(x: x, y: y)).usingColorSpace(.sRGB)
            let unwrapped = try #require(color)
            return (Int((unwrapped.redComponent * 255).rounded()),
                    Int((unwrapped.greenComponent * 255).rounded()),
                    Int((unwrapped.blueComponent * 255).rounded()),
                    Int((unwrapped.alphaComponent * 255).rounded()))
        }
    }

    @MainActor @Test func imageItemIDsArePresentAndNested() {
        func flatten(_ items: [RingItem]) -> [String] { items.flatMap { [$0.id] + flatten($0.children) } }
        let ids = Set(flatten(ImagesModule.items))
        for id in [
            "image.convert", "image.convert.jpg", "image.convert.png", "image.convert.heic", "image.convert.tiff", "image.convert.pdf",
            "image.compress", "image.resize", "image.resize.50percent", "image.resize.1080", "image.resize.1920", "image.resize.4k", "image.resize.exact",
            "image.background", "image.background.remove", "image.background.add", "image.crop", "image.annotate", "image.redact",
            "image.shareSafely", "image.collage", "image.readQR", "image.copyText",
        ] {
            #expect(ids.contains(id))
        }
        #expect(ImagesModule.items.allSatisfy { $0.rings == [.image] })
        func flatItems(_ items: [RingItem]) -> [RingItem] { items + items.flatMap { flatItems($0.children) } }
        for item in flatItems(ImagesModule.items) {
            #expect(NSImage(systemSymbolName: item.symbol, accessibilityDescription: nil) != nil, "Missing SF Symbol \(item.symbol)")
        }
    }

    @Test func orientationIsAppliedAndHugePreviewsAreDownsampled() async throws {
        let folder = try Fixture.folder()
        defer { Fixture.cleanup(folder) }
        let image = try Fixture.quadrants(width: 1200, height: 600)
        let source = folder.appendingPathComponent("oriented.png")
        try Fixture.write(image, to: source, metadata: [kCGImagePropertyOrientation as String: 6])
        let loaded = try ImageEngine.load(source)
        #expect(loaded.width == 600)
        #expect(loaded.height == 1200)
        let preview = try ImageEngine.preview(source, maxPixelSize: 300)
        #expect(max(preview.width, preview.height) <= 300)
    }

    /// Editors draw on the preview and apply to the full image, so a box must mean the same place in both.
    @Test(arguments: [1, 3, 6, 8]) func previewIsTurnedTheSameWayAsTheFullImage(orientation: Int) throws {
        let folder = try Fixture.folder()
        defer { Fixture.cleanup(folder) }
        let url = folder.appendingPathComponent("a.jpg")
        try Fixture.write(try Fixture.quadrants(), to: url, format: .jpg, metadata: [kCGImagePropertyOrientation as String: orientation])
        let full = try ImageEngine.load(url), preview = try ImageEngine.preview(url, maxPixelSize: 100)
        #expect((full.width > full.height) == (preview.width > preview.height))
        for (x, y) in [(0.25, 0.25), (0.75, 0.25), (0.25, 0.75), (0.75, 0.75)] {
            let a = try Fixture.pixel(full, x: Int(Double(full.width) * x), y: Int(Double(full.height) * y))
            let b = try Fixture.pixel(preview, x: Int(Double(preview.width) * x), y: Int(Double(preview.height) * y))
            #expect(abs(a.red - b.red) < 40 && abs(a.green - b.green) < 40 && abs(a.blue - b.blue) < 40, "full \(a) preview \(b) at \(x),\(y)")
        }
    }

    /// One-pixel stripes must be gone right up to the edge of the box, not only in its middle.
    @Test(arguments: [RedactionStyle.blur, .pixelate, .solid]) func nothingShowsThroughAtTheEdges(style: RedactionStyle) throws {
        let context = try Fixture.context(width: 200, height: 200)
        context.setFillColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: 200, height: 200))
        context.setFillColor(CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 1))
        for y in stride(from: 0, to: 200, by: 2) { context.fill(CGRect(x: 0, y: y, width: 200, height: 1)) }
        let image = try #require(context.makeImage())
        let region = RedactionRegion(rect: CGRect(x: 0.25, y: 0.25, width: 0.5, height: 0.5), kind: .manual, text: "", style: style)
        let output = try RedactionEngine.apply(image, regions: [region])
        for x in [50, 51, 100, 148, 149] {
            for y in 50..<149 {
                let a = try Fixture.pixel(output, x: x, y: y), b = try Fixture.pixel(output, x: x, y: y + 1)
                // Pixellate has hard steps between its own blocks, so only alternating rows count as a leak
                let c = y + 2 < 150 ? try Fixture.pixel(output, x: x, y: y + 2) : b
                #expect(!(abs(a.red - b.red) > 24 && abs(b.red - c.red) > 24), "\(style) at \(x),\(y)")
            }
        }
    }

    @Test func editsKeepWideColour() throws {
        let p3 = try #require(CGColorSpace(name: CGColorSpace.displayP3))
        let context = try Fixture.context(width: 40, height: 40, colorSpace: p3)
        context.setFillColor(try #require(CGColor(colorSpace: p3, components: [1, 0, 0, 1])))
        context.fill(CGRect(x: 0, y: 0, width: 40, height: 40))
        let output = try ImageEngine.applyEXIFOrientation(try #require(context.makeImage()), 3)
        #expect(output.colorSpace?.name == CGColorSpace.displayP3)
        let red = try #require(NSBitmapImageRep(cgImage: output).colorAt(x: 20, y: 20))
        #expect(red.redComponent > 0.98 && red.greenComponent < 0.02)
    }

    @Test func findsAccessKeysAndTokens() {
        for key in ["ghp_" + String(repeating: "a1B2", count: 9), "AKIA" + "IOSFODNN7EXAMPLE", "sk-" + String(repeating: "x9", count: 12)] {
            #expect(!PrivacyClassifier.matches(in: "token \(key)").isEmpty, "\(key.prefix(4))")
        }
    }

    @Test func jpegFlattensTransparencyOntoWhite() throws {
        let image = try Fixture.transparent()
        let data = try ImageEngine.encode(image, format: .jpg, quality: 0.9)
        let decoded = try ImageEngine.decode(data)
        let corner = try Fixture.pixel(decoded, x: 2, y: 2)
        #expect(corner.red > 245 && corner.green > 245 && corner.blue > 245)
    }

    @Test func pngKeepsDisplayP3ColourSpace() throws {
        guard let p3 = CGColorSpace(name: CGColorSpace.displayP3) else { return }
        let context = try Fixture.context(width: 30, height: 30, colorSpace: p3)
        context.setFillColor(CGColor(srgbRed: 1, green: 0, blue: 0, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: 30, height: 30))
        let image = try #require(context.makeImage())
        let decoded = try ImageEngine.decode(try ImageEngine.encode(image, format: .png))
        #expect(decoded.colorSpace?.name == p3.name)
    }

    @Test func resizeCropRotateAndFlipProduceExpectedPixels() throws {
        let image = try Fixture.quadrants(width: 200, height: 160)
        let resized = try ImageEngine.resized(image, maxDimension: 100)
        #expect(resized.width == 100)
        #expect(resized.height == 80)

        let crop = try ImageEngine.cropped(image, normalizedTopLeftRect: CGRect(x: 0, y: 0, width: 0.5, height: 0.5))
        #expect(crop.width == 100)
        #expect(crop.height == 80)
        #expect(try Fixture.pixel(crop, x: 20, y: 20).red > 240)

        let rotated = try ImageEngine.rotated(image, quarterTurnsClockwise: 1)
        #expect(rotated.width == 160)
        #expect(rotated.height == 200)
        let flipped = try ImageEngine.flipped(image, horizontal: true)
        #expect(try Fixture.pixel(flipped, x: 20, y: 20).green > 150)
    }

    @Test func exactResizeModesProduceExactDimensions() throws {
        let image = try Fixture.quadrants(width: 400, height: 200)
        for mode in [ResizeMode.fit, .fill, .stretch] {
            let output = try ImageEngine.resizedExact(image, width: 320, height: 240, mode: mode)
            #expect(output.width == 320)
            #expect(output.height == 240)
        }
    }


    @Test func pngHEICAndTIFFConversionEncodersWork() throws {
        let image = try Fixture.quadrants(width: 120, height: 90)
        for format in [ImageFormat.png, .heic, .tiff] {
            let data = try ImageEngine.encode(image, format: format)
            let decoded = try ImageEngine.decode(data)
            #expect(decoded.width == image.width)
            #expect(decoded.height == image.height)
        }
    }

    @Test func conversionWritesJPGAndPDFWithoutTouchingOriginal() async throws {
        let folder = try Fixture.folder()
        defer { Fixture.cleanup(folder) }
        let source = folder.appendingPathComponent("source.png")
        try Fixture.write(try Fixture.quadrants(), to: source)
        let before = try Data(contentsOf: source)
        let converted = try await ImageEngine.convert([source], to: .jpg) { _ in }
        #expect(converted.urls.count == 1)
        #expect(converted.urls[0].pathExtension == "jpg")
        #expect(FileManager.default.fileExists(atPath: converted.urls[0].path))
        #expect(try Data(contentsOf: source) == before)

        let second = folder.appendingPathComponent("second.png")
        try Fixture.write(try Fixture.quadrants(width: 90, height: 130), to: second)
        let pdf = try await ImageEngine.convertToPDF(urls: [source, second]) { _ in }
        #expect(pdf.urls.count == 1)
        #expect(pdf.urls[0].pathExtension == "pdf")
        guard let document = CGPDFDocument(pdf.urls[0] as CFURL) else {
            Issue.record("PDF did not open")
            return
        }
        #expect(document.numberOfPages == 2)
        #expect(document.page(at: 1)?.getBoxRect(.mediaBox).width == 200)
        #expect(document.page(at: 1)?.getBoxRect(.mediaBox).height == 160)
        #expect(document.page(at: 2)?.getBoxRect(.mediaBox).width == 90)
        #expect(document.page(at: 2)?.getBoxRect(.mediaBox).height == 130)
    }

    @Test func targetCompressionReallyFitsAndReportsEncodedSize() throws {
        let image = try Fixture.noisy()
        let target = 50 * 1024
        let result = try ImageEngine.compressToTarget(image, targetBytes: target, maxPixelSize: 800)
        #expect(result.data.count < target)
        #expect(result.data.count > 1024)
        let decoded = try ImageEngine.decode(result.data)
        #expect(max(decoded.width, decoded.height) == result.pixelSize || result.pixelSize == 800)
    }

    @Test func manualSolidRedactionDestroysPixelsAndMetadata() throws {
        let folder = try Fixture.folder()
        defer { Fixture.cleanup(folder) }
        let image = try Fixture.quadrants(width: 200, height: 160)
        let sensitiveMetadata: [String: Any] = [
            kCGImagePropertyGPSDictionary as String: [kCGImagePropertyGPSLatitude as String: 51.5],
            kCGImagePropertyExifDictionary as String: [kCGImagePropertyExifDateTimeOriginal as String: "2026:01:01 10:00:00"],
        ]
        let source = folder.appendingPathComponent("private.jpg")
        try Fixture.write(image, to: source, format: .jpg, metadata: sensitiveMetadata)
        let loaded = try ImageEngine.load(source)
        let region = RedactionRegion(rect: CGRect(x: 0, y: 0, width: 0.5, height: 0.5), kind: .manual, text: "Manual")
        let redacted = try RedactionEngine.apply(loaded, regions: [region])
        let hidden = try Fixture.pixel(redacted, x: 30, y: 25)
        #expect(hidden.red < 20 && hidden.green < 20 && hidden.blue < 20)
        let untouched = try Fixture.pixel(redacted, x: 150, y: 120)
        #expect(untouched.red > 180 && untouched.green > 180 && untouched.blue < 80)

        let stripped = try RedactionEngine.encodeStripped(redacted, format: .jpg)
        let output = folder.appendingPathComponent("stripped.jpg")
        try stripped.write(to: output)
        let metadata = try ImageEngine.metadata(from: output)
        #expect(metadata[kCGImagePropertyGPSDictionary as String] == nil)
        #expect(metadata[kCGImagePropertyExifDictionary as String] == nil)
        let roundTrip = try ImageEngine.load(output)
        #expect(roundTrip.width == redacted.width)
        #expect(roundTrip.height == redacted.height)
        let strippedPNG = try RedactionEngine.encodeStripped(redacted, format: .png)
        #expect(try ImageEngine.decode(strippedPNG).width == redacted.width)
    }

    @Test func pixelateIsCoarseAndReplacesOriginalPixels() throws {
        let image = try Fixture.noisy(width: 160, height: 160)
        let region = RedactionRegion(rect: CGRect(x: 0.25, y: 0.25, width: 0.5, height: 0.5), kind: .manual, text: "Manual", style: .pixelate)
        let output = try RedactionEngine.apply(image, regions: [region])
        var differences = 0
        var colors = Set<String>()
        for y in 44..<68 {
            for x in 44..<68 {
                let before = try Fixture.pixel(image, x: x, y: y)
                let after = try Fixture.pixel(output, x: x, y: y)
                if before != after { differences += 1 }
                colors.insert("\(after.red),\(after.green),\(after.blue)")
            }
        }
        #expect(differences > 200)
        #expect(colors.count < 40)
    }

    @Test func privacyClassifierFindsSensitiveStrings() {
        let text = "Jane Doe lives at 1 Infinite Loop, Cupertino, CA 95014. Call (415) 555-2671, email jane@example.com, visit https://example.com, card 4111 1111 1111 1111, code 123456, key ABCD-EFGH-IJKL."
        let matches = PrivacyClassifier.matches(in: text)
        let kinds = Set(matches.map(\.kind))
        #expect(kinds.contains(.email))
        #expect(kinds.contains(.phone))
        #expect(kinds.contains(.link))
        #expect(kinds.contains(.card))
        #expect(kinds.contains(.code))
        #expect(kinds.contains(.address))
        #expect(kinds.contains(.name))
    }

    @Test func aLinkIsCoveredWholeEvenWithAnEmailInside() throws {
        let link = "https://example.com/reset?email=jane@example.com&token=opensesame"
        let covered = PrivacyClassifier.matches(in: "Open \(link) now")
        #expect(covered.contains { NSUnionRange($0.range, (("Open \(link) now") as NSString).range(of: link)) == $0.range })
        // An address that is only an email is still one match, not an email and a link
        #expect(PrivacyClassifier.matches(in: "jane@example.com").map(\.kind) == [.email])
    }

    @Test(arguments: ["4111 1111 1111 1111 12/27", "4111 1111 1111 1111 123", "12 4111-1111-1111-1111", "4111111111111111 12/27 123"])
    func cardNumbersAreFoundBesideOtherDigits(text: String) throws {
        let card = try #require(PrivacyClassifier.matches(in: text).first { $0.kind == .card }, "\(text)")
        #expect(card.text.filter(\.isNumber).contains("4111111111111111"))
    }

    @Test func luhnAcceptsOnlyValidCardNumbers() {
        #expect(PrivacyClassifier.luhn("4111111111111111"))
        #expect(!PrivacyClassifier.luhn("4111111111111112"))
        #expect(!PrivacyClassifier.luhn("123456"))
    }

    @MainActor @Test func annotationDocumentMovesDeletesUndoesAndRedoes() {
        let document = AnnotationDocument()
        document.beginInteraction()
        let annotation = document.make(.box, at: CGPoint(x: 0.2, y: 0.2), colorHex: "#FF0000", width: 4)
        document.insert(annotation)
        document.endInteraction()
        #expect(document.annotations.count == 1)
        #expect(document.canUndo)

        document.beginInteraction()
        document.update(annotation.moved(by: CGPoint(x: 0.1, y: 0.1)))
        document.endInteraction()
        #expect(abs(document.annotations[0].start.x - 0.3) < 0.000001)

        document.deleteSelected()
        #expect(document.annotations.isEmpty)
        document.undo()
        #expect(document.annotations.count == 1)
        document.redo()
        #expect(document.annotations.isEmpty)
    }

    @Test func annotationRendererBurnsMarksIntoPixels() throws {
        let image = try Fixture.quadrants(width: 200, height: 160)
        let redaction = Annotation(kind: .redact, start: CGPoint(x: 0, y: 0), end: CGPoint(x: 0.5, y: 0.5), colorHex: "#000000", width: 4)
        let arrow = Annotation(kind: .arrow, start: CGPoint(x: 0.6, y: 0.6), end: CGPoint(x: 0.9, y: 0.9), colorHex: "#FF0000", width: 4)
        let output = try AnnotationRenderer.render(image, annotations: [redaction, arrow])
        let hidden = try Fixture.pixel(output, x: 30, y: 25)
        #expect(hidden.red < 20 && hidden.green < 20 && hidden.blue < 20)
    }


    @Test func renderedAnnotationTextIsReadableAndUpright() throws {
        let context = try Fixture.context(width: 500, height: 260)
        context.setFillColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: 500, height: 260))
        let image = try #require(context.makeImage())
        let text = Annotation(kind: .text, start: CGPoint(x: 0.18, y: 0.3), end: CGPoint(x: 0.18, y: 0.3), text: "HELLO 123", colorHex: "#000000", width: 6)
        let output = try AnnotationRenderer.render(image, annotations: [text])
        let recognized = try ImageEngine.recognizeText(output)
        #expect(recognized.localizedCaseInsensitiveContains("HELLO"))
        #expect(recognized.contains("123"))
    }

    @Test func collageAndBackgroundAdditionHaveExpectedDimensions() throws {
        let first = try Fixture.quadrants(width: 300, height: 200)
        let second = try Fixture.quadrants(width: 200, height: 300)
        let collage = try ImageEngine.collage([first, second], layout: .grid, spacing: 24)
        #expect(collage.width == 2024)
        #expect(collage.height == 1000)
        let background = try ImageEngine.addBackground(first, colors: ["#112233"], padding: 20, shadowRadius: 0, shadowOpacity: 0)
        #expect(background.width == 340)
        #expect(background.height == 240)
    }

    @Test func gradientsUseEveryColourInTheChosenDirection() throws {
        let clear = try ImageEngine.bitmapContext(width: 100, height: 100).makeImage()
        let image = try #require(clear)
        func pixel(_ direction: GradientDirection, x: Int, y: Int) throws -> [Int] {
            let output = try ImageEngine.addBackground(image, colors: ["#FF0000", "#00FF00", "#0000FF"], direction: direction, padding: 0,
                                                       shadowRadius: 0, shadowOpacity: 0)
            let color = try #require(NSBitmapImageRep(cgImage: output).colorAt(x: x, y: y)) // y goes down
            return [color.redComponent, color.greenComponent, color.blueComponent].map { Int(($0 * 10).rounded()) }
        }
        let red = [10, 0, 0], green = [0, 10, 0], blue = [0, 0, 10]
        #expect(try pixel(.down, x: 50, y: 0) == red && pixel(.down, x: 50, y: 50) == green && pixel(.down, x: 50, y: 99) == blue)
        #expect(try pixel(.across, x: 0, y: 50) == red && pixel(.across, x: 99, y: 50) == blue)
        #expect(try pixel(.diagonal, x: 0, y: 0) == red && pixel(.diagonal, x: 99, y: 99) == blue)
        #expect(try pixel(.round, x: 50, y: 50) == red && pixel(.round, x: 0, y: 0) == blue)
    }


    @Test func visionBackgroundRemovalReturnsTransparentPNGSize() throws {
        guard let image = DemoImage.make(width: 700, height: 500) else {
            Issue.record("Demo image could not be created")
            return
        }
        let cutout = try ImageEngine.removeBackground(image)
        #expect(cutout.width == image.width)
        #expect(cutout.height == image.height)
        #expect(cutout.alphaInfo != .none)
    }


    @Test func animatedImagesLoadTheirFirstFrame() throws {
        let folder = try Fixture.folder()
        defer { Fixture.cleanup(folder) }
        let first = try Fixture.quadrants(width: 80, height: 60)
        let second = try Fixture.noisy(width: 80, height: 60)
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, UTType.gif.identifier as CFString, 2, nil) else {
            Issue.record("GIF destination unavailable")
            return
        }
        CGImageDestinationAddImage(destination, first, nil)
        CGImageDestinationAddImage(destination, second, nil)
        #expect(CGImageDestinationFinalize(destination))
        let url = folder.appendingPathComponent("animated.gif")
        try (data as Data).write(to: url)
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else {
            Issue.record("GIF source unavailable")
            return
        }
        #expect(CGImageSourceGetCount(source) == 2)
        let loaded = try ImageEngine.load(url)
        #expect(loaded.width == 80)
        #expect(loaded.height == 60)
    }

    @Test func generatedQRCodeCanBeRead() throws {
        guard let filter = CIFilter(name: "CIQRCodeGenerator") else {
            Issue.record("QR generator unavailable")
            return
        }
        filter.setValue(Data("https://example.com/navring".utf8), forKey: "inputMessage")
        filter.setValue("M", forKey: "inputCorrectionLevel")
        guard let output = filter.outputImage else {
            Issue.record("QR generation failed")
            return
        }
        let scaled = output.transformed(by: CGAffineTransform(scaleX: 12, y: 12))
        let image = try ImageEngine.render(scaled)
        let values = try ImageEngine.readBarcodes(image)
        #expect(values.contains("https://example.com/navring"))
    }

    @Test func visionOCRFindsGeneratedText() throws {
        let image = try Fixture.text("HELLO NAVRING 123")
        let text = try ImageEngine.recognizeText(image)
        #expect(text.localizedCaseInsensitiveContains("HELLO"))
        #expect(text.contains("123"))
    }

    @Test func shareSafelyAnalyzerFindsSensitiveTextWithRegion() throws {
        let image = try Fixture.text("Email jane@example.com")
        let regions = try PrivacyAnalyzer.analyze(image)
        #expect(regions.contains { $0.kind == .email })
        if let email = regions.first(where: { $0.kind == .email }) {
            #expect(email.rect.width > 0.01)
            #expect(email.rect.height > 0.01)
        }
    }

    @Test func redactionStylesReplaceTransparentStrokePatternAfterPNGRoundTrip() throws {
        let folder = try Fixture.folder()
        defer { Fixture.cleanup(folder) }
        let source = folder.appendingPathComponent("strokes.png")
        try Fixture.write(try Fixture.transparentStrokes(), to: source, format: .png)
        let loaded = try ImageEngine.load(source)
        let region = RedactionRegion(rect: CGRect(x: 40.0 / 120.0, y: 40.0 / 120.0, width: 40.0 / 120.0, height: 40.0 / 120.0),
                                     kind: .manual, text: "Manual")
        for style in RedactionStyle.allCases {
            var styled = region
            styled.style = style
            let redacted = try RedactionEngine.apply(loaded, regions: [styled])
            let decoded = try ImageEngine.decode(try RedactionEngine.encodeStripped(redacted, format: .png))
            let outside = try Fixture.pixel(decoded, x: 35, y: 60)
            var transparentInside = 0
            var exactStrokes = 0
            for y in 40..<80 {
                for x in 40..<80 {
                    let pixel = try Fixture.pixel(decoded, x: x, y: y)
                    if pixel.alpha < 250 { transparentInside += 1 }
                    let wasStroke = [40, 55, 79].contains(x) || [40, 55, 79].contains(y)
                    if wasStroke, abs(pixel.red - outside.red) < 6, abs(pixel.green - outside.green) < 6,
                       abs(pixel.blue - outside.blue) < 6, pixel.alpha > 240 { exactStrokes += 1 }
                }
            }
            #expect(transparentInside == 0, "\(style.rawValue) left transparency inside the covered area")
            #expect(exactStrokes < 30, "\(style.rawValue) left the one-pixel stroke pattern readable")
            #expect(outside.red > 240 && outside.alpha > 240)
            let outsideTransparency = try Fixture.pixel(decoded, x: 10, y: 10)
            #expect(outsideTransparency.alpha < 10)
        }
    }

    @Test func targetMegabytesMustBeFinitePositiveAndRepresentable() {
        #expect(validTargetBytes(megabytes: "1") == 1_000_000)
        #expect(validTargetBytes(megabytes: "0.5") == 500_000)
        #expect(validTargetBytes(megabytes: "inf") == nil)
        #expect(validTargetBytes(megabytes: "nan") == nil)
        #expect(validTargetBytes(megabytes: "1e20") == nil)
        #expect(validTargetBytes(megabytes: "0") == nil)
        #expect(validTargetBytes(megabytes: "-2") == nil)
    }

    @Test func exactFillAlwaysProducesRequestedOddAndEvenSizes() throws {
        for sourceSize in [(201, 200), (200, 201)] {
            let image = try Fixture.quadrants(width: sourceSize.0, height: sourceSize.1)
            for targetSize in [(200, 200), (201, 199)] {
                for mode in [ResizeMode.fit, .fill, .stretch] {
                    let output = try ImageEngine.resizedExact(image, width: targetSize.0, height: targetSize.1, mode: mode)
                    #expect(output.width == targetSize.0)
                    #expect(output.height == targetSize.1)
                }
            }
        }
    }

    @Test func conversionBatchKeepsSuccessesAndNamesFailures() async throws {
        let folder = try Fixture.folder()
        defer { Fixture.cleanup(folder) }
        let valid = folder.appendingPathComponent("valid.png")
        try Fixture.write(try Fixture.quadrants(width: 40, height: 30), to: valid)
        let missing = folder.appendingPathComponent("missing.png")
        let result = try await ImageEngine.convert([valid, missing], to: .png) { _ in }
        #expect(result.urls.count == 1)
        #expect(result.message == "Image converted")
        #expect(result.detail?.contains("missing.png") == true)
        do {
            _ = try await ImageEngine.convert([missing], to: .png) { _ in }
            Issue.record("A batch with no successes should throw")
        } catch {
            #expect(error.localizedDescription.contains("could not be opened"))
        }
    }

    @Test func streamingCollageFromURLsProducesExpectedCanvas() throws {
        let folder = try Fixture.folder()
        defer { Fixture.cleanup(folder) }
        let first = folder.appendingPathComponent("first.png")
        let second = folder.appendingPathComponent("second.png")
        try Fixture.write(try Fixture.quadrants(width: 300, height: 200), to: first)
        try Fixture.write(try Fixture.quadrants(width: 200, height: 300), to: second)
        let collage = try ImageEngine.collage(urls: [first, second], layout: .grid, spacing: 24)
        #expect(collage.width == 2024)
        #expect(collage.height == 1000)
    }

    @Test func streamingCollageKeepsTheFirstImageColourSpace() throws {
        let p3 = try #require(CGColorSpace(name: CGColorSpace.displayP3))
        let folder = try Fixture.folder()
        defer { Fixture.cleanup(folder) }
        let context = try Fixture.context(width: 30, height: 30, colorSpace: p3)
        context.setFillColor(try #require(CGColor(colorSpace: p3, components: [1, 0, 0, 1])))
        context.fill(CGRect(x: 0, y: 0, width: 30, height: 30))
        let first = folder.appendingPathComponent("wide.png")
        let second = folder.appendingPathComponent("plain.png")
        try Fixture.write(try #require(context.makeImage()), to: first)
        try Fixture.write(try Fixture.quadrants(width: 30, height: 30), to: second)
        let collage = try ImageEngine.collage(urls: [first, second], layout: .row, spacing: 0)
        #expect(collage.colorSpace?.name == p3.name)
    }

    @Test func cropRatioGeometryIsCentredAnchoredAndClamped() {
        let imageAspect = CGFloat(3.0 / 2.0)
        let initial = CGRect(x: 0.1, y: 0.1, width: 0.8, height: 0.8)
        let ratio = CGFloat(16.0 / 9.0)
        let applied = CropGeometry.applyingAspect(ratio, centeredOn: initial, imageAspect: imageAspect)
        #expect(abs(applied.midX - initial.midX) < 0.000001)
        #expect(abs(applied.midY - initial.midY) < 0.000001)
        #expect(abs((CropGeometry.aspectRatio(of: applied, imageAspect: imageAspect) ?? 0) - ratio) < 0.000001)
        #expect(applied.minX >= 0 && applied.minY >= 0 && applied.maxX <= 1 && applied.maxY <= 1)

        let start = CGRect(x: 0.2, y: 0.2, width: 0.4, height: 0.4)
        let resized = CropGeometry.resized(startRect: start, corner: .topLeft, to: CGPoint(x: 0.1, y: 0.1),
                                           aspectRatio: 1, imageAspect: imageAspect)
        #expect(abs(resized.maxX - start.maxX) < 0.000001)
        #expect(abs(resized.maxY - start.maxY) < 0.000001)
        #expect(abs((CropGeometry.aspectRatio(of: resized, imageAspect: imageAspect) ?? 0) - 1) < 0.000001)
        #expect(resized.minX >= 0 && resized.minY >= 0 && resized.maxX <= 1 && resized.maxY <= 1)

        let moved = CropGeometry.moved(CGRect(x: 0.8, y: 0.8, width: 0.15, height: 0.15), by: CGPoint(x: 0.1, y: 0.1))
        #expect(abs(moved.width - 0.15) < 0.000001)
        #expect(abs(moved.height - 0.15) < 0.000001)
        #expect(abs(moved.maxX - 1) < 0.000001)
        #expect(abs(moved.maxY - 1) < 0.000001)
    }

    @Test func keyboardResizeKeepsTheCropRatioAtTheEdges() {
        var crop = CGRect(x: 0.2, y: 0.2, width: 0.5, height: 0.75)
        for _ in 0..<30 { crop = CropGeometry.keyboardResized(crop, horizontalDelta: 0, verticalDelta: 0.05, aspectRatio: 1, imageAspect: 1.5) }
        #expect(abs((CropGeometry.aspectRatio(of: crop, imageAspect: 1.5) ?? 0) - 1) < 0.000001)
        #expect(crop.minX >= 0 && crop.maxX <= 1 && crop.minY >= 0 && crop.maxY <= 1.000001)
    }

    @MainActor @Test func redactionAreasWorkFromTheKeyboard() throws {
        let regions = [0.1, 0.5].map { RedactionRegion(rect: CGRect(x: $0, y: 0.4, width: 0.2, height: 0.2), kind: .manual, text: "Manual") }
        let canvas = RedactionCanvas(image: try Fixture.quadrants(width: 80, height: 60), regions: regions, selectedID: nil,
                                     onChange: { _ in }, onSelectionChange: { _ in })
        func press(_ characters: String, code: UInt16, _ modifiers: NSEvent.ModifierFlags = []) throws {
            canvas.keyDown(with: try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: modifiers, timestamp: 0, windowNumber: 0,
                                                               context: nil, characters: characters, charactersIgnoringModifiers: characters,
                                                               isARepeat: false, keyCode: code)))
        }
        #expect(canvas.acceptsFirstResponder)
        try press("]", code: 30)
        #expect(canvas.selectedID == regions[0].id)
        try press("[", code: 33)
        #expect(canvas.selectedID == regions[1].id)
        try press("", code: 124)
        try press("", code: 124, .option)
        #expect(abs(canvas.regions[1].rect.minX - 0.51) < 0.0001)
        #expect(abs(canvas.regions[1].rect.width - 0.21) < 0.0001)
        try press("", code: 51)
        #expect(canvas.regions.map(\.id) == [regions[0].id])
    }
}

extension ImagesTests {
    @Test func aSquareCropStaysSquare() throws {
        for (width, height) in [(201, 200), (201, 150), (1201, 1200), (320, 240)] {
            let image = try Fixture.quadrants(width: width, height: height)
            let rect = CropGeometry.applyingAspect(1, centeredOn: CGRect(x: 0.1, y: 0.1, width: 0.8, height: 0.8), imageAspect: CGFloat(width) / CGFloat(height))
            let output = try ImageEngine.cropped(image, normalizedTopLeftRect: rect)
            #expect(output.width == output.height)
        }
    }
}

extension ImagesTests {
    @Test func aLoadedPictureDoesNotFollowItsFile() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("navring-load-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appendingPathComponent("a.png")
        func solid(_ value: CGFloat) throws -> Data {
            let context = try ImageEngine.bitmapContext(width: 64, height: 64)
            context.setFillColor(CGColor(srgbRed: value, green: value, blue: value, alpha: 1))
            context.fill(CGRect(x: 0, y: 0, width: 64, height: 64))
            return try ImageEngine.encode(#require(context.makeImage()), format: .png)
        }
        try solid(1).write(to: url)
        let shown = try ImageEngine.load(url)
        // Written into the same file, not swapped for another one
        let handle = try FileHandle(forWritingTo: url)
        try handle.truncate(atOffset: 0)
        try handle.write(contentsOf: solid(0))
        try handle.close()
        let context = try ImageEngine.bitmapContext(width: 1, height: 1)
        context.draw(shown, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        #expect(try #require(context.data).load(as: UInt8.self) == 255)
    }

    @Test func aSquareDrawnOnThePreviewIsSquareInFull() throws {
        let image = try Fixture.quadrants(width: 4000, height: 1001)
        // The preview is 1600 by 400
        let rect = CropGeometry.applyingAspect(1, centeredOn: CGRect(x: 0.3, y: 0, width: 0.4, height: 1), imageAspect: 4)
        let output = try ImageEngine.cropped(image, normalizedTopLeftRect: rect, aspectRatio: 1)
        #expect(output.width == output.height)
        #expect(throws: ToolError.self) { _ = try ImageEngine.cropped(image, normalizedTopLeftRect: CGRect(x: 0.5, y: 0.5, width: 0, height: 0)) }
    }

    @Test func collagesStayWithinTheirMemoryLimit() {
        for layout in CollageLayout.allCases {
            for count in [2, 7, 400] {
                let size = ImageEngine.collageMetrics(count: count, layout: layout, spacing: 120, maxPixels: 3_000_000)
                #expect(size.width * size.height <= 3_000_000 && size.cell > 0)
            }
        }
        #expect(ImageEngine.collageMetrics(count: 4, layout: .grid, spacing: 24, maxPixels: ImageEngine.collagePixelLimit).cell == 1000)
    }
}

extension ImagesTests {
    @Test func anAddressIsCoveredWholeWhenItsPostcodeLooksLikeACode() throws {
        let text = "5 Orchard Road, Singapore 238801"
        let address = try #require(PrivacyClassifier.matches(in: text).first { $0.kind == .address })
        #expect(address.range == NSRange(location: 0, length: text.count))
    }

    @MainActor @Test(arguments: [false, true]) func rotatingTurnsRightEvenWhenMirrored(mirrored: Bool) throws {
        let document = CropDocument()
        document.flipHorizontal = mirrored
        func shown() throws -> CGImage {
            try cropTransformed(try Fixture.quadrants(width: 80, height: 60), rotation: document.rotation,
                                flipHorizontal: document.flipHorizontal, flipVertical: document.flipVertical)
        }
        let before = try Fixture.pixel(try shown(), x: 5, y: 5)
        document.rotateRight()
        // A turn to the right takes the top left corner to the top right
        let after = try shown()
        #expect(try Fixture.pixel(after, x: after.width - 5, y: 5) == before)
    }

    @Test func aSmallerCopyHasNoFadedEdge() throws {
        let output = try ImageEngine.resized(try Fixture.quadrants(width: 1001, height: 667), maxDimension: 500)
        #expect(output.width == 500 && output.height == 333)
        #expect(try Fixture.pixel(output, x: output.width - 1, y: output.height - 1).alpha == 255)
        #expect(try Fixture.pixel(output, x: 0, y: 0).alpha == 255)
    }

    @MainActor @Test func stepsStayInOrderAfterUndo() {
        let document = AnnotationDocument()
        for _ in 1...2 {
            document.beginInteraction()
            document.insert(document.make(.step, at: .zero, colorHex: "#FF0000", width: 4))
            document.endInteraction()
        }
        document.undo()
        #expect(document.make(.step, at: .zero, colorHex: "#FF0000", width: 4).step == 2)
    }

    @MainActor @Test func aClickWithoutADragChangesNothing() throws {
        let image = try Fixture.quadrants(width: 100, height: 100)
        func click(_ view: NSView) throws {
            let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 200, height: 200), styleMask: [.borderless], backing: .buffered, defer: true)
            window.isReleasedWhenClosed = false
            window.contentView = view
            func event(_ type: NSEvent.EventType) throws -> NSEvent {
                try #require(NSEvent.mouseEvent(with: type, location: CGPoint(x: 100, y: 185), modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber,
                                                context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
            }
            view.mouseDown(with: try event(.leftMouseDown))
            view.mouseUp(with: try event(.leftMouseUp))
        }
        let crop = CropDocument(), before = crop.cropRect
        try click(CropCanvas(image: image, document: crop))
        #expect(crop.cropRect == before)

        let annotations = AnnotationDocument()
        let canvas = AnnotationCanvas(image: image, document: annotations)
        canvas.tool = .box
        try click(canvas)
        #expect(annotations.annotations.isEmpty && !annotations.canUndo)

        // A found area as thin as a line of text in a very tall screenshot must stay covered
        let thin = RedactionRegion(rect: CGRect(x: 0.498, y: 0, width: 0.004, height: 1), kind: .email, text: "")
        var regions = [thin], selected: UUID?
        try click(RedactionCanvas(image: image, regions: regions, selectedID: nil, onChange: { regions = $0 }, onSelectionChange: { selected = $0 }))
        #expect(regions == [thin] && selected == thin.id)
    }

    @Test func anArrowEndsAtItsTip() throws {
        let image = try Fixture.quadrants(width: 900, height: 900)
        let arrow = Annotation(kind: .arrow, start: CGPoint(x: 0.1, y: 0.25), end: CGPoint(x: 0.4, y: 0.25), colorHex: "#00FFFF", width: 20)
        let output = try AnnotationRenderer.render(image, annotations: [arrow])
        #expect(try Fixture.pixel(output, x: 365, y: 225) == Fixture.pixel(image, x: 365, y: 225))
        #expect(try Fixture.pixel(output, x: 340, y: 225) != Fixture.pixel(image, x: 340, y: 225))
    }

    @Test func areasDrawnByHandAreNotCountedAsFound() {
        func area(_ kind: SensitiveKind) -> RedactionRegion { RedactionRegion(rect: .zero, kind: kind, text: "") }
        #expect(ShareSafelyToolView.foundText([area(.manual)]).hasPrefix("No private details"))
        #expect(ShareSafelyToolView.foundText([area(.manual), area(.email)]) == "1 possible detail found")
    }

    /// The canvas keeps the scaled picture, so a new picture or window size has to replace it.
    @MainActor @Test func canvasShowsTheCurrentPictureAtTheCurrentSize() throws {
        func filled(_ red: CGFloat) throws -> CGImage {
            let context = try Fixture.context(width: 400, height: 200)
            context.setFillColor(CGColor(srgbRed: red, green: 0, blue: 0, alpha: 1))
            context.fill(CGRect(x: 0, y: 0, width: 400, height: 200))
            return try #require(context.makeImage())
        }
        let canvas = RedactionCanvas(image: try filled(1), regions: [], selectedID: nil, onChange: { _ in }, onSelectionChange: { _ in })
        func red(width: CGFloat, height: CGFloat, x: Int, y: Int) throws -> CGFloat {
            canvas.frame = NSRect(x: 0, y: 0, width: width, height: height)
            let rep = try #require(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(width), pixelsHigh: Int(height), bitsPerSample: 8,
                                                    samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
            canvas.cacheDisplay(in: canvas.bounds, to: rep)
            return try #require(rep.colorAt(x: x, y: y)).redComponent
        }
        #expect(try red(width: 224, height: 124, x: 112, y: 62) > 0.8)
        #expect(try red(width: 224, height: 124, x: 112, y: 5) < 0.3)
        // Taller than before: the picture now reaches further down
        #expect(try red(width: 424, height: 224, x: 212, y: 200) > 0.8)
        canvas.image = try filled(0)
        #expect(try red(width: 424, height: 224, x: 212, y: 112) < 0.1)
    }
}
