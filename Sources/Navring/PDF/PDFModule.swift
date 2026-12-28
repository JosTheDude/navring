import AppKit
import PDFKit
import SwiftUI

@MainActor enum PDFModule: Module {
    static var items: [RingItem] {
        [
            RingItem(id: "pdf.convert", title: "Convert", symbol: "doc", rings: [.pdf], children: [
                RingItem(id: "pdf.convert.jpg", title: "JPG", symbol: "photo", rings: [.pdf], run: { context in
                    withPassword(for: context.urls) { convertImages(context.urls, format: .jpg, password: $0) }
                }),
                RingItem(id: "pdf.convert.png", title: "PNG", symbol: "photo", rings: [.pdf], run: { context in
                    withPassword(for: context.urls) { convertImages(context.urls, format: .png, password: $0) }
                }),
                RingItem(id: "pdf.convert.word", title: "Word", symbol: "doc.text", rings: [.pdf], run: { context in
                    withPassword(for: context.urls) { convertOffice(context.urls, kind: .word, password: $0) }
                }),
                RingItem(id: "pdf.convert.excel", title: "Excel", symbol: "tablecells", rings: [.pdf], run: { context in
                    withPassword(for: context.urls) { convertOffice(context.urls, kind: .excel, password: $0) }
                }),
                RingItem(id: "pdf.convert.powerpoint", title: "PowerPoint", symbol: "rectangle.on.rectangle", rings: [.pdf], run: { context in
                    withPassword(for: context.urls) { convertOffice(context.urls, kind: .powerpoint, password: $0) }
                }),
                RingItem(id: "pdf.convert.text", title: "Text", symbol: "doc.plaintext", rings: [.pdf], run: { context in
                    withPassword(for: context.urls) { convertText(context.urls, password: $0) }
                }),
            ], accepts: pdfsOnly),
            RingItem(id: "pdf.merge", title: "Merge", symbol: "doc.on.doc", rings: [.pdf], accepts: { urls in
                urls.count >= 2 && pdfsOnly(urls)
            }) { context in
                withPassword(for: context.urls) { password in
                    ToolWindow.show("Merge PDFs", size: CGSize(width: 620, height: 380)) {
                        MergePDFView(urls: context.urls, password: password)
                    }
                }
            },
            RingItem(id: "pdf.split", title: "Split", symbol: "scissors", rings: [.pdf], accepts: singlePDF, run: { context in
                guard let source = context.urls.first else { return }
                withPassword(for: context.urls) { password in
                    do {
                        let document = try PDFOpen.document(at: source, password: password)
                        ToolWindow.show("Split PDF", size: CGSize(width: 560, height: 265), resizable: false) {
                            SplitPDFView(source: source, password: password, pageCount: document.pageCount)
                        }
                    } catch { Jobs.fail(error.localizedDescription) }
                }
            }),
            RingItem(id: "pdf.organize", title: "Organize", symbol: "rectangle.grid.2x2", rings: [.pdf], accepts: singlePDF, run: { context in
                guard let source = context.urls.first else { return }
                withPassword(for: context.urls) { password in
                    do {
                        let document = try PDFOpen.document(at: source, password: password)
                        ToolWindow.show("Organize PDF", size: CGSize(width: 720, height: 500)) {
                            OrganizePDFView(source: source, password: password, document: document)
                        }
                    } catch { Jobs.fail(error.localizedDescription) }
                }
            }),
            RingItem(id: "pdf.sign", title: "Sign", symbol: "signature", rings: [.pdf], accepts: singlePDF, run: { context in
                guard let source = context.urls.first else { return }
                withPassword(for: context.urls) { password in
                    do {
                        let document = try PDFOpen.document(at: source, password: password)
                        ToolWindow.show("Sign PDF", size: CGSize(width: 860, height: 720)) {
                            SignPDFView(source: source, password: password, document: document)
                        }
                    } catch { Jobs.fail(error.localizedDescription) }
                }
            }),
            RingItem(id: "pdf.compress", title: "Compress", symbol: "arrow.down.doc", rings: [.pdf], accepts: pdfsOnly, run: { context in
                withPassword(for: context.urls) { password in
                    ToolWindow.show("Compress PDF", size: CGSize(width: 500, height: 285), resizable: false) {
                        CompressPDFView(sources: context.urls, password: password)
                    }
                }
            }),
            RingItem(id: "pdf.password", title: "Password", symbol: "lock", rings: [.pdf], accepts: { urls in
                singlePDF(urls) && urls.first.map { !PDFOpen.isLocked($0) } == true
            }) { context in
                guard let source = context.urls.first else { return }
                ToolWindow.show("Password protect PDF", size: CGSize(width: 390, height: 245), resizable: false) {
                    PasswordPDFView(mode: .lock, fileName: source.lastPathComponent) { password in
                        let destination = Output.sibling(of: source, suffix: "protected")
                        Jobs.run("Protecting PDF") { _ in
                            try PDFEngine.lock(source, destination: destination, password: password)
                            return JobResult(message: "Saved protected copy", urls: [destination])
                        }
                    }
                }
            },
            RingItem(id: "pdf.unlock", title: "Unlock", symbol: "lock.open", rings: [.pdf], accepts: { urls in
                singlePDF(urls) && urls.first.map(PDFOpen.isLocked) == true
            }) { context in
                guard let source = context.urls.first else { return }
                ToolWindow.show("Unlock PDF", size: CGSize(width: 390, height: 220), resizable: false) {
                    PasswordPDFView(mode: .unlock, fileName: source.lastPathComponent) { password in
                        let destination = Output.sibling(of: source, suffix: "unlocked")
                        Jobs.run("Unlocking PDF") { _ in
                            try PDFEngine.unlock(source, destination: destination, password: password)
                            return JobResult(message: "Saved unlocked copy", urls: [destination])
                        }
                    }
                }
            },
            RingItem(id: "pdf.searchable", title: "Searchable", symbol: "magnifyingglass", rings: [.pdf], accepts: pdfsOnly, run: { context in
                withPassword(for: context.urls) { password in makeSearchable(context.urls, password: password) }
            }),
            RingItem(id: "pdf.pageNumbers", title: "Page numbers", symbol: "number", rings: [.pdf], accepts: singlePDF, run: { context in
                guard let source = context.urls.first else { return }
                withPassword(for: context.urls) { password in
                    ToolWindow.show("Add page numbers", size: CGSize(width: 450, height: 260), resizable: false) {
                        PageNumbersPDFView(source: source, password: password)
                    }
                }
            }),
            RingItem(id: "pdf.copyText", title: "Copy text", symbol: "text.alignleft", rings: [.pdf], accepts: singlePDF, run: { context in
                withPassword(for: context.urls) { password in copyText(context.urls, password: password) }
            }),
        ]
    }

