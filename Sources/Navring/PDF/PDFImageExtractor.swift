import AppKit
import CoreGraphics
import PDFKit

struct PDFEmbeddedImage {
    var pageIndex: Int
    var frame: CGRect
    var image: NSImage
    var pixelSize: CGSize
}

private final class PDFImageScanState {
    var pageIndex = 0
    var ctm = CGAffineTransform.identity
    var stack: [CGAffineTransform] = []
    var images: [PDFEmbeddedImage] = []
}

private func pdfScanState(_ info: UnsafeMutableRawPointer?) -> PDFImageScanState? {
    guard let info else { return nil }
    return Unmanaged<PDFImageScanState>.fromOpaque(info).takeUnretainedValue()
}

private func pdfScanCM(scanner: CGPDFScannerRef, info: UnsafeMutableRawPointer?) {
    guard let state = pdfScanState(info) else { return }
    var f = CGPDFReal(0), e = CGPDFReal(0), d = CGPDFReal(0), c = CGPDFReal(0), b = CGPDFReal(0), a = CGPDFReal(0)
    guard CGPDFScannerPopNumber(scanner, &f), CGPDFScannerPopNumber(scanner, &e),
          CGPDFScannerPopNumber(scanner, &d), CGPDFScannerPopNumber(scanner, &c),
          CGPDFScannerPopNumber(scanner, &b), CGPDFScannerPopNumber(scanner, &a) else { return }
    let matrix = CGAffineTransform(a: a, b: b, c: c, d: d, tx: e, ty: f)
    state.ctm = matrix.concatenating(state.ctm)
}

private func pdfScanPush(scanner: CGPDFScannerRef, info: UnsafeMutableRawPointer?) {
    guard let state = pdfScanState(info) else { return }
    state.stack.append(state.ctm)
}

private func pdfScanPop(scanner: CGPDFScannerRef, info: UnsafeMutableRawPointer?) {
    guard let state = pdfScanState(info), let last = state.stack.popLast() else { return }
    state.ctm = last
}

private func pdfScanDo(scanner: CGPDFScannerRef, info: UnsafeMutableRawPointer?) {
    guard let state = pdfScanState(info) else { return }
    var namePointer: UnsafePointer<CChar>?
    guard CGPDFScannerPopName(scanner, &namePointer), let namePointer else { return }
    let name = String(cString: namePointer)
    let contentStream = CGPDFScannerGetContentStream(scanner)
    guard let object = CGPDFContentStreamGetResource(contentStream, "XObject", name) else { return }
    var stream: CGPDFStreamRef?
    guard CGPDFObjectGetValue(object, CGPDFObjectType.stream, &stream), let stream,
          let dictionary = CGPDFStreamGetDictionary(stream) else { return }
    var subtypePointer: UnsafePointer<CChar>?
    guard CGPDFDictionaryGetName(dictionary, "Subtype", &subtypePointer), let subtypePointer,
          String(cString: subtypePointer) == "Image" else { return }
    guard let image = decodePDFImageStream(stream) else { return }

    let unit = CGRect(x: 0, y: 0, width: 1, height: 1)
    let points = [
        CGPoint(x: unit.minX, y: unit.minY), CGPoint(x: unit.maxX, y: unit.minY),
        CGPoint(x: unit.minX, y: unit.maxY), CGPoint(x: unit.maxX, y: unit.maxY),
    ].map { $0.applying(state.ctm) }
    guard var minX = points.first?.x, var minY = points.first?.y else { return }
    var maxX = minX, maxY = minY
    for point in points.dropFirst() {
        minX = min(minX, point.x); minY = min(minY, point.y)
        maxX = max(maxX, point.x); maxY = max(maxY, point.y)
    }
    let frame = CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
    let pixelSize = image.cgImage(forProposedRect: nil, context: nil, hints: nil).map {
        CGSize(width: $0.width, height: $0.height)
    } ?? image.size
    state.images.append(PDFEmbeddedImage(pageIndex: state.pageIndex, frame: frame, image: image, pixelSize: pixelSize))
}

