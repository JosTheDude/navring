import AppKit
import CoreGraphics

@MainActor final class RingController {
    static let shared = RingController()

    enum Mode {
        case none
        case drag
        case starter
    }

    private struct RingLevel {
        var parentTitle: String?
        var allItems: [RingItem]
        var pageIndex = 0

        var pageCount: Int { RingLayoutPlan.pageCount(for: allItems) }
        var visibleItems: [RingItem] { RingLayoutPlan.page(allItems, index: pageIndex) }
    }

    /// A drop outlives its ring: promised files can take a while to arrive.
    private final class PendingDrop {
        let item: RingItem
        var context: RingContext
        let resolution: DropResolution
        var dragEnded = false
        var card: Toast?

        init(item: RingItem, context: RingContext, resolution: DropResolution) {
            self.item = item
            self.context = context
            self.resolution = resolution
        }
    }

    private enum PageControl {
        case previous
        case next
    }

    private enum HoverTarget: Equatable {
        case slice(String)
        case page(PageControl)
        case centre
        /// The middle of a second level.
        case back
        case outside
    }

    private(set) var mode = Mode.none
    private(set) var panel: RingPanel?
    private var levels: [RingLevel] = []
    private var urls: [URL] = []
    private var kind: RingKind = .starter
    private var contextPoint: CGPoint = .zero
    private var frontApp: NSRunningApplication?
    private var highlightedID: String? {
        didSet { if highlightedID != oldValue { pull = 0 } }
    }
    private var pull: CGFloat = 0
    private var hoveredSince: TimeInterval = 0
    /// A pull starts inside the ring, so a pull that opened a submenu cannot run on into one of its slices.
    private var pullIsArmed = false
    /// A pull leaves the pointer outside the submenu it opened, which is not a wish to leave it.
    private var pulledOpen = false
    private var chosenID: String?
    private var starterOpenedByGesture = false
    private var machine = RingGestureMachine()
    private var monitors: [Any] = []
    private var pollTimer: Timer?
    private var lastKeyDowns = CGEventSource.counterForEventType(.combinedSessionState, eventType: .keyDown)
    private var holdTimer: Timer?
    private var started = false
    private var dragPasteboardBaseline: Int?
    private var dragTrackingTimer: Timer?
    private var hoverTask: Task<Void, Never>?
    private var hoverTarget: HoverTarget?
    private var pendingDrops: [PendingDrop] = []
    private var centrePopConsumedMouseDown = false
    private var closing = false
    private var pressedInRing = false
    private var pressWasTooSoon = false
    private var aim = RingAim()
    private var aimsAtSlice: Bool { aim.isDeliberate(at: NSEvent.mouseLocation, now: ProcessInfo.processInfo.systemUptime) }

    /// Tests replace this, so that no ring appears on screen.
    var showPanel: (RingPanel, CGPoint, Bool) -> Void = { $0.show(centredAt: $1, takesKeyboard: $2) }

    /// Tests replace this too, so that choosing a slice does nothing real.
    var catalogue: () -> [RingItem] = { Registry.items }

    var isOpen: Bool { panel != nil }
    var depth: Int { levels.count }
    private var pointsAtBack: Bool { hoverTarget == .back && highlightedID == nil }

    func start() {
        guard !started else { return }
        started = true
        syncMachineSettings()
        DropResolution.cleanStaleDropFolders()
        installMouseMonitors()
        installLocalKeyAndFlagMonitors()
        if PermissionStatus.accessibilityTrusted {
            installKeyAndFlagMonitors()
        } else {
            installPollTimer()
        }
    }

    func stop() {
        for monitor in monitors { NSEvent.removeMonitor(monitor) }
        monitors.removeAll()
        pollTimer?.invalidate()
        holdTimer?.invalidate()
        dragTrackingTimer?.invalidate()
        closeRing(animated: false)
    }

    // MARK: Event monitors

