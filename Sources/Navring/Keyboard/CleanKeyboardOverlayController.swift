import SwiftUI

@MainActor final class CleanKeyboardOverlayController {
    static let shared = CleanKeyboardOverlayController()

    private var panel: NSPanel?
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
        let size = CGSize(width: 560, height: secureInputWarning ? 395 : 360)
        let screen = NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main ?? NSScreen.screens.first
        if let frame = screen?.visibleFrame {
            panel.setFrame(CGRect(x: frame.midX - size.width / 2, y: frame.midY - size.height / 2, width: size.width, height: size.height), display: true)
        } else {
            panel.setContentSize(size)
        }
        panel.orderFrontRegardless()
    }

    func update(remaining: TimeInterval) {
        guard panel?.isVisible == true else { return }
        self.remaining = remaining
        updateContent()
    }

    func hide() {
        panel?.orderOut(nil)
    }

    private func updateContent() {
        panel?.contentView = NSHostingView(rootView: CleanKeyboardOverlayView(
            remaining: remaining,
            lockPointer: lockPointer,
            secureInputWarning: secureInputWarning,
            unlock: { CleanKeyboardController.shared.stopLocking(reason: .unlocked) }
        ).padding(20))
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
