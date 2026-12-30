import SwiftUI

/// The one kind of window tools open. Close it from inside a view with `@Environment(\.closeTool)`.
@MainActor enum ToolWindow {
    private static var open: [NSWindow: WindowDelegate] = [:]

    @discardableResult
    static func show<V: View>(_ title: String, size: CGSize, resizable: Bool = true, onClose: @escaping () -> Void = {}, @ViewBuilder _ view: () -> V) -> EscapableWindow {
        let window = make(title, size: size, resizable: resizable, view().modifier(ToolArrival()))
        // The same dark look as the ring, the panels and the settings
        window.appearance = NSAppearance(named: .darkAqua)
        window.animationBehavior = .documentWindow
        let delegate = WindowDelegate { [weak window] in
            onClose()
            if let window { open[window] = nil }
        }
        window.delegate = delegate
        open[window] = delegate
        window.present()
        return window
    }

    /// Builds a centred window without showing it. `size` is the room the view gets below the title bar.
    static func make<V: View>(_ title: String, size: CGSize, resizable: Bool, _ view: V) -> EscapableWindow {
        var mask: NSWindow.StyleMask = [.titled, .closable, .miniaturizable, .fullSizeContentView]
        if resizable { mask.insert(.resizable) }
        let window = EscapableWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: mask, backing: .buffered, defer: false)
        window.title = title
        window.isReleasedWhenClosed = false
        window.titlebarAppearsTransparent = true
        // SwiftUI's smallest height is for text wrapped as narrow as it goes, which can be taller than the screen. So a
        // resizable window measures its content at the width it has, and a fixed one pins the width first.
        let view = view
            .modifier(SavingShade(saving: window.saving))
            .environment(\.saveTool) { [weak window] title, work in window?.save(title, work) }
            .environment(\.closeTool) { [weak window] in window?.close() }
            .environment(\.requestClose) { [weak window] in window?.performClose(nil) }
            .environment(\.markEdited) { [weak window] in window?.isDocumentEdited = $0 }
            .environment(\.checkEdits) { [weak window] in window?.checkEdits = $0 }
        var full = CGSize(width: size.width, height: size.height + window.titleBarHeight)
        if resizable {
            if let room = NSScreen.main?.visibleFrame.size { full = CGSize(width: min(full.width, room.width), height: min(full.height, room.height)) }
            let host = NSHostingView(rootView: FittedContent(fit: { [weak window] in window?.fit($0) }, content: view).background(.regularMaterial))
            host.sizingOptions = []
            window.contentView = host
            window.contentMinSize = CGSize(width: size.width * 0.7, height: size.height * 0.7)
        } else {
            window.contentView = NSHostingView(rootView: view.frame(width: size.width).frame(minHeight: size.height).background(.regularMaterial))
        }
        window.setContentSize(full)
        window.center()
        return window
    }

    final class WindowDelegate: NSObject, NSWindowDelegate {
        let onClose: () -> Void
        init(_ onClose: @escaping () -> Void) { self.onClose = onClose }
        func windowShouldClose(_ sender: NSWindow) -> Bool { (sender as? EscapableWindow)?.mayClose() ?? true }
        func windowWillClose(_ notification: Notification) { onClose() }
    }
}

/// A floating panel that can be used with the keyboard. Set `becomesKeyOnlyIfNeeded` when a click on it must not pull
/// typing away from the front app.
final class KeyPanel: NSPanel {
    var onEscape: (KeyPanel) -> Void = { $0.releaseKeyboard() }
    /// Sees each key press and modifier change before the views do. Return true to keep the event from them.
    var onKey: (NSEvent) -> Bool = { _ in false }
    override var canBecomeKey: Bool { true }
    override func cancelOperation(_ sender: Any?) { onEscape(self) }
    // Command-W and Command-Q. Without a close button the system would refuse both.
    override func performClose(_ sender: Any?) { onEscape(self) }
    override func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        menuItem.action == #selector(performClose(_:)) || super.validateMenuItem(menuItem)
    }

    // The app sends keys held with Command here instead of to `sendEvent`.
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        takes(event) || super.performKeyEquivalent(with: event)
    }

    override func sendEvent(_ event: NSEvent) {
        if !takes(event) { super.sendEvent(event) }
    }

    private func takes(_ event: NSEvent) -> Bool {
        guard event.type == .keyDown || event.type == .flagsChanged else { return false }
        // While an accent or a Japanese word is being composed, Return and the arrows belong to the input method.
        if (firstResponder as? NSTextView)?.hasMarkedText() == true { return false }
        return onKey(event)
    }

    /// Hands the keyboard back to the app in front.
    func releaseKeyboard() {
        orderOut(nil)
        orderFrontRegardless()
    }
}