    private func installMouseMonitors() {
        let down = NSEvent.addGlobalMonitorForEvents(matching: .leftMouseDown) { [weak self] _ in
            let point = NSEvent.mouseLocation
            let changeCount = NSPasteboard(name: .drag).changeCount
            Task { @MainActor in self?.handleLeftMouseDown(at: point, dragPasteboardChangeCount: changeCount) }
        }
        let dragged = NSEvent.addGlobalMonitorForEvents(matching: .leftMouseDragged) { [weak self] _ in
            let point = NSEvent.mouseLocation
            let changeCount = NSPasteboard(name: .drag).changeCount
            Task { @MainActor in self?.handleLeftMouseDragged(at: point, dragPasteboardChangeCount: changeCount) }
        }
        let up = NSEvent.addGlobalMonitorForEvents(matching: .leftMouseUp) { [weak self] _ in
            Task { @MainActor in self?.handleLeftMouseUp() }
        }
        let right = NSEvent.addGlobalMonitorForEvents(matching: [.rightMouseDown, .otherMouseDown]) { [weak self] _ in
            Task { @MainActor in self?.handleOtherMouseDown() }
        }
        monitors += [down, dragged, up, right].compactMap { $0 }

        // Global monitors deliberately skip our own process, so these local copies cover the first-run drag lesson.
        let localDown = NSEvent.addLocalMonitorForEvents(matching: .leftMouseDown) { [weak self] event in
            let point = NSEvent.mouseLocation
            let changeCount = NSPasteboard(name: .drag).changeCount
            Task { @MainActor in self?.handleLeftMouseDown(at: point, dragPasteboardChangeCount: changeCount) }
            return event
        }
        let localDragged = NSEvent.addLocalMonitorForEvents(matching: .leftMouseDragged) { [weak self] event in
            let point = NSEvent.mouseLocation
            let changeCount = NSPasteboard(name: .drag).changeCount
            Task { @MainActor in self?.handleLeftMouseDragged(at: point, dragPasteboardChangeCount: changeCount) }
            return event
        }
        let localUp = NSEvent.addLocalMonitorForEvents(matching: .leftMouseUp) { [weak self] event in
            Task { @MainActor in self?.handleLeftMouseUp() }
            return event
        }
        let localOther = NSEvent.addLocalMonitorForEvents(matching: [.rightMouseDown, .otherMouseDown]) { [weak self] event in
            Task { @MainActor in self?.handleOtherMouseDown() }
            return event
        }
        monitors += [localDown, localDragged, localUp, localOther].compactMap { $0 }
    }

    private func installKeyAndFlagMonitors() {
        let flags = NSEvent.addGlobalMonitorForEvents(matching: .flagsChanged) { [weak self] event in
            let modifiers = ModifierState(event.modifierFlags)
            Task { @MainActor in self?.handleModifiers(modifiers, eventDriven: true) }
        }
        let keys = NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { [weak self] event in
            let keyCode = event.keyCode
            Task { @MainActor in self?.handleMachineInput(keyCode == 53 ? .escape : .otherKeyDown) }
        }
        monitors += [flags, keys].compactMap { $0 }
    }

