import SwiftUI

enum MusicDockSide: String, Codable, Sendable {
    case left, right
}

struct MusicPlacement: Codable, Equatable, Sendable {
    var side: MusicDockSide = .right
    var detached = false
    var centerX: Double?
    var centerY: Double?
}

@MainActor final class MusicWindowController: ObservableObject {
    static let shared = MusicWindowController()

    @Published private(set) var detached = false
    @Published private(set) var side: MusicDockSide = .right
    @Published private(set) var expanded = false

    private var panel: KeyPanel?
    private var placement = MusicPlacement()
    private let collapsedSize = CGSize(width: 30, height: 148)
    private let playerSize = CGSize(width: 348, height: 136)
    private let lyricsExtraHeight: CGFloat = 216
    private let ballSize = CGSize(width: 90, height: 90)

    private init() {}

    var isVisible: Bool { panel?.isVisible == true }

    func toggle() {
        isVisible ? hide() : show()
    }

    func show() {
        loadPlacementForCurrentDisplay()
        let panel = panel ?? makePanel()
        self.panel = panel
        updateLayout()
        panel.orderFrontRegardless()
    }

    /// Opened from the ring, so Tab reaches the position slider and lyrics. Escape folds it away again.
    func openForKeyboard() {
        show()
        // A ball has no slider or lyrics, so it opens as the full player until it is folded away.
        detached = false
        expanded = true
        updateLayout()
        panel?.makeKeyAndOrderFront(nil)
    }

    func hide() {
        expanded = false
        panel?.orderOut(nil)
    }

    func setExpanded(_ value: Bool) {
        guard !detached, expanded != value else { return }
        expanded = value
        if !value { detached = placement.detached }
        updateLayout()
    }

    func updateLayout() {
        guard let panel, let screen = currentScreen() else { return }
        let size = currentSize()
        let frame = frame(for: size, screen: screen)
        setPanelFrame(panel, frame: frame)
    }

    func dragDockedPlayer(translation: CGSize) {
        guard !detached else { return }
        let outward = side == .left ? translation.width : -translation.width
        guard outward > 42 else { return }
        if let panel {
            placement.centerX = Double(panel.frame.midX)
            placement.centerY = Double(panel.frame.midY)
        }
        detached = true
        placement.detached = true
        expanded = false
        savePlacementForCurrentDisplay()
        updateLayout()
        moveBall(toMouse: true)
    }

    func endDockedDrag() {
        // Not pulled far enough: nothing changed
        guard detached else { return }
        savePlacementForCurrentDisplay()
    }

    func moveBall(toMouse: Bool) {
        guard detached, let panel, toMouse else { return }
        let mouse = NSEvent.mouseLocation
        let origin = CGPoint(x: mouse.x - panel.frame.width / 2, y: mouse.y - panel.frame.height / 2)
        panel.setFrameOrigin(origin)
        placement.centerX = Double(mouse.x)
        placement.centerY = Double(mouse.y)
    }

    func finishBallDrag() {
        guard detached, let panel, let screen = screen(containing: panel.frame) else { return }
        let center = panel.frame.midX
        let leftDistance = abs(center - screen.visibleFrame.minX)
        let rightDistance = abs(center - screen.visibleFrame.maxX)
        if min(leftDistance, rightDistance) < 82 {
            side = leftDistance < rightDistance ? .left : .right
            placement.side = side
            placement.detached = false
            placement.centerX = nil
            placement.centerY = Double(panel.frame.midY)
            detached = false
            expanded = false
            savePlacementForCurrentDisplay()
            updateLayout()
        } else {
            savePlacementForCurrentDisplay()
        }
    }

