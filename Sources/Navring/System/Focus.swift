import AppKit
import SwiftUI

struct FocusWindowInfo: Equatable {
    var number: Int
    var ownerPID: pid_t
    var layer: Int
    var bounds: CGRect
}

enum FocusWindowPlanner {
    /// CGWindowList coordinates are top-left based; AppKit screen frames are bottom-left based.
    static func cocoaRect(_ rect: CGRect, primaryScreenHeight: CGFloat) -> CGRect {
        CGRect(x: rect.minX, y: primaryScreenHeight - rect.maxY, width: rect.width, height: rect.height)
    }

    /// The list is already front-to-back. Pick the first visible, useful window owned by the active app.
    static func frontWindow(in windows: [FocusWindowInfo], ownerPID: pid_t, primaryScreenHeight: CGFloat) -> FocusWindowInfo? {
        windows.first { window in
            guard window.ownerPID == ownerPID, window.layer >= 0 else { return false }
            let cocoa = cocoaRect(window.bounds, primaryScreenHeight: primaryScreenHeight)
            return cocoa.width >= 20 && cocoa.height >= 20 && NSScreen.screens.contains { $0.frame.intersects(cocoa) }
        }
    }
}

/// Blurs everything behind the active app's front window. Ordering uses only public CGWindowList and NSWindow APIs.
@MainActor final class FocusManager {
    static let shared = FocusManager()

    private(set) var isActive = false
    private var overlays: [NSWindow] = []
    private var observers: [(center: NotificationCenter, observer: NSObjectProtocol)] = []
    private var refreshTimer: Timer?
    private var pill: KeyPanel?
    private static let fade = 0.25

    func toggle() {
        isActive ? stop() : start()
    }

