import SwiftUI

/// The one kind of window tools open. Close it from inside a view with `@Environment(\.closeTool)`.
@MainActor enum ToolWindow {
    private static var open: [NSWindow: WindowDelegate] = [:]

    @discardableResult
    static func show<V: View>(_ title: String, size: CGSize, resizable: Bool = true, onClose: @escaping () -> Void = {}, @ViewBuilder _ view: () -> V) -> NSWindow {
        let box = WindowBox()
        let window = make(title, size: size, resizable: resizable, view().environment(\.closeTool) { [box] in box.window?.close() })
        box.window = window
        window.level = .floating
        let delegate = WindowDelegate { [weak window] in
            onClose()
            if let window { open[window] = nil }
        }
        window.delegate = delegate
        open[window] = delegate
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
        return window
    }

    /// Builds a centred window without showing it. `size` is the room the view gets below the title bar.
    static func make<V: View>(_ title: String, size: CGSize, resizable: Bool, _ view: V) -> EscapableWindow {
        var mask: NSWindow.StyleMask = [.titled, .closable, .fullSizeContentView]
        if resizable { mask.insert(.resizable) }
        let window = EscapableWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: mask, backing: .buffered, defer: false)
        window.title = title
        window.isReleasedWhenClosed = false
        window.titlebarAppearsTransparent = true
        // SwiftUI's smallest height is for text wrapped as narrow as it goes, which can be taller than the screen. So a
        // resizable window ignores it, and a fixed one pins the width first and may only grow to fit its text.
        let full = CGSize(width: size.width, height: size.height + window.frame.height - window.contentLayoutRect.height)
        if resizable {
            let host = NSHostingView(rootView: view.frame(maxWidth: .infinity, maxHeight: .infinity).background(.regularMaterial))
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

    /// Lets a view close the window it is about to be put in.
    private final class WindowBox { weak var window: NSWindow? }

    private final class WindowDelegate: NSObject, NSWindowDelegate {
        let onClose: () -> Void
        init(_ onClose: @escaping () -> Void) { self.onClose = onClose }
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
    override func cancelOperation(_ sender: Any?) { performClose(sender) }
}

private struct CloseToolKey: EnvironmentKey { static let defaultValue: @MainActor () -> Void = {} }
extension EnvironmentValues {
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
    var body: some View {
        VStack(spacing: 0) {
            preview.frame(maxWidth: .infinity, maxHeight: .infinity).padding(.top, 28)
            Divider()
            VStack(alignment: .leading, spacing: 12) {
                controls
                HStack { Spacer(); actions }
            }
            .padding(16)
        }
    }
}