private func decodePDFImageStream(_ stream: CGPDFStreamRef) -> NSImage? {
    guard let dictionary = CGPDFStreamGetDictionary(stream) else { return nil }
    var widthValue = CGPDFInteger(0), heightValue = CGPDFInteger(0), bitsValue = CGPDFInteger(8)
    guard CGPDFDictionaryGetInteger(dictionary, "Width", &widthValue),
          CGPDFDictionaryGetInteger(dictionary, "Height", &heightValue) else { return nil }
    _ = CGPDFDictionaryGetInteger(dictionary, "BitsPerComponent", &bitsValue)
    let width = Int(widthValue), height = Int(heightValue), bits = Int(bitsValue)
    // Sizes come from the file: absurd ones would overflow the arithmetic below
    guard (1...65_535).contains(width), (1...65_535).contains(height), bits == 8 else { return nil }

    var format = CGPDFDataFormat.raw
    guard let cfData = CGPDFStreamCopyData(stream, &format) else { return nil }
    let data = cfData as Data

    if format != .raw, let image = NSImage(data: data) {
        return image
    }

    let pixels = width * height
    guard pixels > 0 else { return nil }
    let components: Int
    if data.count >= pixels * 4 { components = 4 }
    else if data.count >= pixels * 3 { components = 3 }
    else if data.count >= pixels { components = 1 }
    else { return nil }

    let colorSpace: CGColorSpace
    let bitmapInfo: CGBitmapInfo
    let bytesPerRow = width * components
    if components == 1 {
        colorSpace = CGColorSpaceCreateDeviceGray()
        bitmapInfo = CGBitmapInfo(rawValue: CGImageAlphaInfo.none.rawValue)
    } else if components == 3 {
        colorSpace = CGColorSpaceCreateDeviceRGB()
        bitmapInfo = CGBitmapInfo(rawValue: CGImageAlphaInfo.none.rawValue)
    } else {
        colorSpace = CGColorSpaceCreateDeviceRGB()
        bitmapInfo = CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipFirst.rawValue)
    }
    guard let provider = CGDataProvider(data: data.prefix(bytesPerRow * height) as CFData),
          let cg = CGImage(width: width, height: height, bitsPerComponent: 8,
                           bitsPerPixel: components * 8, bytesPerRow: bytesPerRow,
                           space: colorSpace, bitmapInfo: bitmapInfo, provider: provider,
                           decode: nil, shouldInterpolate: true, intent: .defaultIntent) else { return nil }
    return NSImage(cgImage: cg, size: NSSize(width: width, height: height))
}

enum PDFImageExtractor {
    static func images(in document: PDFDocument) -> [PDFEmbeddedImage] {
        var result: [PDFEmbeddedImage] = []
        for pageIndex in 0..<document.pageCount {
            guard let page = document.page(at: pageIndex), let pdfPage = page.pageRef else { continue }
            let contentStream = CGPDFContentStreamCreateWithPage(pdfPage)
            guard let table = CGPDFOperatorTableCreate() else { continue }
            let state = PDFImageScanState()
            state.pageIndex = pageIndex
            CGPDFOperatorTableSetCallback(table, "cm", pdfScanCM)
            CGPDFOperatorTableSetCallback(table, "q", pdfScanPush)
            CGPDFOperatorTableSetCallback(table, "Q", pdfScanPop)
            CGPDFOperatorTableSetCallback(table, "Do", pdfScanDo)
            let opaque = Unmanaged.passUnretained(state).toOpaque()
            let scanner = CGPDFScannerCreate(contentStream, table, opaque)
            _ = CGPDFScannerScan(scanner)
            result.append(contentsOf: state.images)
        }
        return result
    }

    static func pageHasImages(_ page: PDFPage) -> Bool {
        guard let document = page.document, let pdfPage = page.pageRef else { return false }
        let index = document.index(for: page)
        let contentStream = CGPDFContentStreamCreateWithPage(pdfPage)
        guard let table = CGPDFOperatorTableCreate() else { return false }
        let state = PDFImageScanState()
        state.pageIndex = index
        CGPDFOperatorTableSetCallback(table, "cm", pdfScanCM)
        CGPDFOperatorTableSetCallback(table, "q", pdfScanPush)
        CGPDFOperatorTableSetCallback(table, "Q", pdfScanPop)
        CGPDFOperatorTableSetCallback(table, "Do", pdfScanDo)
        let opaque = Unmanaged.passUnretained(state).toOpaque()
        let scanner = CGPDFScannerCreate(contentStream, table, opaque)
        _ = CGPDFScannerScan(scanner)
        return !state.images.isEmpty
    }
}
