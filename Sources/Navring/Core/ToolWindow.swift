import SwiftUI

/// The one kind of window tools open. Close it from inside a view with `@Environment(\.closeTool)`.
@MainActor enum ToolWindow {
    private static var open: [NSWindow: WindowDelegate] = [:]

    @discardableResult
    static func show<V: View>(_ title: String, size: CGSize, resizable: Bool = true, onClose: @escaping () -> Void = {}, @ViewBuilder _ view: () -> V) -> NSWindow {
        var mask: NSWindow.StyleMask = [.titled, .closable, .fullSizeContentView]
        if resizable { mask.insert(.resizable) }
        let window = EscapableWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: mask, backing: .buffered, defer: false)
        window.title = title
        window.isReleasedWhenClosed = false
        window.titlebarAppearsTransparent = true
        window.level = .floating
        window.contentView = NSHostingView(rootView: view().environment(\.closeTool) { [weak window] in window?.close() }
            .frame(minWidth: resizable ? nil : size.width, minHeight: resizable ? nil : size.height)
            .background(.regularMaterial))
        window.setContentSize(size)
        if resizable { window.contentMinSize = CGSize(width: size.width * 0.7, height: size.height * 0.7) }
        window.center()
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

    private final class WindowDelegate: NSObject, NSWindowDelegate {
        let onClose: () -> Void
        init(_ onClose: @escaping () -> Void) { self.onClose = onClose }
        func windowWillClose(_ notification: Notification) { onClose() }
    }
}

/// Escape closes the window when nothing inside it wanted the key.
/// A floating panel that can be used with the keyboard. Set `becomesKeyOnlyIfNeeded` when a click on it must not pull
/// typing away from the front app.
final class KeyPanel: NSPanel {
    var onEscape: (KeyPanel) -> Void = { $0.releaseKeyboard() }
    override var canBecomeKey: Bool { true }
    override func cancelOperation(_ sender: Any?) { onEscape(self) }

    /// Hands the keyboard back to the app in front.
    func releaseKeyboard() {
        orderOut(nil)
        orderFrontRegardless()
    }
}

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
