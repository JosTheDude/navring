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
            closed(.standard)
            Self.window = nil
            Self.delegate = nil
        }
        window.delegate = delegate
        self.delegate = delegate
        self.window = window
        Task { await Permissions.launchSystemEvents() }
        floatIn(window)
    }

    /// Only the last page ends the setup. Closed earlier, for example to quit after allowing something, it comes back on the same page.
    static func closed(_ defaults: UserDefaults) {
        guard defaults.integer(forKey: FirstRunView.pageKey) >= FirstRunView.pages - 1 else { return }
        defaults.set(true, forKey: "ring.firstRunComplete")
        defaults.removeObject(forKey: FirstRunView.pageKey)
    }

    private static func floatIn(_ window: EscapableWindow) {
        let still = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        let place = window.frame
        window.animationBehavior = .none
        window.alphaValue = 0
        if !still { window.setFrameOrigin(CGPoint(x: place.minX, y: place.minY - 36)) }
        window.present()
        NSAnimationContext.runAnimationGroup { context in
            context.duration = still ? 0.2 : 0.8
            context.timingFunction = CAMediaTimingFunction(controlPoints: 0.16, 1, 0.3, 1)
            window.animator().alphaValue = 1
            window.animator().setFrame(place, display: true)
        }
    }

    private static func fadeOut() {
        guard let window else { return }
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.25
            window.animator().alphaValue = 0
        } completionHandler: { MainActor.assumeIsolated { window.close() } }
    }

    static func makeWindow() -> EscapableWindow {
        let window = ToolWindow.make("Welcome to Navring", size: FirstRunView.size, resizable: false, FirstRunView(finish: fadeOut))
        window.appearance = NSAppearance(named: .darkAqua) // the text is white
        return window
    }

    private final class WindowDelegate: NSObject, NSWindowDelegate {
        let onClose: () -> Void
        init(onClose: @escaping () -> Void) { self.onClose = onClose }
        func windowWillClose(_ notification: Notification) { onClose() }
    }
}

/// One thing at a time: hello, each ring, what macOS has to allow, and where to find Navring.
struct FirstRunView: View {
    static let size = CGSize(width: 620, height: 540)
    nonisolated static let pages = 5
    /// Saved, because macOS can quit and reopen the app when Screen Recording is allowed.
    static let pageKey = "ring.firstRunPage"
    /// Shows everything in place at once, for snapshots and tests.
    let still: Bool
    let finish: () -> Void
    @State private var page: Int
    @State private var started = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(page: Int = UserDefaults.standard.integer(forKey: Self.pageKey), still: Bool = false, finish: @escaping () -> Void) {
        self.still = still
        self.finish = finish
        _page = State(initialValue: min(max(page, 0), Self.pages - 1))
    }

    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                if started || still {
                    content
                        .id(page)
                        .transition(.asymmetric(insertion: .identity, removal: reduceMotion ? .opacity : .opacity.combined(with: .offset(y: -14))))
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            footer
                .opacity(started || still ? 1 : 0)
        }
        .padding(.horizontal, 28)
        .padding(.top, 12)
        .padding(.bottom, 22)
        .foregroundStyle(.white.opacity(0.94))
        .environment(\.arrivesAtOnce, still || reduceMotion)
        .accessibilityElement(children: .contain)
        .task {
            // Until the window has floated in, nobody would see the parts arrive
            try? await Task.sleep(for: .seconds(0.35))
            withAnimation(.easeOut(duration: 0.6)) { started = true }
        }
    }

    @ViewBuilder private var content: some View {
        switch page {
        case 0: FirstRunHello()
        case 1: FirstRunGesture(shortcut: .drag)
        case 2: FirstRunGesture(shortcut: .starter)
        case 3: FirstRunPermissions()
        default: FirstRunDone()
        }
    }

    private var footer: some View {
        ZStack {
            HStack(spacing: 7) {
                ForEach(0..<Self.pages, id: \.self) { index in
                    Capsule()
                        .fill(.white.opacity(index == page ? 0.85 : 0.2))
                        .frame(width: index == page ? 18 : 6, height: 6)
                }
            }
            .accessibilityElement()
            .accessibilityLabel("Step \(page + 1) of \(Self.pages)")
            HStack {
                if page > 0 {
                    Button("Back") { show(page - 1) }
                        .buttonStyle(.plain)
                        .foregroundStyle(.secondary)
                        .transition(.opacity)
                }
                Spacer()
                Button(page == 0 ? "Get started" : page == Self.pages - 1 ? "Start using Navring" : "Continue") {
                    if page == Self.pages - 1 { finish() } else { show(page + 1) }
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .keyboardShortcut(.defaultAction)
            }
        }
    }

    private func show(_ page: Int) {
        withAnimation(.smooth(duration: 0.35)) { self.page = page }
        UserDefaults.standard.set(page, forKey: Self.pageKey)
    }
}