    static var snapshots: [Snapshot] {
        let document = PDFSnapshotFixture.document(pages: 3)
        let documentFile = URL(fileURLWithPath: "/tmp/navring-pdf-snapshot.pdf")
        _ = document.write(to: documentFile)
        let fileDocument = PDFDocument(url: documentFile) ?? document
        return [
            Snapshot(name: "pdf-merge", size: CGSize(width: 620, height: 380)) {
                AnyView(MergePDFView(urls: [URL(fileURLWithPath: "/tmp/Contract.pdf"), URL(fileURLWithPath: "/tmp/Appendix.pdf")], password: nil))
            },
            Snapshot(name: "pdf-organize", size: CGSize(width: 720, height: 500)) {
                AnyView(OrganizePDFView(source: URL(fileURLWithPath: "/tmp/Contract.pdf"), password: nil, document: fileDocument))
            },
            Snapshot(name: "pdf-split", size: CGSize(width: 560, height: 265)) {
                AnyView(SplitPDFView(source: URL(fileURLWithPath: "/tmp/Contract.pdf"), password: nil, pageCount: 12))
            },
            Snapshot(name: "pdf-compress", size: CGSize(width: 500, height: 285)) {
                AnyView(CompressPDFView(sources: [URL(fileURLWithPath: "/tmp/Contract.pdf")], password: nil))
            },
            Snapshot(name: "pdf-page-numbers", size: CGSize(width: 450, height: 260)) {
                AnyView(PageNumbersPDFView(source: URL(fileURLWithPath: "/tmp/Contract.pdf"), password: nil))
            },
            Snapshot(name: "pdf-password", size: CGSize(width: 390, height: 245)) {
                AnyView(PasswordPDFView(mode: .lock, fileName: "Contract.pdf") { _ in })
            },
            Snapshot(name: "pdf-unlock", size: CGSize(width: 390, height: 220)) {
                AnyView(PasswordPDFView(mode: .unlock, fileName: "Contract.pdf") { _ in })
            },
            Snapshot(name: "pdf-openlocked", size: CGSize(width: 390, height: 210)) {
                AnyView(PasswordPDFView(mode: .openLocked, fileName: "Contract.pdf") { _ in })
            },
            Snapshot(name: "pdf-sign", size: CGSize(width: 860, height: 720)) {
                AnyView(SignPDFView(source: URL(fileURLWithPath: "/tmp/Contract.pdf"), password: nil, document: fileDocument, useStaticPreview: true))
            },
            Snapshot(name: "pdf-sign-ready", size: CGSize(width: 860, height: 720)) {
                AnyView(SignPDFView(source: URL(fileURLWithPath: "/tmp/Contract.pdf"), password: nil, document: fileDocument, initialInk: PDFSnapshotFixture.sampleInk, useStaticPreview: true))
            },
        ]
    }

