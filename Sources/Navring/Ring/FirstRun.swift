import AppKit
import SwiftUI

@MainActor enum FirstRunController {
    private static var window: EscapableWindow?
    private static var delegate: WindowDelegate?

    static func showIfNeeded() {
        guard !UserDefaults.standard.bool(forKey: "ring.firstRunComplete") else { return }
        show()
    }

    static func show() {
        if let window {
            window.present()
            return
        }
        let window = makeWindow()
        let delegate = WindowDelegate {
            UserDefaults.standard.set(true, forKey: "ring.firstRunComplete")
            UserDefaults.standard.removeObject(forKey: FirstRunView.pageKey)
            Self.window = nil
            Self.delegate = nil
        }
        window.delegate = delegate
        self.delegate = delegate
        self.window = window
        Task { await Permissions.launchSystemEvents() }
        window.present()
    }

    static func makeWindow() -> EscapableWindow {
        let window = ToolWindow.make("Welcome to Navring", size: FirstRunView.size, resizable: false, FirstRunView(finish: { Self.window?.close() }))
        window.appearance = NSAppearance(named: .darkAqua) // the text is white
        return window
    }

    private final class WindowDelegate: NSObject, NSWindowDelegate {
        let onClose: () -> Void
        init(onClose: @escaping () -> Void) { self.onClose = onClose }
        func windowWillClose(_ notification: Notification) { onClose() }
    }
}

struct FirstRunView: View {
    static let size = CGSize(width: 720, height: 540)
    /// Saved, because macOS can quit and reopen the app when Screen Recording is allowed.
    static let pageKey = "ring.firstRunPage"
    let finish: () -> Void
    @State private var page: Int

    init(page: Int = UserDefaults.standard.integer(forKey: Self.pageKey), finish: @escaping () -> Void) {
        self.finish = finish
        _page = State(initialValue: page)
    }

    var body: some View {
        ZStack {
            if page == 0 {
                FirstRunGestures { show(1) }.transition(.opacity)
            } else {
                FirstRunPermissions(back: { show(0) }, finish: finish).transition(.opacity)
            }
        }
        .foregroundStyle(.white.opacity(0.94))
        .accessibilityElement(children: .contain)
    }

    private func show(_ page: Int) {
        withAnimation(.easeInOut(duration: 0.2)) { self.page = page }
        UserDefaults.standard.set(page, forKey: Self.pageKey)
    }
}

private struct FirstRunPermissions: View {
    let back: () -> Void
    let finish: () -> Void
    @State private var arrived = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Let Navring help")
                .font(.system(size: 30, weight: .semibold))
                .modifier(Arrival(arrived: arrived, order: 0))
            Text("Allow what you want to use. The rings open without any of these, and you can change them later in Settings.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 6)
                .modifier(Arrival(arrived: arrived, order: 0))
            VStack(alignment: .leading, spacing: 24) { PermissionRows() }
                .padding(20)
                .background(.quaternary.opacity(0.28), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(.white.opacity(0.09), lineWidth: 0.7))
                .padding(.top, 26)
                .modifier(Arrival(arrived: arrived, order: 1))
            Text("Clipboard history is on. What you copy stays on this Mac for 30 days, unencrypted. Turn it off or leave out apps in Settings, Clipboard.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 16)
                .modifier(Arrival(arrived: arrived, order: 2))
            Spacer(minLength: 20)
            HStack {
                Button("Back", action: back)
                Spacer()
                Button("Start using Navring", action: finish)
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.defaultAction)
            }
            .modifier(Arrival(arrived: arrived, order: 2))
        }
        .padding(.horizontal, 28)
        .padding(.top, 52)
        .padding(.bottom, 18)
        .onAppear { arrived = true }
    }
}

private struct FirstRunGestures: View {
    let next: () -> Void
    @State private var arrived = false
    @ObservedObject private var settings = RingSettings.shared
    private var dragKeys: String { settings.keys(for: .drag).title }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 20) {
                VStack(alignment: .leading, spacing: 0) {
                    Text("Welcome to Navring")
                        .font(.system(size: 30, weight: .semibold))
                    Text("Two quiet gestures put file tools under the pointer. Click the keys to change them.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .padding(.top, 6)
                    gesture(
                        title: "Drag ring",
                        shortcut: .drag,
                        body: "Drag a file, keep holding it, then press \(dragKeys). Drop on a slice to run it."
                    )
                    .padding(.top, 26)
                    gesture(
                        title: "Quick ring",
                        shortcut: .starter,
                        body: "Hold the keys for a moment with nothing dragged. Release over a slice or click one."
                    )
                    .padding(.top, 18)
                }
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .modifier(Arrival(arrived: arrived, order: 0))
                FirstRunDemo()
                    .modifier(Arrival(arrived: arrived, order: 1))
            }
            .padding(.horizontal, 28)
            .padding(.top, 8)

            VStack(alignment: .leading, spacing: 12) {
                Text("Try it here")
                    .font(.headline)
                HStack(spacing: 16) {
                    FirstRunDragSource(keys: dragKeys)
                        .frame(width: 150, height: 78)
                    VStack(alignment: .leading, spacing: 5) {
                        Text("Drag the sample file, keep holding it, then press \(dragKeys).")
                            .font(.callout)
                            .fixedSize(horizontal: false, vertical: true)
                        Text("Or open the Quick ring and release outside a slice to close it.")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer()
                    Button("Open Quick ring") { RingController.shared.openStarterRingAtMouse() }
                }
            }
            .padding(16)
            .background(.quaternary.opacity(0.28), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(.white.opacity(0.09), lineWidth: 0.7))
            .padding(.horizontal, 28)
            .padding(.top, 16)
            .modifier(Arrival(arrived: arrived, order: 2))

            HStack {
                Text("To go back from a second ring, click its middle. Escape closes. After “Open Quick ring”, arrow keys choose a slice and Return runs it.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Continue", action: next)
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.defaultAction)
            }
            .padding(.horizontal, 28)
            .padding(.vertical, 18)
            .modifier(Arrival(arrived: arrived, order: 3))
        }
        .onAppear { arrived = true }
    }

    private func gesture(title: String, shortcut: RingShortcut, body: String) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 10) {
                Text(title).font(.headline)
                ShortcutButton(shortcut: shortcut)
            }
            ShortcutHint(shortcut: shortcut, text: body)
                .font(.callout)
        }
    }
}