    private func makePanel() -> KeyPanel {
        let panel = KeyPanel(contentRect: NSRect(origin: .zero, size: collapsedSize), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.level = .floating
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hidesOnDeactivate = false
        panel.acceptsMouseMovedEvents = true
        panel.becomesKeyOnlyIfNeeded = true
        panel.onEscape = { [weak self] panel in
            self?.setExpanded(false)
            panel.releaseKeyboard()
        }
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        panel.contentView = NSHostingView(rootView: MusicOverlayHost(music: MusicController.shared, window: self))
        return panel
    }

    private func currentSize() -> CGSize {
        if detached { return ballSize }
        guard expanded else { return collapsedSize }
        var size = playerSize
        if MusicController.shared.lyricsOpen { size.height += lyricsExtraHeight }
        return size
    }

    private func frame(for size: CGSize, screen: NSScreen) -> CGRect {
        let bounds = screen.visibleFrame
        if detached {
            let center = CGPoint(
                x: placement.centerX.map { CGFloat($0) } ?? bounds.midX,
                y: placement.centerY.map { CGFloat($0) } ?? bounds.midY
            )
            let x = min(max(center.x - size.width / 2, bounds.minX), bounds.maxX - size.width)
            let y = min(max(center.y - size.height / 2, bounds.minY), bounds.maxY - size.height)
            return CGRect(origin: CGPoint(x: x, y: y), size: size)
        }
        let x = side == .left ? bounds.minX : bounds.maxX - size.width
        let centerY = placement.centerY.map { CGFloat($0) } ?? bounds.midY
        let y = min(max(centerY - size.height / 2, bounds.minY), bounds.maxY - size.height)
        return CGRect(x: x, y: y, width: size.width, height: size.height)
    }

    private func setPanelFrame(_ panel: NSPanel, frame: CGRect) {
        guard panel.frame != frame else { return }
        if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            panel.setFrame(frame, display: true)
        } else {
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.22
                context.allowsImplicitAnimation = false
                panel.animator().setFrame(frame, display: true)
            }
        }
    }

    private func currentScreen() -> NSScreen? {
        if let panel, let screen = screen(containing: panel.frame) { return screen }
        let mouse = NSEvent.mouseLocation
        return NSScreen.screens.first { $0.frame.contains(mouse) } ?? NSScreen.main ?? NSScreen.screens.first
    }

    private func screen(containing rect: CGRect) -> NSScreen? {
        let center = CGPoint(x: rect.midX, y: rect.midY)
        return NSScreen.screens.first { $0.frame.contains(center) } ?? NSScreen.main ?? NSScreen.screens.first
    }

    private func displayKey(for screen: NSScreen) -> String {
        if let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber {
            return number.stringValue
        }
        return "main"
    }

    private func loadPlacementForCurrentDisplay() {
        guard let screen = currentScreen() else { return }
        let key = displayKey(for: screen)
        let all = savedPlacements()
        placement = all[key] ?? MusicPlacement()
        side = placement.side
        detached = placement.detached
    }

    private func savePlacementForCurrentDisplay() {
        guard let screen = currentScreen() else { return }
        placement.side = side
        placement.detached = detached
        var all = savedPlacements()
        all[displayKey(for: screen)] = placement
        guard let data = try? JSONEncoder().encode(all) else { return }
        UserDefaults.standard.set(data, forKey: "music.placements")
    }

    private func savedPlacements() -> [String: MusicPlacement] {
        guard let data = UserDefaults.standard.data(forKey: "music.placements"),
              let placements = try? JSONDecoder().decode([String: MusicPlacement].self, from: data) else { return [:] }
        return placements
    }
}

@MainActor final class SongPillController {
    static let shared = SongPillController()

    private var panel: NSPanel?
    private var hideTask: Task<Void, Never>?

    private init() {}

    func show(track: MusicTrack, kind: MusicPlayerKind) {
        hideTask?.cancel()
        let panel = panel ?? makePanel()
        self.panel = panel
        panel.contentView = NSHostingView(rootView: SongPillView(track: track, kind: kind))
        let size = CGSize(width: 292, height: 54)
        let screen = NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main ?? NSScreen.screens.first
        guard let frame = screen?.visibleFrame else { return }
        panel.setFrame(CGRect(x: frame.midX - size.width / 2, y: frame.minY + 28, width: size.width, height: size.height), display: true)
        panel.orderFrontRegardless()
        hideTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(3.5))
            guard !Task.isCancelled else { return }
            self?.hide()
        }
    }

    func hide() {
        hideTask?.cancel()
        panel?.orderOut(nil)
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