private struct FirstRunTitle: View {
    let title: String
    let text: String

    var body: some View {
        VStack(spacing: 8) {
            Text(title).font(.system(size: 26, weight: .semibold))
            Text(text).font(.title3).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: 440)
    }
}

private struct FirstRunHello: View {
    @Environment(\.arrivesAtOnce) private var still
    @State private var lifted = false

    var body: some View {
        VStack(spacing: 30) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .frame(width: 136, height: 136)
                .shadow(color: Look.shared.accent.opacity(lifted ? 0.35 : 0.2), radius: lifted ? 44 : 30)
                .offset(y: lifted ? -6 : 4)
                .modifier(Arrival(order: 0))
                .accessibilityHidden(true)
            FirstRunTitle(title: "Welcome to Navring", text: "Your files and your Mac, in one ring.")
                .modifier(Arrival(order: 2))
        }
        .onAppear {
            guard !still else { return }
            withAnimation(.easeInOut(duration: 2.4).repeatForever(autoreverses: true)) { lifted = true }
        }
    }
}

private struct FirstRunGesture: View {
    let shortcut: RingShortcut
    @ObservedObject private var settings = RingSettings.shared
    private var keys: String { settings.keys(for: shortcut).title }

    var body: some View {
        VStack(spacing: 0) {
            FirstRunDemo(quick: shortcut == .starter)
                .modifier(Arrival(order: 0))
            VStack(spacing: 8) {
                Text(shortcut == .drag ? "Drag a file, press \(keys)" : "Hold \(keys)")
                    .font(.system(size: 26, weight: .semibold))
                ShortcutHint(shortcut: shortcut, text: shortcut == .drag ? "Then drop it on what you want to do." : "Then let go over a tool. No file needed.")
                    .font(.title3)
            }
            .multilineTextAlignment(.center)
            .padding(.top, 18)
            .modifier(Arrival(order: 1))
            HStack(spacing: 18) {
                if shortcut == .drag {
                    FileDragSource(file: FirstRunSample.file(), title: "Try with this file", help: "Drag this file, keep holding it, then press \(keys).")
                        .frame(width: 172, height: 44)
                } else {
                    Button("Try it") { RingController.shared.openStarterRingAtMouse() }.controlSize(.large)
                }
                HStack(spacing: 8) {
                    Text("Keys").foregroundStyle(.secondary)
                    ShortcutButton(shortcut: shortcut)
                }
            }
            .padding(.top, 18)
            .modifier(Arrival(order: 2))
        }
    }
}

private struct FirstRunPermissions: View {
    var body: some View {
        VStack(spacing: 28) {
            FirstRunTitle(title: "A little help from macOS", text: "Allow what you like. You can change it later in Settings.")
                .modifier(Arrival(order: 0))
            VStack(alignment: .leading, spacing: 22) { PermissionRows() }
                .padding(20)
                .background(.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                .modifier(Arrival(order: 1))
        }
    }
}

private struct FirstRunDone: View {
    var body: some View {
        VStack(spacing: 26) {
            TickMark(size: 34, delay: 0.35)
                .foregroundStyle(Look.shared.accent)
                .frame(width: 84, height: 84)
                .background(Look.shared.accent.opacity(0.14), in: Circle())
                .modifier(Arrival(order: 0))
            FirstRunTitle(title: "You're all set", text: "Navring is in the menu bar whenever you need it.")
                .modifier(Arrival(order: 1))
            Label("Clipboard history keeps what you copy on this Mac for 30 days, unencrypted. You can turn it off in Settings, Clipboard.", systemImage: "clipboard")
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: 400)
                .modifier(Arrival(order: 2))
        }
    }
}

private struct ArrivesAtOnceKey: EnvironmentKey { static let defaultValue = false }
private extension EnvironmentValues {
    var arrivesAtOnce: Bool {
        get { self[ArrivesAtOnceKey.self] }
        set { self[ArrivesAtOnceKey.self] = newValue }
    }
}

/// Each part of a page floats into place just after the one before it.
private struct Arrival: ViewModifier {
    let order: Int
    @State private var arrived = false
    @Environment(\.arrivesAtOnce) private var still

