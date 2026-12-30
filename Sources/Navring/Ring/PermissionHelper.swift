import AppKit
import SwiftUI

/// A card that floats by System Settings with Navring's icon, ready to be dragged into the list of allowed apps.
@MainActor final class PermissionHelper {
    static let shared = PermissionHelper()
    private static let settingsApp = "com.apple.systempreferences"

    private let model = PermissionHelperModel()
    private var panel: KeyPanel?
    private var timer: Timer?
    private var opened = Date()
    private var placed: CGPoint?
    private weak var origin: EscapableWindow?

    func show(_ permission: Permission) {
        close()
        model.permission = permission
        model.allowed = false
        opened = Date()
        placed = nil
        origin = NSApp.keyWindow as? EscapableWindow

        let host = NSHostingView(rootView: PermissionHelperView(model: model, close: { [weak self] in self?.close() }))
        let panel = KeyPanel(contentRect: NSRect(origin: .zero, size: host.fittingSize), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.contentView = host
        panel.isReleasedWhenClosed = false
        panel.level = .floating
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hidesOnDeactivate = false
        panel.becomesKeyOnlyIfNeeded = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.appearance = NSAppearance(named: .darkAqua)
        panel.onEscape = { [weak self] _ in self?.close() }
        self.panel = panel

        let timer = Timer(timeInterval: 0.15, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.follow() } }
        timer.tolerance = 0.03
        RunLoop.main.add(timer, forMode: .common) // also while the icon is being dragged
        self.timer = timer
    }

    func close() {
        timer?.invalidate()
        timer = nil
        guard let panel else { return }
        self.panel = nil
        fade(panel, to: 0) { panel.orderOut(nil) }
    }

    private func follow() {
        guard let panel else { return }
        if model.permission.isAllowed { return finish() }
        guard let front = NSWorkspace.shared.frontmostApplication, front.bundleIdentifier == Self.settingsApp,
              let window = Self.window(of: front.processIdentifier),
              let screen = NSScreen.screens.max(by: { $0.frame.intersection(window).area < $1.frame.intersection(window).area }) else {
            panel.orderOut(nil) // the card would only be in the way of other apps
            // Settings has had time to open, so if it isn't running, the person has closed it
            if Date().timeIntervalSince(opened) > 10, NSRunningApplication.runningApplications(withBundleIdentifier: Self.settingsApp).isEmpty { close() }
            return
        }
        let place = Self.place(size: panel.frame.size, by: window, in: screen.visibleFrame)
        if placed == nil {
            arrive(panel, at: place)
        } else {
            if place != placed { panel.setFrameOrigin(place) }
            if !panel.isVisible { panel.orderFrontRegardless() }
        }
        placed = place
    }

    /// It glides over from the button that was clicked.
    private func arrive(_ panel: NSPanel, at place: CGPoint) {
        let still = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        let size = panel.frame.size, mouse = NSEvent.mouseLocation
        panel.alphaValue = 0
        panel.setFrameOrigin(still ? place : CGPoint(x: mouse.x - size.width / 2, y: mouse.y - size.height / 2))
        panel.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { context in
            context.duration = still ? 0.2 : 0.55
            context.timingFunction = CAMediaTimingFunction(controlPoints: 0.2, 0.9, 0.25, 1)
            panel.animator().alphaValue = 1
            panel.animator().setFrame(NSRect(origin: place, size: size), display: true)
        }
    }

    private func finish() {
        timer?.invalidate()
        timer = nil
        withAnimation(.snappy(duration: 0.3)) { model.allowed = true }
        NSAccessibility.post(element: NSApp as Any, notification: .announcementRequested, userInfo: [.announcement: "\(model.permission.title) allowed"])
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.1) { [weak self] in
            guard let self, self.model.allowed else { return } // another one was asked for meanwhile
            self.close()
            if let origin = self.origin, origin.isVisible { origin.present() }
        }
    }

    private func fade(_ panel: NSPanel, to alpha: CGFloat, then done: @escaping @MainActor () -> Void) {
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.2
            panel.animator().alphaValue = alpha
        } completionHandler: { MainActor.assumeIsolated { done() } }
    }

    /// Below the window and centred on its list, or over its bottom edge when there is no room below.
    nonisolated static func place(size: CGSize, by window: CGRect, in screen: CGRect) -> CGPoint {
        let sidebar: CGFloat = 215
        let below = window.minY - size.height + PermissionHelperView.margin - 10
        let y = below + PermissionHelperView.margin >= screen.minY + 8 ? below : max(window.minY, screen.minY) + 16 - PermissionHelperView.margin
        let x = window.midX + sidebar / 2 - size.width / 2
        return CGPoint(x: min(max(x, screen.minX + 8), screen.maxX - size.width - 8), y: y)
    }

    /// The app's biggest window. macOS tells where windows are without any permission.
    private static func window(of process: pid_t) -> CGRect? {
        let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[CFString: Any]] ?? []
        let frames = windows.compactMap { info -> CGRect? in
            guard info[kCGWindowOwnerPID] as? pid_t == process, info[kCGWindowLayer] as? Int == 0,
                  let bounds = info[kCGWindowBounds] as? NSDictionary else { return nil }
            return CGRect(dictionaryRepresentation: bounds)
        }
        guard let frame = frames.max(by: { $0.area < $1.area }), let main = NSScreen.screens.first else { return nil }
        return CGRect(x: frame.minX, y: main.frame.maxY - frame.maxY, width: frame.width, height: frame.height) // it counts from the top
    }
}

@MainActor final class PermissionHelperModel: ObservableObject {
    @Published var permission = Permission.accessibility
    @Published var allowed = false
}

struct PermissionHelperView: View {
    /// Clear room around the card for its shadow.
    nonisolated static let margin: CGFloat = 24

    @ObservedObject var model: PermissionHelperModel
    let close: () -> Void
    @State private var lifted = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            if model.allowed {
                HStack(spacing: 12) {
                    TickMark(size: 18).foregroundStyle(.green)
                    Text("\(model.permission.title) is allowed").font(.headline)
                }
                .transition(.scale(scale: 0.9).combined(with: .opacity))
            } else {
                HStack(spacing: 14) {
                    FileDragSource(file: Bundle.main.bundleURL, title: "Navring", help: "Drag this into the list in System Settings.")
                        .frame(width: 128, height: 52)
                        .offset(y: lifted ? -3 : 2)
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Drag Navring into the list").font(.headline)
                        Text("Already there? Just switch it on.").font(.callout).foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "arrow.up")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .offset(y: lifted ? -4 : 3)
                        .accessibilityHidden(true)
                    Button(action: close) { Image(systemName: "xmark").font(.system(size: 10, weight: .bold)).frame(width: 22, height: 22) }
                        .buttonStyle(.plain)
                        .foregroundStyle(.secondary)
                        .accessibilityLabel("Close")
                }
                .transition(.opacity)
            }
        }
        .foregroundStyle(.white.opacity(0.94))
        .padding(.horizontal, 14)
        .frame(width: 440, height: 80)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(.white.opacity(0.14), lineWidth: 0.7))
        .shadow(color: .black.opacity(0.35), radius: 14, y: 6)
        .padding(Self.margin)
        .onAppear {
            guard !reduceMotion else { return }
            withAnimation(.easeInOut(duration: 0.9).repeatForever(autoreverses: true)) { lifted = true }
        }
    }
}