/// Escape closes the window when nothing inside it wanted the key.
final class EscapableWindow: NSWindow {
    /// How tall the content has to be, without the title bar.
    private(set) var need: CGFloat = 0
    /// The height the person or the tool chose. The window goes back to it when the content gets shorter again.
    private var chosen: CGFloat?
    private var fitted: CGFloat?
    private var isFitting = false
    private lazy var smallest: CGFloat = contentMinSize.height

    /// A hosting view without sizing options clears this each time it is laid out.
    override var contentMinSize: NSSize {
        get { super.contentMinSize }
        set { if newValue != .zero { super.contentMinSize = newValue } }
    }

    /// `contentLayoutRect` lags behind while the window is being resized, so it can't be used for this.
    var titleBarHeight: CGFloat { NSWindow.frameRect(forContentRect: .zero, styleMask: styleMask.subtracting(.fullSizeContentView)).height }

    override func cancelOperation(_ sender: Any?) { performClose(sender) }

    /// Navring is in the Dock and in Command-Tab while it has a window, so one behind others can be found again.
    func present() {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
        if isMiniaturized { deminiaturize(nil) }
        makeKeyAndOrderFront(nil)
    }

    var checkEdits: @MainActor () -> Bool = { false }
    var hasEdits: Bool { DiscardPrompt.isOn && (isDocumentEdited || checkEdits()) }

    let saving = SavingState()

    /// The window stays until the work is done, so a save that fails or is cancelled does not take the edits with it.
    func save(_ title: String, _ work: @escaping JobWork) {
        guard !saving.isOn else { return }
        beginSaving()
        Jobs.run(title, ended: endSaving, work)
    }

    func beginSaving() {
        saving.isOn = true
        makeFirstResponder(nil) // changes made now would not be in the copy
    }

    func endSaving(saved: Bool) {
        guard saving.isOn else { return } // closed meanwhile
        saving.isOn = false
        if saved { return close() }
        if !isVisible, !isMiniaturized, !NSApp.isHidden { present() }
    }

    override func sendEvent(_ event: NSEvent) {
        guard saving.isOn else { return super.sendEvent(event) }
        switch event.type {
        case .keyDown: if event.keyCode == 53 { performClose(nil) } // Escape
        case .leftMouseDown, .rightMouseDown, .otherMouseDown:
            // The title bar still moves, minimises and closes the window
            if event.locationInWindow.y > frame.height - titleBarHeight { super.sendEvent(event) }
        default: super.sendEvent(event)
        }
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool { !saving.isOn && super.performKeyEquivalent(with: event) }

    /// Asks first when there are edits. The answer closes the window then.
    func mayClose() -> Bool {
        guard attachedSheet == nil else { return false }
        if saving.isOn {
            // Out of the way until the save has ended
            orderOut(nil)
            leaveDockIfLast()
            return false
        }
        guard hasEdits else { return true }
        askToDiscard { [weak self] in self?.close() }
        return false
    }

    func askToDiscard(then discarded: @escaping () -> Void) {
        guard attachedSheet == nil else { return }
        let sheet = KeyPanel(contentRect: .zero, styleMask: [.titled], backing: .buffered, defer: false)
        sheet.isReleasedWhenClosed = false
        sheet.appearance = appearance
        let keep = { [weak self, weak sheet] in if let sheet { self?.endSheet(sheet) } }
        let host = NSHostingView(rootView: DiscardPrompt(keep: keep, discard: { keep(); discarded() }))
        sheet.contentView = host
        sheet.setContentSize(host.fittingSize)
        sheet.onEscape = { _ in keep() }
        beginSheet(sheet)
    }

    override func close() {
        saving.isOn = false
        if let attachedSheet { endSheet(attachedSheet) }
        super.close()
        leaveDockIfLast()
    }

    private func leaveDockIfLast() {
        DispatchQueue.main.async {
            let isLast = !NSApp.windows.contains { $0 is EscapableWindow && ($0.isVisible || $0.isMiniaturized) }
            if isLast, NSApp.activationPolicy() == .regular { NSApp.setActivationPolicy(.accessory) }
        }
    }

    /// Makes room for content that has grown, so its last row is never cut off.
    func fit(_ need: CGFloat) {
        guard need.isFinite else { return }
        self.need = need
        let room = (screen ?? .main)?.visibleFrame
        let full = min(need + titleBarHeight, room?.height ?? .infinity)
        contentMinSize.height = max(smallest, full)
        guard !isFitting else { return }
        if inLiveResize {
            NotificationCenter.default.removeObserver(self, name: NSWindow.didEndLiveResizeNotification, object: self)
            NotificationCenter.default.addObserver(self, selector: #selector(resized), name: NSWindow.didEndLiveResizeNotification, object: self)
            return
        }
        if chosen == nil || abs(frame.height - (fitted ?? 0)) > 1 { chosen = frame.height }
        let height = max(chosen ?? 0, full)
        fitted = height
        guard abs(height - frame.height) > 0.5 else { return }
        var next = frame
        next.origin.y += next.height - height
        next.size.height = height
        if let room { next.origin.y = max(next.origin.y, room.minY) }
        guard isVisible, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return setFrame(next, display: true) }
        isFitting = true
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.26
            context.timingFunction = CAMediaTimingFunction(name: .easeOut)
            animator().setFrame(next, display: true)
        } completionHandler: {
            MainActor.assumeIsolated {
                self.isFitting = false
                self.fit(self.need) // it may have changed on the way
            }
        }
    }

