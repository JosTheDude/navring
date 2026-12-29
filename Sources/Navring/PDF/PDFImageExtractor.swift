import CoreGraphics
import PDFKit

struct PDFEmbeddedImage {
    var pageIndex: Int
    var frame: CGRect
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
    var widthValue = CGPDFInteger(0), heightValue = CGPDFInteger(0)
    guard CGPDFDictionaryGetInteger(dictionary, "Width", &widthValue),
          CGPDFDictionaryGetInteger(dictionary, "Height", &heightValue), widthValue > 0, heightValue > 0 else { return }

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
    state.images.append(PDFEmbeddedImage(pageIndex: state.pageIndex, frame: frame, pixelSize: CGSize(width: widthValue, height: heightValue)))
}

enum PDFImageExtractor {
    static func images(in document: PDFDocument) -> [PDFEmbeddedImage] {
        var result: [PDFEmbeddedImage] = []
        for pageIndex in 0..<document.pageCount {
            guard let page = document.page(at: pageIndex) else { continue }
            result.append(contentsOf: images(on: page, pageIndex: pageIndex))
        }
        return result
    }

    static func images(on page: PDFPage, pageIndex: Int) -> [PDFEmbeddedImage] {
        guard let pdfPage = page.pageRef else { return [] }
        let contentStream = CGPDFContentStreamCreateWithPage(pdfPage)
        guard let table = CGPDFOperatorTableCreate() else { return [] }
        let state = PDFImageScanState()
        state.pageIndex = pageIndex
        CGPDFOperatorTableSetCallback(table, "cm", pdfScanCM)
        CGPDFOperatorTableSetCallback(table, "q", pdfScanPush)
        CGPDFOperatorTableSetCallback(table, "Q", pdfScanPop)
        CGPDFOperatorTableSetCallback(table, "Do", pdfScanDo)
        let opaque = Unmanaged.passUnretained(state).toOpaque()
        let scanner = CGPDFScannerCreate(contentStream, table, opaque)
        _ = CGPDFScannerScan(scanner)
        return state.images
    }

    static func pageHasImages(_ page: PDFPage) -> Bool {
        guard let document = page.document else { return false }
        return !images(on: page, pageIndex: document.index(for: page)).isEmpty
    }
}