/// Each part of the welcome window rises into place just after the one before it.
private struct Arrival: ViewModifier {
    let arrived: Bool
    let order: Int
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .opacity(arrived || reduceMotion ? 1 : 0)
            .offset(y: arrived || reduceMotion ? 0 : 14)
            .animation(reduceMotion ? nil : .spring(response: 0.5, dampingFraction: 0.86).delay(0.08 * Double(order)), value: arrived)
    }
}

/// The real ring, played on a loop: a file is dragged in, the key opens the ring, and the file is dropped on a slice.
struct FirstRunDemo: View {
    private static let scale: CGFloat = 0.7
    private static let side = RingOverlayView.diameter * scale
    private static let start = CGSize(width: -120, height: 125)

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ObservedObject private var look = Look.shared
    @ObservedObject private var settings = RingSettings.shared
    @State private var open = false
    @State private var highlighted: Int?
    @State private var chosen = false
    @State private var file = Self.start
    @State private var fileShown = false

    var body: some View {
        ZStack {
            RingOverlayView(
                state: RingSampleData.state(highlighted: reduceMotion ? 1 : highlighted, chosen: chosen),
                style: look.style,
                material: look.material,
                accent: look.accent,
                showsLabels: true,
                presented: open || reduceMotion
            )
            .scaleEffect(Self.scale)
            .frame(width: Self.side, height: Self.side)
            Image(systemName: "doc.fill")
                .font(.system(size: 28))
                .foregroundStyle(.white)
                .shadow(color: .black.opacity(0.4), radius: 6, y: 3)
                .scaleEffect(fileShown ? 1 : 0.4)
                .opacity(fileShown ? 1 : 0)
                .offset(file)
            Text(settings.keys(for: .drag).title)
                .modifier(KeyCapStyle())
                .scaleEffect(open ? 0.94 : 1)
                .opacity(open ? 1 : 0.35)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                .opacity(reduceMotion ? 0 : 1)
        }
        .frame(width: Self.side, height: Self.side)
        .accessibilityHidden(true)
        .task(id: reduceMotion) {
            guard !reduceMotion else { fileShown = false; return }
            // A cancelled sleep throws, which ends the loop when the window closes.
            do { while true { for target in [1, 3, 5] { try await play(dropOn: target) } } } catch {}
        }
    }

    private func play(dropOn target: Int) async throws {
        file = Self.start
        withAnimation(.easeOut(duration: 0.25)) { fileShown = true }
        try await Task.sleep(for: .seconds(0.5))
        withAnimation(.easeInOut(duration: 0.7)) { file = CGSize(width: 0, height: 24) } // clear of the title
        try await Task.sleep(for: .seconds(0.8))
        withAnimation(.easeOut(duration: 0.12)) { open = true }
        try await Task.sleep(for: .seconds(0.7))
        for slice in [target - 1, target] {
            let point = RingGeometry.position(index: slice, count: RingSampleData.slices().count, centre: .zero, radius: 100 * Self.scale)
            withAnimation(.easeInOut(duration: 0.4)) { file = CGSize(width: point.x, height: point.y) }
            highlighted = slice
            try await Task.sleep(for: .seconds(0.75))
        }
        withAnimation(.easeIn(duration: 0.18)) { fileShown = false }
        chosen = true
        open = false
        try await Task.sleep(for: .seconds(0.6))
        chosen = false
        highlighted = nil
        try await Task.sleep(for: .seconds(0.6))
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
    let keys: String

    func makeNSView(context: Context) -> FirstRunDragView {
        FirstRunDragView(fileURL: FirstRunSample.file())
    }

    func updateNSView(_ nsView: FirstRunDragView, context: Context) {
        nsView.setAccessibilityHelp("Drag this file, keep holding it, then press \(keys).")
    }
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