    @objc private func resized() {
        NotificationCenter.default.removeObserver(self, name: NSWindow.didEndLiveResizeNotification, object: self)
        fit(need)
    }
}

/// Fills the window and tells it the smallest height the content fits in at this width.
private struct FittedContent<Content: View>: View {
    let fit: @MainActor (CGFloat) -> Void
    let content: Content

    var body: some View {
        Fill {
            content
            Color.clear.onGeometryChange(for: CGFloat.self, of: \.size.height, action: fit).accessibilityHidden(true)
        }
    }

    private struct Fill: Layout {
        func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize { proposal.replacingUnspecifiedDimensions() }

        func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
            let need = subviews[0].sizeThatFits(ProposedViewSize(width: bounds.width, height: 0)).height
            // Held to the top, so the window opens up below while it catches up
            subviews[0].place(at: bounds.origin, proposal: ProposedViewSize(width: bounds.width, height: max(bounds.height, need)))
            subviews[1].place(at: bounds.origin, proposal: ProposedViewSize(width: 0, height: need))
        }
    }
}

@MainActor final class SavingState: ObservableObject { @Published var isOn = false }

/// Dims a tool while its copy is being saved. The card shows the progress.
private struct SavingShade: ViewModifier {
    @ObservedObject var saving: SavingState

    func body(content: Content) -> some View {
        content
            .disabled(saving.isOn)
            .opacity(saving.isOn ? 0.4 : 1)
            .overlay {
                if saving.isOn {
                    HStack(spacing: 8) { Spinner(); Text("Saving") }
                        .font(.callout.weight(.medium))
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                        .background(.regularMaterial, in: Capsule())
                        .transition(.opacity)
                }
            }
            // Most saves are over before this could be seen, and a flash looks like a glitch
            .animation(.easeOut(duration: 0.2).delay(saving.isOn ? 0.15 : 0), value: saving.isOn)
    }
}

/// What is in a tool window settles into place as the window opens.
private struct ToolArrival: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var arrived = false

    func body(content: Content) -> some View {
        content
            .opacity(arrived ? 1 : 0)
            .offset(y: arrived || reduceMotion ? 0 : 10)
            .onAppear { withAnimation(.smooth(duration: 0.35)) { arrived = true } }
    }
}

private struct RequestCloseKey: EnvironmentKey { static let defaultValue: @MainActor () -> Void = {} }
typealias SaveTool = @MainActor (_ title: String, _ work: @escaping JobWork) -> Void
private struct SaveToolKey: EnvironmentKey { static let defaultValue: SaveTool = { Jobs.run($0, $1) } }
private struct CloseToolKey: EnvironmentKey { static let defaultValue: @MainActor () -> Void = {} }
extension EnvironmentValues {
    /// Closes the window like its red button does, so it asks about edits first.
    var requestClose: @MainActor () -> Void {
        get { self[RequestCloseKey.self] }
        set { self[RequestCloseKey.self] = newValue }
    }
    /// Runs the work like `Jobs.run`. The window closes when it is done, and stays if it fails.
    var saveTool: SaveTool {
        get { self[SaveToolKey.self] }
        set { self[SaveToolKey.self] = newValue }
    }
    /// Closes it at once.
    var closeTool: @MainActor () -> Void {
        get { self[CloseToolKey.self] }
        set { self[CloseToolKey.self] = newValue }
    }
}

/// Shared layout for a tool: preview on top, controls and buttons in a bar underneath.
struct ToolLayout<Preview: View, Controls: View, Actions: View>: View {
    @ViewBuilder var preview: Preview
    @ViewBuilder var controls: Controls
    @ViewBuilder var actions: Actions
    @Environment(\.requestClose) private var requestClose
    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                Color.clear.frame(minHeight: 170)
                preview.frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            Divider()
            VStack(alignment: .leading, spacing: 14) {
                controls.frame(maxWidth: .infinity, alignment: .leading)
                HStack(spacing: 8) {
                    Button("Close") { requestClose() }
                    Spacer(minLength: 0)
                    actions
                }
            }
            .buttonStyle(.tool)
            .tint(Look.shared.accent)
            .padding(16)
            // Always all of it: the preview is what gives way
            .fixedSize(horizontal: false, vertical: true)
            .layoutPriority(1)
        }
        .onExitCommand { requestClose() }
    }
}