    func body(content: Content) -> some View {
        content
            .opacity(arrived || still ? 1 : 0)
            .blur(radius: arrived || still ? 0 : 6)
            .offset(y: arrived || still ? 0 : 22)
            .onAppear {
                withAnimation(still ? nil : .spring(response: 0.75, dampingFraction: 0.86).delay(0.12 + 0.11 * Double(order))) { arrived = true }
            }
    }
}

/// The real ring, played on a loop: a file is dragged in, the key opens the ring, and the file is dropped on a slice.
struct FirstRunDemo: View {
    private static let scale: CGFloat = 0.62
    private static let side = RingOverlayView.diameter * scale
    private static let start = CGSize(width: -150, height: 105)

    /// The Quick ring opens with nothing dragged, so a pointer takes the place of the file.
    let quick: Bool

    @Environment(\.arrivesAtOnce) private var still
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
                state: RingSampleData.state(highlighted: still ? 1 : highlighted, chosen: chosen, quick: quick),
                style: look.style,
                material: look.material,
                accent: look.accent,
                showsLabels: true,
                presented: open || still
            )
            .scaleEffect(Self.scale)
            .frame(width: Self.side, height: Self.side)
            Image(systemName: quick ? "cursorarrow" : "doc.fill")
                .font(.system(size: 28))
                .foregroundStyle(.white)
                .shadow(color: .black.opacity(0.4), radius: 6, y: 3)
                .scaleEffect(fileShown ? 1 : 0.4)
                .opacity(fileShown ? 1 : 0)
                .offset(file)
            Text(settings.keys(for: quick ? .starter : .drag).title)
                .modifier(KeyCapStyle())
                .scaleEffect(open ? 0.94 : 1)
                .opacity(open ? 1 : 0.35)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                .opacity(still ? 0 : 1)
        }
        .frame(width: Self.side, height: Self.side)
        .accessibilityHidden(true)
        .task(id: still) {
            guard !still else { fileShown = false; return }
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

/// A file to drag out of a window, drawn as a small chip.
struct FileDragSource: NSViewRepresentable {
    let file: URL
    let title: String
    let help: String

    func makeNSView(context: Context) -> FileDragView { FileDragView(file: file, title: title) }
    func updateNSView(_ view: FileDragView, context: Context) { view.setAccessibilityHelp(help) }
}

final class FileDragView: NSView, NSDraggingSource {
    private let file: URL

    init(file: URL, title: String) {
        self.file = file
        super.init(frame: .zero)
        wantsLayer = true
        setAccessibilityElement(true)
        setAccessibilityRole(.image)
        setAccessibilityLabel(title)
        layer?.cornerRadius = 12
        layer?.cornerCurve = .continuous
        layer?.backgroundColor = NSColor.white.withAlphaComponent(0.09).cgColor
        layer?.borderWidth = 0.7
        layer?.borderColor = NSColor.white.withAlphaComponent(0.16).cgColor
        let icon = NSImageView(image: NSWorkspace.shared.icon(forFile: file.path))
        icon.imageScaling = .scaleProportionallyUpOrDown
        let label = NSTextField(labelWithString: title)
        label.font = .systemFont(ofSize: 13, weight: .medium)
        label.textColor = .white.withAlphaComponent(0.9)
        let row = NSStackView(views: [icon, label])
        row.spacing = 8
        row.translatesAutoresizingMaskIntoConstraints = false
        addSubview(row)
        NSLayoutConstraint.activate([
            row.centerXAnchor.constraint(equalTo: centerXAnchor),
            row.centerYAnchor.constraint(equalTo: centerYAnchor),
            icon.widthAnchor.constraint(equalToConstant: 30),
            icon.heightAnchor.constraint(equalToConstant: 30),
        ])
    }

    required init?(coder: NSCoder) { nil }

    override func hitTest(_ point: NSPoint) -> NSView? { super.hitTest(point) == nil ? nil : self }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override var mouseDownCanMoveWindow: Bool { false }
    override func resetCursorRects() { addCursorRect(bounds, cursor: .openHand) }

    override func mouseDown(with event: NSEvent) {
        let item = NSPasteboardItem()
        item.setString(file.absoluteString, forType: .fileURL)
        let dragged = NSDraggingItem(pasteboardWriter: item)
        dragged.setDraggingFrame(NSRect(x: bounds.midX - 24, y: bounds.midY - 24, width: 48, height: 48), contents: NSWorkspace.shared.icon(forFile: file.path))
        beginDraggingSession(with: [dragged], event: event, source: self)
    }

    func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation { .copy }
}
