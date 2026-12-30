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
    /// Where the tab or player sits in its window, down from the middle.
    @Published private(set) var offset: CGFloat = 0

    private(set) var panel: KeyPanel?
    private var placement = MusicPlacement()
    private var foldTask: Task<Void, Never>?
    private var shrinkTask: Task<Void, Never>?
    private var dragTask: Task<Void, Never>?

    /// Tests replace this, so that no player appears on screen.
    var present: (KeyPanel) -> Void = { $0.orderFrontRegardless() }

    static let margin: CGFloat = 5
    static let tabSize = CGSize(width: 22, height: 138)
    private static let ballSize = CGSize(width: 90, height: 90)
    static func playerSize(lyrics: Bool) -> CGSize { CGSize(width: 344, height: lyrics ? 333 : 122) }

    var isVisible: Bool { panel?.isVisible == true }

    func toggle() {
        isVisible ? hide() : show()
    }

    /// Opens as the full player, so it is clear what appeared and where. It folds into the tab by itself.
    func show() {
        prepare()
        guard let panel else { return }
        present(panel)
        guard !detached else { return }
        setExpanded(true)
        foldWhenPointerIsAway(after: 4)
    }

    /// Opened from the ring, so Tab reaches the position slider and lyrics. Escape folds it away again.
    func openForKeyboard() {
        prepare()
        guard let panel else { return }
        // A ball has no slider or lyrics, so it opens as the full player until it is folded away.
        detached = false
        updateLayout()
        present(panel)
        setExpanded(true)
        panel.makeKey()
    }

    func hide() {
        for task in [foldTask, shrinkTask, dragTask] { task?.cancel() }
        expanded = false
        panel?.orderOut(nil)
    }

    private func prepare() {
        loadPlacementForCurrentDisplay()
        panel = panel ?? makePanel()
        updateLayout()
    }

    func hover(_ inside: Bool) {
        guard !detached else { return }
        if inside {
            foldTask?.cancel()
            setExpanded(true)
        } else {
            foldWhenPointerIsAway(after: 0.35)
        }
    }

    /// Asks where the pointer is, because a view that moves or resizes reports the pointer leaving when it did not.
    private func foldWhenPointerIsAway(after seconds: Double) {
        foldTask?.cancel()
        foldTask = Task { [weak self] in
            var delay = seconds
            while true {
                try? await Task.sleep(for: .seconds(delay))
                guard !Task.isCancelled, let self, self.expanded else { return }
                let away = self.contentFrame.map { !$0.insetBy(dx: -8, dy: -8).contains(NSEvent.mouseLocation) } ?? true
                if away, NSEvent.pressedMouseButtons == 0 { return self.setExpanded(false) }
                delay = 0.35
            }
        }
    }

    func setExpanded(_ value: Bool) {
        guard !detached, expanded != value else { return }
        shrinkTask?.cancel()
        if value {
            // The window grows first and shrinks last. In between only its content moves.
            setWindow(full: true)
            animate { expanded = true; offset = contentOffset }
            return
        }
        animate { expanded = false; offset = contentOffset }
        shrinkTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(0.45))
            guard !Task.isCancelled, let self, !self.expanded else { return }
            self.detached = self.placement.detached
            self.updateLayout()
        }
    }

    /// The lyrics were opened or closed.
    func lyricsChanged() {
        guard expanded else { return }
        animate { offset = contentOffset }
    }

    private func animate(_ change: () -> Void) {
        let still = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        withAnimation(still ? nil : .spring(response: 0.34, dampingFraction: 0.82), change)
    }

    private func updateLayout() {
        setWindow(full: expanded)
    }

    private func setWindow(full: Bool) {
        guard let panel, let bounds = currentScreen()?.visibleFrame else { return }
        let frame: CGRect
        if detached {
            let center = CGPoint(x: placement.centerX ?? bounds.midX, y: placement.centerY ?? bounds.midY)
            frame = Self.ballFrame(center: center, bounds: bounds)
        } else {
            let size = full ? Self.playerSize(lyrics: true) : Self.tabSize
            frame = Self.dockedFrame(size: size, side: side, centerY: placement.centerY, bounds: bounds)
        }
        if panel.frame != frame { panel.setFrame(frame, display: false) }
        offset = contentOffset
        panel.contentView?.layoutSubtreeIfNeeded()
        panel.displayIfNeeded()
    }

    /// The tab or player itself on screen, with its margin.
    private var contentFrame: CGRect? {
        guard !detached, let bounds = currentScreen()?.visibleFrame else { return nil }
        let size = expanded ? Self.playerSize(lyrics: MusicController.shared.lyricsOpen) : Self.tabSize
        return Self.dockedFrame(size: size, side: side, centerY: placement.centerY, bounds: bounds)
    }

    private var contentOffset: CGFloat {
        guard let panel, let contentFrame else { return 0 }
        return panel.frame.midY - contentFrame.midY
    }

    /// Flush with the screen edge, and as near to `centerY` as fits.
    static func dockedFrame(size: CGSize, side: MusicDockSide, centerY: Double?, bounds: CGRect) -> CGRect {
        let size = CGSize(width: size.width + margin * 2, height: size.height + margin * 2)
        let y = min(max((centerY ?? bounds.midY) - size.height / 2, bounds.minY), bounds.maxY - size.height)
        // Whole points, or the content shifts by half of one when the window changes size.
        return CGRect(origin: CGPoint(x: side == .left ? bounds.minX : bounds.maxX - size.width, y: y.rounded()), size: size)
    }

    private static func ballFrame(center: CGPoint, bounds: CGRect) -> CGRect {
        let size = ballSize
        let x = min(max(center.x - size.width / 2, bounds.minX), bounds.maxX - size.width)
        let y = min(max(center.y - size.height / 2, bounds.minY), bounds.maxY - size.height)
        return CGRect(origin: CGPoint(x: x, y: y), size: size)
    }

    // MARK: Dragging

    func dragDockedPlayer(translation: CGSize) {
        guard !detached, let panel else { return }
        let outward = side == .left ? translation.width : -translation.width
        guard outward > 42 else { return }
        foldTask?.cancel()
        shrinkTask?.cancel()
        let mouse = NSEvent.mouseLocation
        placement.centerX = mouse.x
        placement.centerY = mouse.y
        placement.detached = true
        expanded = false
        detached = true
        panel.setFrame(CGRect(x: mouse.x - Self.ballSize.width / 2, y: mouse.y - Self.ballSize.height / 2,
                              width: Self.ballSize.width, height: Self.ballSize.height), display: true)
        followPointer()
    }

    /// Moves the ball with the pointer until the button is released. The view that started the drag may be gone by
    /// then, and it moves along with the window, so its own gesture cannot be used for this.
    func followPointer() {
        guard detached, dragTask == nil, let panel else { return }
        let mouse = NSEvent.mouseLocation
        let grip = CGPoint(x: panel.frame.midX - mouse.x, y: panel.frame.midY - mouse.y)
        dragTask = Task { [weak self] in
            while !Task.isCancelled, NSEvent.pressedMouseButtons & 1 != 0 {
                let mouse = NSEvent.mouseLocation
                panel.setFrameOrigin(CGPoint(x: mouse.x + grip.x - panel.frame.width / 2, y: mouse.y + grip.y - panel.frame.height / 2))
                try? await Task.sleep(for: .milliseconds(8))
            }
            self?.dragTask = nil
            if !Task.isCancelled { self?.finishBallDrag() }
        }
    }

    private func finishBallDrag() {
        guard detached, let panel, let bounds = currentScreen()?.visibleFrame else { return }
        placement.centerX = panel.frame.midX
        placement.centerY = panel.frame.midY
        let left = abs(panel.frame.midX - bounds.minX), right = abs(panel.frame.midX - bounds.maxX)
        if min(left, right) < 82 {
            side = left < right ? .left : .right
            placement.centerX = nil
            detached = false
            expanded = false
        }
        savePlacementForCurrentDisplay()
        updateLayout()
    }

    private func makePanel() -> KeyPanel {
        let panel = KeyPanel(contentRect: NSRect(origin: .zero, size: Self.tabSize), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.level = .floating
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.appearance = NSAppearance(named: .darkAqua)
        panel.hidesOnDeactivate = false
        panel.acceptsMouseMovedEvents = true
        panel.becomesKeyOnlyIfNeeded = true
        panel.onEscape = { [weak self] panel in
            self?.setExpanded(false)
            panel.releaseKeyboard()
        }
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        let host = NSHostingView(rootView: MusicOverlayHost(music: MusicController.shared, window: self))
        host.sizingOptions = [] // the window's size is set here, not by the view
        panel.contentView = host
        // Kept as long as the panel: a display that is unplugged or resized would leave the player off screen
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.updateLayout() }
        }
        return panel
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
        let host = NSHostingView(rootView: SongPillView(track: track, kind: kind))
        host.sizingOptions = []
        panel.contentView = host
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
        panel.hasShadow = false
        panel.appearance = NSAppearance(named: .darkAqua)
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        return panel
    }
}
