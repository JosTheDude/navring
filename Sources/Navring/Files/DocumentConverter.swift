import AppKit
import Foundation
import WebKit

enum DocumentTarget: String, CaseIterable, Sendable {
    case pdf, word, rtf, html, text

    var title: String {
        switch self {
        case .pdf: "PDF"
        case .word: "Word"
        case .rtf: "RTF"
        case .html: "HTML"
        case .text: "Text"
        }
    }

    var fileExtension: String {
        switch self {
        case .pdf: "pdf"
        case .word: "docx"
        case .rtf: "rtf"
        case .html: "html"
        case .text: "txt"
        }
    }
}

enum DocumentConverter {
    private static let pdfExtensions: Set<String> = ["doc", "docx", "rtf", "rtfd", "txt", "md", "markdown", "html", "htm", "webarchive"]
    private static let officeExtensions: Set<String> = ["doc", "docx", "rtf", "rtfd", "html", "htm", "txt", "md", "markdown"]

    static func supports(_ url: URL, target: DocumentTarget) -> Bool {
        let ext = url.pathExtension.lowercased()
        return target == .pdf ? pdfExtensions.contains(ext) : officeExtensions.contains(ext)
    }

    static func convert(_ source: URL, to target: DocumentTarget) async throws -> URL {
        guard supports(source, target: target) else {
            throw ToolError("\(source.lastPathComponent) cannot be converted to \(target.title).")
        }
        let destination = Output.sibling(of: source, ext: target.fileExtension)
        switch target {
        case .pdf:
            let html = try htmlForPDF(source)
            let page = ["html", "htm"].contains(source.pathExtension.lowercased()) ? source : nil
            let data = try await WebPDFRenderer().render(html: html, page: page)
            try await Output.write(to: destination) { temp in try data.write(to: temp, options: [.atomic]) }
        case .word, .rtf, .html, .text:
            let data = try await officeData(source, target: target)
            try await Output.write(to: destination) { temp in try data.write(to: temp, options: [.atomic]) }
        }
        return destination
    }

    private static func officeData(_ source: URL, target: DocumentTarget) async throws -> Data {
        let attributed = try await loadAttributedString(source)
        let data: Data
        switch target {
        case .word:
            data = try attributed.data(from: NSRange(location: 0, length: attributed.length),
                                       documentAttributes: [.documentType: NSAttributedString.DocumentType.officeOpenXML])
        case .rtf:
            data = try attributed.data(from: NSRange(location: 0, length: attributed.length),
                                       documentAttributes: [.documentType: NSAttributedString.DocumentType.rtf])
        case .html:
            data = try attributed.data(from: NSRange(location: 0, length: attributed.length),
                                       documentAttributes: [.documentType: NSAttributedString.DocumentType.html])
        case .text:
            guard let textData = attributed.string.data(using: .utf8) else { throw ToolError("The text could not be written.") }
            data = textData
        case .pdf:
            throw ToolError("PDF conversion is handled separately.")
        }
        return data
    }

    private static func loadAttributedString(_ source: URL) async throws -> NSAttributedString {
        switch source.pathExtension.lowercased() {
        case "html", "htm":
            return try await attributedHTML(stringContents(of: source), baseURL: source)
        case "webarchive":
            return try await attributedHTML(webArchiveHTML(at: source), baseURL: nil)
        default:
            return try loadDocument(source)
        }
    }

    private static func loadDocument(_ source: URL) throws -> NSAttributedString {
        let ext = source.pathExtension.lowercased()
        switch ext {
        case "doc", "docx", "rtf", "rtfd", "txt", "md", "markdown":
            let type: NSAttributedString.DocumentType
            switch ext {
            case "doc": type = .docFormat
            case "docx": type = .officeOpenXML
            case "rtf": type = .rtf
            case "rtfd": type = .rtfd
            default: type = .plain
            }
            let options: [NSAttributedString.DocumentReadingOptionKey: Any] = [.documentType: type, .characterEncoding: String.Encoding.utf8.rawValue]
            // Older text files are not UTF-8
            if type == .plain { return try NSAttributedString(data: Data(stringContents(of: source).utf8), options: options, documentAttributes: nil) }
            return try NSAttributedString(url: source, options: options, documentAttributes: nil)
        default:
            throw ToolError("\(source.lastPathComponent) is not a document Navring can convert.")
        }
    }

