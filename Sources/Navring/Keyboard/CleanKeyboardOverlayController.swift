import SwiftUI

@MainActor final class CleanKeyboardOverlayController {
    static let shared = CleanKeyboardOverlayController()

    private var panel: NSPanel?
    private var host: NSHostingView<AnyView>?
    private var remaining: TimeInterval = 0
    private var lockPointer = true
    private var secureInputWarning = false

    private init() {}

    func show(remaining: TimeInterval, lockPointer: Bool, secureInputWarning: Bool) {
        self.remaining = remaining
        self.lockPointer = lockPointer
        self.secureInputWarning = secureInputWarning
        let panel = panel ?? makePanel()
        self.panel = panel
        updateContent()
        let screen = NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main ?? NSScreen.screens.first
        if let frame = screen?.visibleFrame {
            panel.setFrameOrigin(CGPoint(x: frame.midX - panel.frame.width / 2, y: frame.midY - panel.frame.height / 2))
        }
        panel.orderFrontRegardless()
    }

    func update(remaining: TimeInterval, lockPointer: Bool) {
        guard panel?.isVisible == true else { return }
        self.remaining = remaining
        self.lockPointer = lockPointer
        updateContent()
    }

    func hide() {
        panel?.orderOut(nil)
    }

    private func updateContent() {
        guard let panel else { return }
        let view = AnyView(CleanKeyboardOverlayView(
            remaining: remaining,
            lockPointer: lockPointer,
            secureInputWarning: secureInputWarning,
            unlock: { CleanKeyboardController.shared.stopLocking(reason: .unlocked) }
        ).padding(20))
        // Keep one hosting view: replacing it on every tick would drop a click on Unlock halfway through
        if let host { host.rootView = view } else {
            let host = NSHostingView(rootView: view)
            self.host = host
            panel.contentView = host
        }
        if let size = host?.fittingSize, size != panel.frame.size { panel.setContentSize(size) }
    }

    private func makePanel() -> NSPanel {
        let panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.level = .statusBar
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        return panel
    }
}