    func start() {
        guard !isActive else { return }
        isActive = true
        rebuildOverlays()
        for window in overlays { window.alphaValue = 0 }
        showPill()
        refreshOrdering()
        fade(overlays, to: 1)

        let workspaceCenter = NSWorkspace.shared.notificationCenter
        observers.append((workspaceCenter, workspaceCenter.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.refreshOrdering() }
        }))
        observers.append((workspaceCenter, workspaceCenter.addObserver(forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.rebuildOverlays(); self?.refreshOrdering() }
        }))
        observers.append((NotificationCenter.default, NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.rebuildOverlays(); self?.refreshOrdering() }
        }))

        // Public APIs expose no window-created/moved notification without Accessibility. A half-second refresh follows
        // window order changes while staying inexpensive because Focus is active only on request.
        refreshTimer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.refreshOrdering() }
        }
        refreshTimer?.tolerance = 0.1
    }

    func stop() {
        isActive = false
        refreshTimer?.invalidate()
        refreshTimer = nil
        for entry in observers { entry.center.removeObserver(entry.observer) }
        observers.removeAll()
        fade(overlays + [pill].compactMap { $0 }, to: 0)
        overlays.removeAll()
        pill = nil
    }

    /// Windows faded to nothing are taken off the screen.
    private func fade(_ windows: [NSWindow], to alpha: CGFloat) {
        NSAnimationContext.runAnimationGroup { context in
            context.duration = Self.fade
            for window in windows { window.animator().alphaValue = alpha }
        } completionHandler: {
            if alpha == 0 { for window in windows { window.orderOut(nil) } }
        }
    }

    private func showPill() {
        let panel = Self.makePill { [weak self] in self?.stop() }
        pill = panel
        placePill(on: NSScreen.main ?? NSScreen.screens.first)
        panel.alphaValue = 0
        panel.orderFrontRegardless()
        fade([panel], to: 1)
    }

    static func makePill(exit: @escaping () -> Void) -> KeyPanel {
        let panel = KeyPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isReleasedWhenClosed = false
        panel.level = .statusBar
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hidesOnDeactivate = false
        panel.becomesKeyOnlyIfNeeded = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        let host = NSHostingView(rootView: FocusPill(exit: exit))
        panel.contentView = host
        panel.setContentSize(host.fittingSize)
        return panel
    }

    private func placePill(on screen: NSScreen?) {
        guard let pill, let frame = screen?.visibleFrame else { return }
        let origin = CGPoint(x: (frame.midX - pill.frame.width / 2).rounded(), y: frame.minY + 8)
        if pill.frame.origin != origin { pill.setFrameOrigin(origin) }
    }

    private func rebuildOverlays() {
        for window in overlays { window.orderOut(nil) }
        overlays = NSScreen.screens.map(makeOverlay(for:))
    }

    private func makeOverlay(for screen: NSScreen) -> NSWindow {
        let window = NSWindow(contentRect: screen.frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.isOpaque = false
        window.backgroundColor = .clear
        window.ignoresMouseEvents = true
        window.hasShadow = false
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        window.contentView = NSHostingView(rootView: FocusOverlayView())
        window.setFrame(screen.frame, display: true)
        return window
    }

    private func refreshOrdering() {
        guard isActive else { return }
        let primaryScreenHeight = NSScreen.screens.first?.frame.height ?? 0
        guard let frontPID = NSWorkspace.shared.frontmostApplication?.processIdentifier,
              let target = FocusWindowPlanner.frontWindow(in: onScreenWindows(), ownerPID: frontPID,
                                                          primaryScreenHeight: primaryScreenHeight) else {
            for window in overlays { window.orderOut(nil) }
            return
        }

        for window in overlays {
            window.level = NSWindow.Level(rawValue: max(target.layer, NSWindow.Level.normal.rawValue))
            window.order(.below, relativeTo: target.number)
        }
        let bounds = FocusWindowPlanner.cocoaRect(target.bounds, primaryScreenHeight: primaryScreenHeight)
        if let screen = NSScreen.screens.first(where: { $0.frame.contains(CGPoint(x: bounds.midX, y: bounds.midY)) }) { placePill(on: screen) }
    }

    private func onScreenWindows() -> [FocusWindowInfo] {
        let options: CGWindowListOption = [.optionOnScreenOnly, .excludeDesktopElements]
        guard let list = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]] else { return [] }
        let own = Set((overlays + [pill].compactMap { $0 }).map(\.windowNumber))
        return list.compactMap { info in
            guard let number = info[kCGWindowNumber as String] as? Int, !own.contains(number),
                  let pid = info[kCGWindowOwnerPID as String] as? Int32,
                  let layer = info[kCGWindowLayer as String] as? Int,
                  let boundsDictionary = info[kCGWindowBounds as String] as? [String: Any],
                  let x = (boundsDictionary["X"] as? NSNumber)?.doubleValue,
                  let y = (boundsDictionary["Y"] as? NSNumber)?.doubleValue,
                  let width = (boundsDictionary["Width"] as? NSNumber)?.doubleValue,
                  let height = (boundsDictionary["Height"] as? NSNumber)?.doubleValue else { return nil }
            let bounds = CGRect(x: x, y: y, width: width, height: height)
            return FocusWindowInfo(number: number, ownerPID: pid, layer: layer, bounds: bounds)
        }
    }
}

struct FocusOverlayView: View {
    var body: some View {
        Rectangle()
            .fill(.ultraThinMaterial)
            .overlay(Color.black.opacity(0.16))
            .accessibilityLabel("Focus dimming")
    }
}

/// The way out of Focus, at the bottom of the screen in use.
struct FocusPill: View {
    let exit: () -> Void
    @ObservedObject private var look = Look.shared
    @State private var hovering = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Button(action: exit) {
            Label("Exit Focus", systemImage: "xmark")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(hovering ? look.accent.readableText : .white.opacity(0.9))
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(look.accent.opacity(hovering ? 0.92 : 0))
                .modifier(MusicSurface(radius: 16))
                .contentShape(Capsule(style: .circular))
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .scaleEffect(hovering && !reduceMotion ? 1.04 : 1)
        .animation(reduceMotion ? nil : .spring(response: 0.26, dampingFraction: 0.6), value: hovering)
        .environment(\.colorScheme, .dark)
        .padding(8)
    }
}