    /// Reading HTML starts WebKit, which crashes unless that happens on the main thread.
    @MainActor private static func attributedHTML(_ html: String, baseURL: URL?) throws -> NSAttributedString {
        guard let data = html.data(using: .utf8) else { throw ToolError("The HTML could not be read.") }
        var options: [NSAttributedString.DocumentReadingOptionKey: Any] = [
            .documentType: NSAttributedString.DocumentType.html,
            .characterEncoding: String.Encoding.utf8.rawValue,
            .timeout: 30,
            .webResourceLoadDelegate: HTMLResourceLoadBlocker(),
        ]
        if let baseURL { options[.baseURL] = baseURL }
        guard let preferences = HTMLResourceLoadBlocker.preferences() else {
            throw ToolError("Safe HTML conversion is not available on this system.")
        }
        options[.webPreferences] = preferences
        return try NSAttributedString(data: data, options: options, documentAttributes: nil)
    }

    static func htmlForPDF(_ source: URL) throws -> String {
        switch source.pathExtension.lowercased() {
        case "html", "htm":
            return try stringContents(of: source)
        case "webarchive":
            return try webArchiveHTML(at: source)
        case "md", "markdown":
            return wrappedHTML(markdownToHTML(try stringContents(of: source)), title: source.deletingPathExtension().lastPathComponent)
        case "txt":
            return wrappedHTML("<pre>" + escapeHTML(try stringContents(of: source)) + "</pre>", title: source.deletingPathExtension().lastPathComponent)
        case "doc", "docx", "rtf", "rtfd":
            let attributed = try loadDocument(source)
            let data = try attributed.data(from: NSRange(location: 0, length: attributed.length),
                                           documentAttributes: [.documentType: NSAttributedString.DocumentType.html])
            guard let html = String(data: data, encoding: .utf8) else { throw ToolError("The document could not be read.") }
            return html
        default:
            throw ToolError("\(source.lastPathComponent) cannot be converted to PDF.")
        }
    }

