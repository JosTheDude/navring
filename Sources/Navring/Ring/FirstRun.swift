import AppKit
import SwiftUI

@MainActor enum FirstRunController {
    private static var window: NSWindow?
    private static var delegate: WindowDelegate?

    static func showIfNeeded() {
        guard !UserDefaults.standard.bool(forKey: "ring.firstRunComplete") else { return }
        show()
    }

    static func show() {
        if let window {
            NSApp.activate(ignoringOtherApps: true)
            window.makeKeyAndOrderFront(nil)
            return
        }
        let size = CGSize(width: 720, height: 520)
        let window = EscapableWindow(
            contentRect: NSRect(origin: .zero, size: size),
            styleMask: [.titled, .closable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        window.title = "Welcome to Navring"
        window.titlebarAppearsTransparent = true
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: FirstRunView { [weak window] in
            UserDefaults.standard.set(true, forKey: "ring.firstRunComplete")
            window?.close()
        }.background(.regularMaterial))
        window.setContentSize(size)
        window.center()
        let delegate = WindowDelegate {
            UserDefaults.standard.set(true, forKey: "ring.firstRunComplete")
            Self.window = nil
            Self.delegate = nil
        }
        window.delegate = delegate
        self.delegate = delegate
        self.window = window
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    private final class WindowDelegate: NSObject, NSWindowDelegate {
        let onClose: () -> Void
        init(onClose: @escaping () -> Void) { self.onClose = onClose }
        func windowWillClose(_ notification: Notification) { onClose() }
    }
}

struct FirstRunView: View {
    let finish: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            VStack(spacing: 10) {
                Image(systemName: "circle.hexagonpath")
                    .font(.system(size: 42, weight: .light))
                    .foregroundStyle(.white.opacity(0.9))
                    .padding(.top, 34)
                Text("Welcome to Navring")
                    .font(.system(size: 30, weight: .semibold))
                Text("Two quiet gestures put file tools under the pointer.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            .padding(.bottom, 24)

            HStack(spacing: 16) {
                gestureCard(
                    title: "Drag ring",
                    symbols: "Option",
                    body: "Drag a file, keep holding it, then press Option. Drop on a slice to run it."
                )
                gestureCard(
                    title: "Starter ring",
                    symbols: "Option + Command",
                    body: "Hold both keys for a moment with nothing dragged. Release over a slice or click one."
                )
            }
            .padding(.horizontal, 28)

            VStack(alignment: .leading, spacing: 12) {
                Text("Try it here")
                    .font(.headline)
                HStack(spacing: 16) {
                    FirstRunDragSource()
                        .frame(width: 150, height: 78)
                    VStack(alignment: .leading, spacing: 5) {
                        Text("Drag the sample file, keep holding it, then press Option.")
                            .font(.callout)
                            .fixedSize(horizontal: false, vertical: true)
                        Text("Or open Starter and release outside a slice to close it.")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer()
                    Button("Open Starter ring") { RingController.shared.openStarterRingAtMouse() }
                }
            }
            .padding(16)
            .background(.quaternary.opacity(0.28), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(.white.opacity(0.09), lineWidth: 0.7))
            .padding(.horizontal, 28)
            .padding(.top, 20)

            HStack {
                Text("Escape closes a ring. After “Open Starter ring”, arrow keys choose a slice and Return runs it.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Start using Navring", action: finish)
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.defaultAction)
            }
            .padding(.horizontal, 28)
            .padding(.vertical, 18)
        }
        .foregroundStyle(.white.opacity(0.94))
        .accessibilityElement(children: .contain)
    }

    private func gestureCard(title: String, symbols: String, body: String) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title)
                .font(.headline)
            Text(symbols)
                .font(.system(size: 13, weight: .semibold))
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(.white.opacity(0.10), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(.white.opacity(0.10), lineWidth: 0.5))
            Text(body)
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(16)
        .frame(maxWidth: .infinity, minHeight: 142, alignment: .topLeading)
        .background(.white.opacity(0.055), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(.white.opacity(0.10), lineWidth: 0.7))
    }
}

enum FirstRunSample {
    static func file() -> URL {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("Navring Welcome", isDirectory: true)
        let file = folder.appendingPathComponent("Navring sample.txt")
        if !FileManager.default.fileExists(atPath: file.path) {
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try? "This small sample file is safe to drag while you learn Navring.\n".write(to: file, atomically: true, encoding: .utf8)
        }
        return file
    }
}

struct FirstRunDragSource: NSViewRepresentable {
    func makeNSView(context: Context) -> FirstRunDragView {
        FirstRunDragView(fileURL: FirstRunSample.file())
    }

    func updateNSView(_ nsView: FirstRunDragView, context: Context) {}
}

final class FirstRunDragView: NSView, NSDraggingSource {
    private let fileURL: URL
    private let iconView = NSImageView()
    private let label = NSTextField(labelWithString: "Navring sample.txt")

    init(fileURL: URL) {
        self.fileURL = fileURL
        super.init(frame: .zero)
        wantsLayer = true
        setAccessibilityLabel("Navring sample file")
        setAccessibilityHelp("Drag this file, keep holding it, then press Option.")
        layer?.cornerRadius = 14
        layer?.backgroundColor = NSColor.white.withAlphaComponent(0.07).cgColor
        layer?.borderWidth = 0.7
        layer?.borderColor = NSColor.white.withAlphaComponent(0.12).cgColor
        iconView.image = NSWorkspace.shared.icon(forFile: fileURL.path)
        iconView.imageScaling = .scaleProportionallyUpOrDown
        iconView.translatesAutoresizingMaskIntoConstraints = false
        label.font = .systemFont(ofSize: 11, weight: .medium)
        label.textColor = .white.withAlphaComponent(0.86)
        label.alignment = .center
        label.lineBreakMode = .byTruncatingMiddle
        label.translatesAutoresizingMaskIntoConstraints = false
        addSubview(iconView)
        addSubview(label)
        NSLayoutConstraint.activate([
            iconView.centerXAnchor.constraint(equalTo: centerXAnchor),
            iconView.topAnchor.constraint(equalTo: topAnchor, constant: 12),
            iconView.widthAnchor.constraint(equalToConstant: 28),
            iconView.heightAnchor.constraint(equalToConstant: 28),
            label.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 10),
            label.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -10),
            label.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -12),
        ])
    }

    required init?(coder: NSCoder) { nil }

    override func mouseDown(with event: NSEvent) {
        let item = NSPasteboardItem()
        item.setString(fileURL.absoluteString, forType: .fileURL)
        let draggingItem = NSDraggingItem(pasteboardWriter: item)
        let frame = NSRect(x: bounds.midX - 24, y: bounds.midY - 24, width: 48, height: 48)
        draggingItem.setDraggingFrame(frame, contents: NSWorkspace.shared.icon(forFile: fileURL.path))
        beginDraggingSession(with: [draggingItem], event: event, source: self)
    }

    func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        .copy
    }
}