    private static func pdfsOnly(_ urls: [URL]) -> Bool {
        !urls.isEmpty && urls.allSatisfy(PDFOpen.isPDF)
    }

    private static func singlePDF(_ urls: [URL]) -> Bool {
        urls.count == 1 && urls.first.map(PDFOpen.isPDF) == true
    }

    private static func withPassword(for urls: [URL], action: @escaping @MainActor (String?) -> Void) {
        guard let locked = urls.first(where: PDFOpen.isLocked) else {
            action(nil)
            return
        }
        ToolWindow.show("PDF password", size: CGSize(width: 390, height: 210), resizable: false) {
            PasswordPDFView(mode: .openLocked, fileName: locked.lastPathComponent) { password in
                action(password)
            }
        }
    }

    private enum OfficeKind {
        case word, excel, powerpoint

        var fileExtension: String {
            switch self {
            case .word: "docx"
            case .excel: "xlsx"
            case .powerpoint: "pptx"
            }
        }

        var noun: String {
            switch self {
            case .word: "Word"
            case .excel: "Excel"
            case .powerpoint: "PowerPoint"
            }
        }
    }

    private static func convertImages(_ sources: [URL], format: PDFImageFormat, password: String?) {
        Jobs.run("Converting PDFs") { progress in
            var outputs: [URL] = []
            for (index, source) in sources.enumerated() {
                let made = try PDFEngine.convertToImages(source, format: format, password: password) { value in
                    progress((Double(index) + value) / Double(sources.count))
                }
                outputs.append(contentsOf: made)
            }
            return JobResult(message: "Converted \(sources.count) PDF\(sources.count == 1 ? "" : "s")", urls: outputs)
        }
    }

    private static func convertOffice(_ sources: [URL], kind: OfficeKind, password: String?) {
        Jobs.run("Converting to \(kind.noun)") { progress in
            var outputs: [URL] = []
            for (index, source) in sources.enumerated() {
                let destination = Output.sibling(of: source, ext: kind.fileExtension)
                let step: (Double) -> Void = { value in progress((Double(index) + value) / Double(sources.count)) }
                switch kind {
                case .word: try PDFOfficeEngine.convertToWord(source, destination: destination, password: password, progress: step)
                case .excel: try PDFOfficeEngine.convertToExcel(source, destination: destination, password: password, progress: step)
                case .powerpoint: try PDFOfficeEngine.convertToPowerPoint(source, destination: destination, password: password, progress: step)
                }
                outputs.append(destination)
            }
            return JobResult(message: "Converted to \(kind.noun)", urls: outputs)
        }
    }

    private static func convertText(_ sources: [URL], password: String?) {
        Jobs.run("Converting to text") { progress in
            var outputs: [URL] = []
            for (index, source) in sources.enumerated() {
                let destination = Output.sibling(of: source, ext: "txt")
                try PDFEngine.saveText(from: source, destination: destination, password: password)
                outputs.append(destination)
                progress(Double(index + 1) / Double(sources.count))
            }
            return JobResult(message: "Saved text", urls: outputs)
        }
    }

    private static func makeSearchable(_ sources: [URL], password: String?) {
        Jobs.run("Making PDFs searchable") { progress in
            var outputs: [URL] = []
            for (index, source) in sources.enumerated() {
                let destination = Output.sibling(of: source, suffix: "searchable")
                try PDFEngine.makeSearchable(source, destination: destination, password: password) { value in
                    progress((Double(index) + value) / Double(sources.count))
                }
                outputs.append(destination)
            }
            return JobResult(message: "Made \(outputs.count) PDF\(outputs.count == 1 ? "" : "s") searchable", urls: outputs)
        }
    }

    private static func copyText(_ sources: [URL], password: String?) {
        guard let source = sources.first else { return }
        Jobs.run("Copying PDF text") { _ in
            let text = try PDFEngine.copyText(from: source, password: password)
            await MainActor.run {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(text, forType: .string)
            }
            return JobResult(message: "Copied PDF text", detail: "\(text.count) characters")
        }
    }
}