    private func installLocalKeyAndFlagMonitors() {
        let localFlags = NSEvent.addLocalMonitorForEvents(matching: .flagsChanged) { [weak self] event in
            let modifiers = ModifierState(event.modifierFlags)
            Task { @MainActor in self?.handleModifiers(modifiers, eventDriven: true) }
            return event
        }
        let localKeys = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            let keyCode = event.keyCode
            let window = event.window
            Task { @MainActor in
                guard let self else { return }
                if let panel = self.panel, window === panel { return }
                self.handleMachineInput(keyCode == 53 ? .escape : .otherKeyDown)
            }
            return event
        }
        monitors += [localFlags, localKeys].compactMap { $0 }
    }

    private func installPollTimer() {
        let timer = Timer(timeInterval: 0.2, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.pollInputState() }
        }
        timer.tolerance = 0.04
        RunLoop.main.add(timer, forMode: .common)
        pollTimer = timer
    }

    private func pollInputState() {
        if PermissionStatus.accessibilityTrusted {
            pollTimer?.invalidate()
            pollTimer = nil
            installKeyAndFlagMonitors()
            return
        }
        // Counters catch a key pressed and released between two polls.
        let keyDowns = CGEventSource.counterForEventType(.combinedSessionState, eventType: .keyDown)
        let keyWasPressed = keyDowns != lastKeyDowns
        lastKeyDowns = keyDowns
        // Before the modifiers: when both changed since the last look, a shortcut was typed and must not run a slice.
        if keyWasPressed, panel?.isKeyWindow != true { handleMachineInput(.otherKeyDown) }
        handleModifiers(ModifierState(CGEventSource.flagsState(.combinedSessionState)), eventDriven: false)
        if panel?.isKeyWindow == true { return }
        if isOpen, CGEventSource.keyState(.combinedSessionState, key: 53) {
            handleMachineInput(.escape)
            return
        }
        if ModifierState(CGEventSource.flagsState(.combinedSessionState)) == machine.starterKeys {
            if keyWasPressed || anotherNonModifierKeyIsDown() { handleMachineInput(.otherKeyDown) }
        }
        tick()
    }

    private func syncMachineSettings() {
        let settings = RingSettings.shared
        machine.holdDelay = settings.holdDelay
        machine.dragKeys = settings.keys(for: .drag)
        machine.starterKeys = settings.keys(for: .starter)
    }

    private func tick() {
        cancelHoldIfButtonIsDown()
        handleMachineInput(.tick(ProcessInfo.processInfo.systemUptime))
    }

    /// A button pressed before the two keys sends no event during the hold.
    private func cancelHoldIfButtonIsDown() {
        if machine.isHoldingStarter, NSEvent.pressedMouseButtons != 0 { handleMachineInput(.otherMouseDown) }
    }

    private func anotherNonModifierKeyIsDown() -> Bool {
        let modifierKeys: Set<CGKeyCode> = [54, 55, 56, 57, 58, 59, 60, 61, 62, 63]
        for raw in UInt16(0)...UInt16(127) {
            let key = CGKeyCode(raw)
            if !modifierKeys.contains(key), CGEventSource.keyState(.combinedSessionState, key: key) { return true }
        }
        return false
    }

    private func handleModifiers(_ modifiers: ModifierState, eventDriven: Bool) {
        syncMachineSettings()
        let effects = machine.handle(.modifiers(modifiers, at: ProcessInfo.processInfo.systemUptime))
        handle(effects: effects)
        cancelHoldIfButtonIsDown()
        if eventDriven {
            holdTimer?.invalidate()
            holdTimer = nil
            if machine.isHoldingStarter {
                let timer = Timer(timeInterval: RingSettings.shared.holdDelay + 0.02, repeats: false) { [weak self] _ in
                    Task { @MainActor in self?.tick() }
                }
                RunLoop.main.add(timer, forMode: .common)
                holdTimer = timer
            }
        }
    }

    private func handleLeftMouseDown(at point: CGPoint, dragPasteboardChangeCount: Int) {
        guard dragPasteboardBaseline == nil else { return }
        dragPasteboardBaseline = dragPasteboardChangeCount
        startDragTrackingTimer()
        handleMachineInput(.mouseDown(at: ProcessInfo.processInfo.systemUptime))
        if let panel, !panel.frame.contains(point), mode == .starter {
            closeRing()
        }
    }

    private func handleLeftMouseUp() {
        dragPasteboardBaseline = nil
        dragTrackingTimer?.invalidate()
        dragTrackingTimer = nil
        handleMachineInput(.mouseUp(at: ProcessInfo.processInfo.systemUptime))
        if mode == .drag {
            // The drop itself arrives from the other app's process, after this. draggingEnded normally closes the
            // ring; this covers drags that never entered it.
            let ring = panel
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
                guard let self, self.mode == .drag, self.panel === ring else { return }
                self.draggingEnded()
            }
        }
    }

    private func startDragTrackingTimer() {
        dragTrackingTimer?.invalidate()
        let timer = Timer(timeInterval: 0.06, repeats: true) { [weak self] _ in
            let point = NSEvent.mouseLocation
            let changeCount = NSPasteboard(name: .drag).changeCount
            let buttons = NSEvent.pressedMouseButtons
            Task { @MainActor in
                guard let self else { return }
                if buttons & 1 == 0 {
                    self.handleLeftMouseUp()
                } else {
                    self.handleLeftMouseDragged(at: point, dragPasteboardChangeCount: changeCount)
                }
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        dragTrackingTimer = timer
    }

    private func handleLeftMouseDragged(at point: CGPoint, dragPasteboardChangeCount: Int) {
        guard let baseline = dragPasteboardBaseline else { return }
        // Key events are not always delivered while another app runs a drag.
        handleModifiers(ModifierState(NSEvent.modifierFlags), eventDriven: false)
        handleMachineInput(.mouseDragged(
            at: ProcessInfo.processInfo.systemUptime,
            point: point,
            pasteboardChanged: dragPasteboardChangeCount != baseline
        ))
    }

    private func handleOtherMouseDown() {
        handleMachineInput(.otherMouseDown)
        if mode == .starter { closeRing() }
    }

    private func handleMachineInput(_ input: RingGestureInput) {
        handle(effects: machine.handle(input))
    }

    private func handle(effects: [RingGestureEffect]) {
        for effect in effects {
            switch effect {
            case let .openDragRing(point):
                openDragRing(at: point == .zero ? NSEvent.mouseLocation : point)
            case .openStarter:
                openStarterRing(at: NSEvent.mouseLocation, gesture: true)
            case .finishStarter:
                finishStarterRelease()
            case .cancelStarter:
                break
            case .cancelRing:
                closeRing()
            }
        }
    }

    // MARK: Opening and levels

    func openStarterRingAtMouse() {
        openStarterRing(at: NSEvent.mouseLocation, gesture: false)
    }

    private func openDragRing(at point: CGPoint) {
        guard mode == .none, !RingSettings.shared.isPaused, ShortcutRecorder.shared.active == nil else { return }
        let dragged = DropResolution.announcedURLs(from: NSPasteboard(name: .drag))
        guard !dragged.isEmpty else { return }
        openRing(kind: RingKind.ring(for: dragged), urls: dragged, at: point, mode: .drag)
    }

    private func openStarterRing(at point: CGPoint, gesture: Bool) {
        guard mode == .none, !RingSettings.shared.isPaused, ShortcutRecorder.shared.active == nil else { return }
        var starterURLs: [URL] = []
        var starterKind = RingKind.starter
        if RingSettings.shared.offerFinderSelection,
           NSWorkspace.shared.frontmostApplication?.bundleIdentifier == "com.apple.finder" {
            starterURLs = finderSelectionURLs()
            if !starterURLs.isEmpty { starterKind = RingKind.ring(for: starterURLs) }
        }
        starterOpenedByGesture = gesture
        openRing(kind: starterKind, urls: starterURLs, at: point, mode: .starter)
    }

    func openRing(kind: RingKind, urls: [URL], at point: CGPoint, mode: Mode) {
        closeRing(animated: false)
        self.kind = kind
        self.urls = urls
        self.mode = mode
        contextPoint = point
        frontApp = NSWorkspace.shared.frontmostApplication
        highlightedID = nil
        hoverTarget = nil
        closing = false
        pressedInRing = false
        aim = RingAim(point: NSEvent.mouseLocation)
        pullIsArmed = false
        pulledOpen = false

        let plan = RingLayoutEngine.plan(
            kind: kind,
            catalogue: catalogue(),
            defaultIDs: Registry.defaultLayout[kind] ?? [],
            userIDs: RingSettings.shared.layout(for: kind),
            urls: urls
        )
        levels = [RingLevel(allItems: plan.items)]
        let side = RingOverlayView.diameter * RingOverlayView.scale(isSmall: RingSettings.shared.isSmall)
        let size = CGSize(width: side, height: side)
        let centre = RingGeometry.clampedCentre(point, size: size, screens: NSScreen.screens.map(\.visibleFrame))
        let panel = RingPanel(initialView: visualView(presented: false))
        wire(panel: panel)
        self.panel = panel
        // While the starter keys are held the front app keeps the keyboard, so its shortcuts still reach it.
        showPanel(panel, centre, mode == .starter && !starterOpenedByGesture)
        DispatchQueue.main.async { [weak self] in
            self?.updatePanel(presented: true)
        }
    }

    private func wire(panel: RingPanel) {
        panel.container.onMove = { [weak self] point in
            self?.updatePointer(point)
        }
        panel.container.onDown = { [weak self] point in
            self?.mouseDownInRing(point)
        }
        panel.container.onUp = { [weak self] point in
            self?.mouseUpInRing(point)
        }
        panel.container.onKey = { [weak self] event in
            self?.handleKey(event) ?? false
        }
        panel.container.onDragMove = { [weak self] point, info in
            guard let self else { return [] }
            self.updatePointer(point)
            return self.dragOperation(for: info)
        }
        panel.container.onDrop = { [weak self] info in
            self?.performDrop(info) ?? false
        }
        panel.container.onDragEnd = { [weak self] in
            self?.draggingEnded()
        }
    }

    private func finderSelectionURLs() -> [URL] {
        guard !NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.finder").isEmpty else { return [] }
        let source = """
        with timeout of 3 seconds
        tell application "Finder"
            set selectedItems to selection as alias list
            set output to {}
            repeat with anItem in selectedItems
                set end of output to POSIX path of anItem
            end repeat
            return output
        end tell
        end timeout
        """
        guard let script = NSAppleScript(source: source) else { return [] }
        var error: NSDictionary?
        let result = script.executeAndReturnError(&error)
        guard error == nil else { return [] }
        return Self.fileURLs(from: result)
    }

    static func fileURLs(from list: NSAppleEventDescriptor) -> [URL] {
        // Descriptor lists count from 1, and the list is empty when nothing is selected.
        stride(from: 1, through: list.numberOfItems, by: 1).compactMap { index in
            guard let path = list.atIndex(index)?.stringValue, path.hasPrefix("/") else { return nil }
            return URL(fileURLWithPath: path)
        }
    }

    // MARK: Pointer and keyboard interaction

    func visibleItems() -> [RingItem] {
        levels.last?.visibleItems ?? []
    }

    private func item(id: String?) -> RingItem? {
        visibleItems().first { $0.id == id }
    }

    private func updatePointer(_ point: CGPoint) {
        guard mode != .none, !closing else { return }
        if hypot(point.x - RingOverlayView.centre.x, point.y - RingOverlayView.centre.y) < RingPull.start { pullIsArmed = true }
        let target = hoverTarget(at: point)
        if target != .outside { pulledOpen = false }
        // A drag held still reports the same place many times a second, which must not restart the hover delay.
        guard target != hoverTarget else { return updatePull(point) }
        hoverTask?.cancel()
        hoveredSince = ProcessInfo.processInfo.systemUptime
        hoverTarget = target
        highlightedID = nil
        switch target {
        case let .slice(id):
            highlightedID = id
            if let item = item(id: id), hasChildren(item) {
                afterHover(milliseconds: 430) { $0.openChildren(of: item) }
            }
        case let .page(control):
            afterHover(milliseconds: 600) { $0.changePage(control == .next ? 1 : -1) }
        case .outside:
            if levels.count > 1, mode == .drag, !pulledOpen { afterHover(milliseconds: 280) { $0.popLevel() } }
        case .back:
            // While dragging or holding the keys there is no click to go back with.
            afterHover(milliseconds: 600) { $0.popLevel() }
        case .centre:
            break
        }
        updatePanel(presented: true)
    }

    private func updatePull(_ point: CGPoint) {
        guard case let .slice(id) = hoverTarget, id == highlightedID, let item = item(id: id), canBePulled(item), pullIsArmed,
              !aim.isTooSoon(now: ProcessInfo.processInfo.systemUptime) else { return }
        let new = RingSettings.shared.pull.progress(at: point, centre: RingOverlayView.centre)
        guard new != pull else { return }
        pull = new
        // A drag still has to be dropped to choose, and a pressed button to be released.
        if pull == 1, mode == .starter || hasChildren(item), !pressedInRing {
            let depth = levels.count
            activateHighlighted()
            pulledOpen = levels.count > depth
        } else {
            updatePanel(presented: true)
        }
    }

    private func canBePulled(_ item: RingItem) -> Bool {
        hasChildren(item) ? RingSettings.shared.pullOpensSubmenus : item.run != nil
    }

    private func hoverTarget(at point: CGPoint) -> HoverTarget {
        if let control = pageControl(at: point) { return .page(control) }
        switch hit(at: point) {
        case let .slice(index):
            let items = visibleItems()
            return items.indices.contains(index) ? .slice(items[index].id) : .outside
        case .centre:
            let distance = hypot(point.x - RingOverlayView.centre.x, point.y - RingOverlayView.centre.y)
            return levels.count > 1 && distance <= RingOverlayView.centreRadius ? .back : .centre
        case .outside: return .outside
        }
    }

    private func afterHover(milliseconds: Int, _ action: @escaping @MainActor (RingController) -> Void) {
        hoverTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(milliseconds))
            // The slices must not change between press and release
            guard !Task.isCancelled, let self, !self.pressedInRing else { return }
            action(self)
        }
    }

    /// The slices under the pointer changed, so the next pointer report starts a new hover.
    private func slicesChanged() {
        hoverTask?.cancel()
        hoverTarget = nil
        highlightedID = nil
        aim = RingAim(point: NSEvent.mouseLocation, changedAt: ProcessInfo.processInfo.systemUptime)
        pullIsArmed = false
        pulledOpen = false
        updatePanel(presented: true)
    }

    private func popLevel() {
        guard levels.count > 1 else { return }
        levels.removeLast()
        slicesChanged()
    }

    private func pageControl(at point: CGPoint) -> PageControl? {
        guard let level = levels.last, level.pageCount > 1 else { return nil }
        let band = CGRect(x: 154, y: 396, width: 132, height: 34)
        guard band.contains(point) else { return nil }
        return point.x < RingOverlayView.centre.x ? .previous : .next
    }

    private func mouseDownInRing(_ point: CGPoint) {
        guard mode == .starter else { return }
        starterOpenedByGesture = false
        centrePopConsumedMouseDown = false
        hoverTask?.cancel()
        pressedInRing = true
        pressWasTooSoon = aim.isTooSoon(now: ProcessInfo.processInfo.systemUptime)
        if let control = pageControl(at: point) {
            changePage(control == .next ? 1 : -1)
            return
        }
        if case .centre = hit(at: point), levels.count > 1 {
            popLevel()
            centrePopConsumedMouseDown = true
        }
    }

    private func mouseUpInRing(_ point: CGPoint) {
        pressedInRing = false
        guard mode == .starter else { return }
        if centrePopConsumedMouseDown {
            centrePopConsumedMouseDown = false
            return
        }
        if pageControl(at: point) != nil { return }
        switch hit(at: point) {
        case let .slice(index):
            guard !pressWasTooSoon else { return }
            // The arrow keys may have moved the highlight away from the pointer.
            let items = visibleItems()
            guard items.indices.contains(index) else { return }
            highlightedID = items[index].id
            activateHighlighted()
        case .centre:
            // Resting on Back may have gone back just before the click meant to do it.
            if !pressWasTooSoon { closeRing() }
        case .outside:
            closeRing()
        }
    }

    private func hit(at point: CGPoint) -> RingHit {
        let items = visibleItems()
        func hit(outerRadius: CGFloat) -> RingHit {
            RingGeometry.hit(
                at: point,
                centre: RingOverlayView.centre,
                count: items.count,
                innerRadius: RingOverlayView.hitInnerRadius(for: Look.shared.style),
                outerRadius: outerRadius
            )
        }
        let near = hit(outerRadius: RingOverlayView.hitOuterRadius)
        // A slice being pulled out reaches further than the others.
        let settings = RingSettings.shared
        guard near == .outside, settings.pull != .off, pullIsArmed, case let .slice(id) = hoverTarget, id == highlightedID,
              ProcessInfo.processInfo.systemUptime - hoveredSince >= RingPull.dwell,
              case let .slice(index) = hit(outerRadius: settings.pull.reach),
              items[index].id == id, canBePulled(items[index]) else { return near }
        return .slice(index)
    }

    private func handleKey(_ event: NSEvent) -> Bool {
        switch event.keyCode {
        case 53:
            closeRing()
            return true
        case 36, 76:
            activateHighlighted()
            return true
        case 123:
            moveHighlight(by: -1)
            return true
        case 124:
            moveHighlight(by: 1)
            return true
        case 125:
            if let item = item(id: highlightedID), hasChildren(item) { openChildren(of: item) } else { changePage(1) }
            return true
        case 51 where levels.count > 1:
            popLevel()
            return true
        case 126:
            if levels.count > 1 {
                popLevel()
            } else {
                changePage(-1)
            }
            return true
        default:
            if mode == .starter {
                closeRing()
                return true
            }
            return false
        }
    }

    private func moveHighlight(by delta: Int) {
        let items = visibleItems()
        guard !items.isEmpty else { return }
        let current = items.firstIndex { $0.id == highlightedID } ?? (delta > 0 ? -1 : 0)
        let next = (current + delta + items.count) % items.count
        highlightedID = items[next].id
        hoverTask?.cancel()
        updatePanel(presented: true)
    }

    private func changePage(_ delta: Int) {
        guard var level = levels.last, level.pageCount > 1 else { return }
        level.pageIndex = (level.pageIndex + delta + level.pageCount) % level.pageCount
        levels[levels.count - 1] = level
        slicesChanged()
    }

    private func finishStarterRelease() {
        guard mode == .starter, starterOpenedByGesture else { return }
        if let panel {
            let windowPoint = panel.convertPoint(fromScreen: NSEvent.mouseLocation)
            // Compare afresh: an arrow key may have moved the highlight since the pointer last did.
            if highlightedID == nil { hoverTarget = nil }
            updatePointer(panel.container.convert(windowPoint, from: nil))
        }
        starterOpenedByGesture = false
        let justWentBack = hoverTarget == .centre && aim.isTooSoon(now: ProcessInfo.processInfo.systemUptime)
        if pointsAtBack || justWentBack {
            popLevel()
            panel?.takeKeyboard()
        } else if pulledOpen {
            panel?.takeKeyboard()
        } else if highlightedID != nil, aimsAtSlice || aim.changedAt > 0 {
            if aimsAtSlice { activateHighlighted() }
            // Still open means a second level opened: from here it can be used with the keyboard.
            if mode == .starter { panel?.takeKeyboard() }
        } else {
            closeRing()
        }
    }

    // MARK: Navigation and execution

    private func hasChildren(_ item: RingItem) -> Bool {
        item.dynamicChildren != nil || !item.children.isEmpty
    }

    private func openChildren(of item: RingItem) {
        guard hasChildren(item) else { return }
        let eligible = RingLayoutEngine.eligibleChildren(of: item, context: context())
        guard !eligible.isEmpty else { return }
        levels.append(RingLevel(parentTitle: item.title, allItems: eligible))
        slicesChanged()
    }

    private func activateHighlighted() {
        guard let item = item(id: highlightedID) else {
            closeRing()
            return
        }
        if hasChildren(item) {
            openChildren(of: item)
            return
        }
        guard item.run != nil else { return }
        let context = context()
        chosenID = item.id
        // Run once the ring is gone: it holds the keyboard, and it would show in a screenshot.
        closeRing { item.run?(context) }
    }

    private func context() -> RingContext {
        RingContext(urls: urls, ring: kind, point: contextPoint, frontApp: frontApp)
    }

    func closeRing(animated: Bool = true, completion: @escaping @MainActor () -> Void = {}) {
        guard let panel else { return }
        guard !closing else { return }
        closing = true
        hoverTask?.cancel()
        let chosen = chosenID != nil
        // Before the slices are cleared, so there is still a ring to animate away.
        if animated { updatePanel(presented: false) }
        machine.ringClosed()
        starterOpenedByGesture = false
        mode = .none
        highlightedID = nil
        chosenID = nil
        hoverTarget = nil
        levels.removeAll()
        urls.removeAll()
        self.panel = nil
        panel.dismiss(animated: animated, chosen: chosen, completion: completion)
    }

    // MARK: Drop destination

    private func dragOperation(for info: NSDraggingInfo) -> NSDragOperation {
        guard mode == .drag,
              info.draggingSourceOperationMask.contains(.copy), aimsAtSlice,
              let item = item(id: highlightedID),
              item.run != nil else { return [] }
        return .copy
    }

    private func performDrop(_ info: NSDraggingInfo) -> Bool {
        guard mode == .drag, !closing, info.draggingSourceOperationMask.contains(.copy) else { return false }
        guard aimsAtSlice, let item = item(id: highlightedID), item.run != nil else { return false }
        let folder = DropResolution.newDropFolder()
        let resolution = DropResolution(pasteboard: info.draggingPasteboard, folder: folder) { [weak self] _ in
            self?.finishDrops()
        }
        pendingDrops.append(PendingDrop(item: item, context: context(), resolution: resolution))
        chosenID = item.id
        return true
    }

    private func draggingEnded() {
        for drop in pendingDrops where !drop.dragEnded {
            drop.dragEnded = true
            guard case .running = drop.resolution.state else { continue }
            let card = ToastCenter.shared.add("Receiving the dropped file")
            card.cancel = { [weak self, weak card, weak drop] in
                if let card { ToastCenter.shared.remove(card) }
                self?.pendingDrops.removeAll { $0 === drop }
            }
            drop.card = card
        }
        if mode == .drag { closeRing() }
        finishDrops()
    }

    private func finishDrops() {
        for drop in pendingDrops where drop.dragEnded {
            switch drop.resolution.state {
            case .running:
                continue
            case let .failed(message):
                if let card = drop.card { card.fail(message) } else { Jobs.fail(message) }
            case let .finished(urls):
                if let card = drop.card { ToastCenter.shared.remove(card) }
                // The ring was chosen from what the drag announced. What arrived can be something else.
                let ring = RingKind.ring(for: urls)
                guard drop.item.accepts(urls), ring == drop.context.ring || drop.item.rings.contains(ring) else {
                    Jobs.fail("\(drop.item.title) can't use what was dropped.")
                    break
                }
                drop.context.urls = urls
                drop.context.ring = ring
                drop.item.run?(drop.context)
            }
            pendingDrops.removeAll { $0 === drop }
        }
    }

    // MARK: View state

    private func updatePanel(presented: Bool) {
        panel?.update(view: visualView(presented: presented))
    }

    private func visualView(presented: Bool) -> RingOverlayView {
        let look = Look.shared
        let items = visibleItems()
        let slices = items.map { item in
            RingVisualSlice(
                id: item.id,
                title: item.title,
                symbol: item.symbol,
                image: customImage(for: item.id),
                hasChildren: hasChildren(item),
                isOn: item.isOn?() ?? false
            )
        }
        let level = levels.last
        let centreTitle: String
        if let highlighted = item(id: highlightedID) {
            centreTitle = highlighted.title
        } else if items.isEmpty {
            centreTitle = "No slices yet"
        } else {
            centreTitle = level?.parentTitle ?? kind.title
        }
        return RingOverlayView(
            state: RingVisualState(
                slices: slices,
                highlightedID: highlightedID,
                centreTitle: centreTitle,
                pageIndex: level?.pageIndex ?? 0,
                pageCount: level?.pageCount ?? 1,
                levelTitle: level?.parentTitle,
                backHighlighted: pointsAtBack,
                pull: pull,
                chosenID: chosenID
            ),
            style: look.style,
            material: look.material,
            accent: look.accent,
            showsLabels: RingSettings.shared.showsLabels && !RingSettings.shared.isSmall,
            presented: presented,
            isSmall: RingSettings.shared.isSmall
        )
    }

    private func customImage(for id: String) -> NSImage? {
        guard let slice = RingSettings.shared.customSlices.first(where: { $0.id == id }) else { return nil }
        return CustomIconProvider.image(for: slice)
    }
}

extension ModifierState {
    init(_ flags: NSEvent.ModifierFlags) {
        self = []
        if flags.contains(.option) { insert(.option) }
        if flags.contains(.command) { insert(.command) }
        if flags.contains(.shift) { insert(.shift) }
        if flags.contains(.control) { insert(.control) }
        if flags.contains(.function) { insert(.function) }
    }

    init(_ flags: CGEventFlags) {
        self = []
        if flags.contains(.maskAlternate) { insert(.option) }
        if flags.contains(.maskCommand) { insert(.command) }
        if flags.contains(.maskShift) { insert(.shift) }
        if flags.contains(.maskControl) { insert(.control) }
        if flags.contains(.maskSecondaryFn) { insert(.function) }
    }
}