    static func webArchiveHTML(at url: URL) throws -> String {
        let data = try Data(contentsOf: url)
        guard let archive = try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
              let main = archive["WebMainResource"] as? [String: Any],
              let mainData = main["WebResourceData"] as? Data,
              var html = decodeText(mainData) else {
            throw ToolError("The web archive could not be read.")
        }
        if let resources = archive["WebSubresources"] as? [[String: Any]] {
            for resource in resources {
                guard let resourceURL = resource["WebResourceURL"] as? String,
                      let resourceData = resource["WebResourceData"] as? Data else { continue }
                let rawMIME = resource["WebResourceMIMEType"] as? String ?? "application/octet-stream"
                let mime = rawMIME.allSatisfy { $0.isLetter || $0.isNumber || $0 == "/" || $0 == "+" || $0 == "-" || $0 == "." } ? rawMIME : "application/octet-stream"
                let dataURL = "data:\(mime);base64,\(resourceData.base64EncodedString())"
                for address in [resourceURL, resourceURL.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed)].compactMap({ $0 }) {
                    // A very short address can occur thousands of times, each replaced by the whole resource
                    let uses = html.components(separatedBy: address).count - 1
                    guard html.utf8.count + uses * dataURL.utf8.count <= 200_000_000 else { throw ToolError("The web archive is too large to convert.") }
                    html = html.replacingOccurrences(of: address, with: dataURL)
                }
            }
        }
        return html
    }

    static func markdownToHTML(_ markdown: String) -> String {
        var html: [String] = []
        var openList = false
        for line in markdown.split(separator: "\n", omittingEmptySubsequences: false).map(String.init) {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty {
                if openList { html.append("</ul>"); openList = false }
                continue
            }
            if trimmed.hasPrefix("#") {
                if openList { html.append("</ul>"); openList = false }
                let level = min(6, trimmed.prefix { $0 == "#" }.count)
                let text = trimmed.dropFirst(level).trimmingCharacters(in: .whitespaces)
                html.append("<h\(level)>\(inlineMarkdown(text))</h\(level)>")
            } else if trimmed.hasPrefix("- ") || trimmed.hasPrefix("* ") {
                if !openList { html.append("<ul>"); openList = true }
                html.append("<li>\(inlineMarkdown(String(trimmed.dropFirst(2))))</li>")
            } else {
                if openList { html.append("</ul>"); openList = false }
                html.append("<p>\(inlineMarkdown(trimmed))</p>")
            }
        }
        if openList { html.append("</ul>") }
        return html.joined(separator: "\n")
    }

    static func inlineMarkdown(_ text: String) -> String {
        var result = escapeHTML(text)
        result = replacingOne(#"`([^`]+)`"#, in: result) { "<code>\($0)</code>" }
        result = replacingOne(#"\*\*([^*]+)\*\*"#, in: result) { "<strong>\($0)</strong>" }
        result = replacingOne(#"\*([^*]+)\*"#, in: result) { "<em>\($0)</em>" }
        result = replacingTwo(#"\[([^\]]+)\]\(([^)]+)\)"#, in: result) { "<a href=\"\($1)\">\($0)</a>" }
        return result
    }

    static func wrappedHTML(_ body: String, title: String) -> String {
        """
        <!doctype html><html><head><meta charset="utf-8"><title>\(escapeHTML(title))</title>
        <style>
        body { font-family: -apple-system, sans-serif; margin: 56px; line-height: 1.45; color: #111; }
        pre { white-space: pre-wrap; font-family: ui-monospace, monospace; }
        code { background: #f2f2f2; padding: 1px 4px; border-radius: 4px; }
        </style></head><body>
        \(body)
        </body></html>
        """
    }

    static func escapeHTML(_ text: String) -> String {
        text.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
    }

    private static func replacingOne(_ pattern: String, in text: String, replacement: (String) -> String) -> String {
        guard let expression = try? NSRegularExpression(pattern: pattern) else { return text }
        var result = ""
        var cursor = text.startIndex
        for match in expression.matches(in: text, range: NSRange(text.startIndex..<text.endIndex, in: text)) {
            guard let range = Range(match.range, in: text), let first = Range(match.range(at: 1), in: text) else { continue }
            result += text[cursor..<range.lowerBound]
            result += replacement(String(text[first]))
            cursor = range.upperBound
        }
        result += text[cursor...]
        return result
    }

    private static func replacingTwo(_ pattern: String, in text: String, replacement: (String, String) -> String) -> String {
        guard let expression = try? NSRegularExpression(pattern: pattern) else { return text }
        var result = ""
        var cursor = text.startIndex
        for match in expression.matches(in: text, range: NSRange(text.startIndex..<text.endIndex, in: text)) {
            guard let range = Range(match.range, in: text),
                  let first = Range(match.range(at: 1), in: text),
                  let second = Range(match.range(at: 2), in: text) else { continue }
            result += text[cursor..<range.lowerBound]
            result += replacement(String(text[first]), String(text[second]))
            cursor = range.upperBound
        }
        result += text[cursor...]
        return result
    }

    private static func stringContents(of url: URL) throws -> String {
        let data = try Data(contentsOf: url)
        guard let text = decodeText(data) else { throw ToolError("\(url.lastPathComponent) is not readable text.") }
        return text
    }

    private static func decodeText(_ data: Data) -> String? {
        if let text = String(data: data, encoding: .utf8) { return text }
        // Nearly any bytes pass as UTF-16, so it needs its mark
        if data.starts(with: [0xFF, 0xFE]) || data.starts(with: [0xFE, 0xFF]) { return String(data: data, encoding: .utf16) }
        return String(data: data, encoding: .windowsCP1252) ?? String(data: data, encoding: .isoLatin1)
    }
}

final class HTMLResourceLoadBlocker: NSObject {
    @objc(webView:identifierForInitialRequest:fromDataSource:)
    func identifier(_ sender: Any, forInitialRequest request: URLRequest, from dataSource: Any) -> Any {
        request.url ?? request
    }

    @objc(webView:resource:willSendRequest:redirectResponse:fromDataSource:)
    func willSend(_ sender: Any, resource identifier: Any, willSend request: URLRequest, redirectResponse: URLResponse?, from dataSource: Any) -> URLRequest? {
        guard let scheme = request.url?.scheme?.lowercased(),
              ["about", "data", "file"].contains(scheme) else { return nil }
        return request
    }

    @objc(webView:resource:didReceiveAuthenticationChallenge:fromDataSource:)
    func didReceiveAuthenticationChallenge(_ sender: Any, resource identifier: Any, didReceive challenge: URLAuthenticationChallenge, from dataSource: Any) {
        challenge.sender?.cancel(challenge)
    }

    static func preferences() -> NSObject? {
        guard Bundle(path: "/System/Library/Frameworks/WebKit.framework")?.load() == true,
              let type = NSClassFromString("WebPreferences") as? NSObject.Type else { return nil }
        let preferences = type.init()
        guard preferences.responds(to: Selector(("setJavaScriptEnabled:"))),
              preferences.responds(to: Selector(("setJavaScriptCanOpenWindowsAutomatically:"))) else { return nil }
        preferences.setValue(false, forKey: "javaScriptEnabled")
        preferences.setValue(false, forKey: "javaScriptCanOpenWindowsAutomatically")
        guard preferences.value(forKey: "javaScriptEnabled") as? Bool == false,
              preferences.value(forKey: "javaScriptCanOpenWindowsAutomatically") as? Bool == false else { return nil }
        return preferences
    }
}

@MainActor final class WebPDFRenderer: NSObject, WKNavigationDelegate {
    private var webView: WKWebView?
    private var loadContinuation: CheckedContinuation<Void, Error>?
    private var printContinuation: CheckedContinuation<Data, Error>?
    private var printOperation: NSPrintOperation?
    private var printingWebView: WKWebView?
    private var printWindow: NSWindow?
    private var printOutputURL: URL?
    private var printKeepsake: WebPDFRenderer?
    private var timeoutTask: Task<Void, Never>?
    private var scratch: URL?

    /// `page` is the file itself when it is already HTML, so pictures beside it load.
    func render(html: String, page: URL?) async throws -> Data {
        let paperSize = NSPrintInfo().paperSize
        let configuration = WKWebViewConfiguration()
        configuration.defaultWebpagePreferences.allowsContentJavaScript = false
        configuration.websiteDataStore = .nonPersistent()
        let scratch = FileManager.default.temporaryDirectory.appendingPathComponent("navring-content-rules-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: scratch, withIntermediateDirectories: true)
        self.scratch = scratch
        defer {
            if let scratch = self.scratch { try? FileManager.default.removeItem(at: scratch) }
            self.scratch = nil
        }
        guard let store = WKContentRuleListStore(url: scratch) else {
            throw ToolError("The network blocker could not be prepared.")
        }
        let rules = try await compileNetworkBlockList(store: store)
        configuration.userContentController.add(rules)
        let view = WKWebView(frame: NSRect(origin: .zero, size: paperSize), configuration: configuration)
        view.appearance = NSAppearance(named: .aqua)
        view.navigationDelegate = self
        webView = view
        timeoutTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(30))
            guard !Task.isCancelled else { return }
            self?.timedOut()
        }
        defer {
            timeoutTask?.cancel()
            timeoutTask = nil
            webView = nil
            loadContinuation = nil
        }
        return try await withTaskCancellationHandler {
            try await load(html: html, page: page, in: view)
            try Task.checkCancellation()
            let data = try await printPDF(in: view, paperSize: paperSize)
            try Task.checkCancellation()
            return data
        } onCancel: {
            Task { @MainActor [weak self] in
                self?.cancelWork()
            }
        }
    }

    private func load(html: String, page: URL?, in view: WKWebView) async throws {
        try await withCheckedThrowingContinuation { continuation in
            self.loadContinuation = continuation
            if let page { view.loadFileURL(page, allowingReadAccessTo: page.deletingLastPathComponent()) }
            else { view.loadHTMLString(html, baseURL: nil) }
        }
    }

    private func printPDF(in view: WKWebView, paperSize: CGSize) async throws -> Data {
        let output = Output.temporary(ext: "pdf")
        let printInfo = NSPrintInfo()
        printInfo.paperSize = paperSize
        printInfo.topMargin = 36
        printInfo.bottomMargin = 36
        printInfo.leftMargin = 36
        printInfo.rightMargin = 36
        printInfo.isHorizontallyCentered = false
        printInfo.isVerticallyCentered = false
        printInfo.jobDisposition = .save
        printInfo.dictionary()[NSPrintInfo.AttributeKey.jobSavingURL] = output
        let operation = view.printOperation(with: printInfo)
        operation.showsPrintPanel = false
        operation.showsProgressPanel = false
        operation.view?.frame = NSRect(origin: .zero, size: paperSize)
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: paperSize), styleMask: [.borderless], backing: .buffered, defer: false)
        printOutputURL = output
        printOperation = operation
        printingWebView = view
        printWindow = window
        printKeepsake = self
        return try await withCheckedThrowingContinuation { continuation in
            printContinuation = continuation
            operation.runModal(for: window,
                               delegate: self,
                               didRun: #selector(printOperationDidRun(_:success:contextInfo:)),
                               contextInfo: nil)
        }
    }

    private func cancelWork() {
        webView?.stopLoading()
        finishLoading(with: .failure(CancellationError()))
        finishPrinting(with: .failure(CancellationError()))
    }

    private func timedOut() {
        webView?.stopLoading()
        finishLoading(with: .failure(ToolError("The document took too long to render.")))
        finishPrinting(with: .failure(ToolError("The document took too long to print.")))
    }

    private func finishLoading(with result: Result<Void, Error>) {
        loadContinuation?.resume(with: result)
        loadContinuation = nil
    }

    private func finishPrinting(with result: Result<Data, Error>) {
        printContinuation?.resume(with: result)
        printContinuation = nil
    }

    private func cleanUpPrintOperation(removeOutput: Bool) {
        if removeOutput, let output = printOutputURL {
            try? FileManager.default.removeItem(at: output)
        }
        printOutputURL = nil
        printOperation = nil
        printingWebView = nil
        printWindow = nil
        printKeepsake = nil
    }

    @objc private func printOperationDidRun(_ operation: NSPrintOperation, success: Bool, contextInfo: UnsafeMutableRawPointer?) {
        defer { cleanUpPrintOperation(removeOutput: true) }
        guard success, let output = printOutputURL else {
            finishPrinting(with: .failure(ToolError("The PDF could not be printed.")))
            return
        }
        do {
            let data = try Data(contentsOf: output)
            finishPrinting(with: .success(data))
        } catch {
            finishPrinting(with: .failure(error))
        }
    }

    private func compileNetworkBlockList(store: WKContentRuleListStore) async throws -> WKContentRuleList {
        let source = #"[{"trigger":{"url-filter":"^[a-z][a-z0-9+.-]*://"},"action":{"type":"block"}},{"trigger":{"url-filter":"^file://"},"action":{"type":"ignore-previous-rules"}}]"#
        return try await withCheckedThrowingContinuation { continuation in
            store.compileContentRuleList(forIdentifier: "navring-no-network", encodedContentRuleList: source) { list, error in
                if let error {
                    continuation.resume(throwing: error)
                } else if let list {
                    continuation.resume(returning: list)
                } else {
                    continuation.resume(throwing: ToolError("The network blocker could not be prepared."))
                }
            }
        }
    }

    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction, decisionHandler: @escaping @MainActor @Sendable (WKNavigationActionPolicy) -> Void) {
        let scheme = navigationAction.request.url?.scheme?.lowercased()
        decisionHandler(["about", "blob", "data", "file"].contains(scheme) ? .allow : .cancel)
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        finishLoading(with: .success(()))
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        finishLoading(with: .failure(error))
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        finishLoading(with: .failure(error))
    }
}
