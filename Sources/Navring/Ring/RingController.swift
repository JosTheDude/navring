import AppKit
import CoreGraphics
import UniformTypeIdentifiers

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

    private final class PendingDrop {
        let item: RingItem
        let resolution: DropResolution
        var dragEnded = false
        var executed = false

        init(item: RingItem, resolution: DropResolution) {
            self.item = item
            self.resolution = resolution
        }
    }

    private enum PageControl {
        case previous
        case next
    }

    private(set) var mode = Mode.none
    private var panel: RingPanel?
    private var levels: [RingLevel] = []
    private var urls: [URL] = []
    private var kind: RingKind = .starter
    private var contextPoint: CGPoint = .zero
    private var frontApp: NSRunningApplication?
    private var highlightedID: String?
    private var starterOpenedByGesture = false
    private var machine = RingGestureMachine()
    private var monitors: [Any] = []
    private var pollTimer: Timer?
    private var holdTimer: Timer?
    private var started = false
    private var dragPasteboardBaseline: Int?
    private var dragTrackingTimer: Timer?
    private var hoverTask: Task<Void, Never>?
    private var pendingDrop: PendingDrop?
    private var centrePopConsumedMouseDown = false
    private var closing = false

    private init() {}

    var isOpen: Bool { panel != nil }

    func start() {
        guard !started else { return }
        started = true
        machine.holdDelay = RingSettings.shared.holdDelay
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
        handleModifiers(ModifierState(CGEventSource.flagsState(.combinedSessionState)), eventDriven: false)
        let effects = machine.handle(.tick(ProcessInfo.processInfo.systemUptime))
        handle(effects: effects)
        if isOpen, CGEventSource.keyState(.combinedSessionState, key: 53) {
            handleMachineInput(.escape)
        }
        guard ModifierState(CGEventSource.flagsState(.combinedSessionState)).isExactlyOptionCommand else { return }
        if NSEvent.pressedMouseButtons != 0 {
            handleMachineInput(.otherMouseDown)
        } else if anotherNonModifierKeyIsDown() {
            handleMachineInput(.otherKeyDown)
        }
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
        machine.holdDelay = RingSettings.shared.holdDelay
        let effects = machine.handle(.modifiers(modifiers, at: ProcessInfo.processInfo.systemUptime))
        handle(effects: effects)
        if eventDriven {
            holdTimer?.invalidate()
            holdTimer = nil
            if machine.isHoldingStarter {
                let timer = Timer(timeInterval: RingSettings.shared.holdDelay + 0.02, repeats: false) { [weak self] _ in
                    Task { @MainActor in
                        guard let self else { return }
                        let effects = self.machine.handle(.tick(ProcessInfo.processInfo.systemUptime))
                        self.handle(effects: effects)
                    }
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
            if let pendingDrop {
                // performDragOperation and the global mouse-up can race draggingEnded on some sources.
                // Once the button is up the session is over, so this is also the fallback end signal.
                pendingDrop.dragEnded = true
                finishPendingDropIfReady()
            } else {
                // Give performDragOperation the same run-loop turn when the mouse-up observer wins the race.
                DispatchQueue.main.async { [weak self] in
                    guard let self, self.mode == .drag, self.pendingDrop == nil else { return }
                    self.closeRing()
                }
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
        guard mode == .none, !RingSettings.shared.isPaused else { return }
        let dragged = inferredDraggedURLs()
        guard !dragged.isEmpty else { return }
        openRing(kind: RingKind.ring(for: dragged), urls: dragged, at: point, mode: .drag)
    }

    private func openStarterRing(at point: CGPoint, gesture: Bool) {
        guard mode == .none, !RingSettings.shared.isPaused else { return }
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

    private func openRing(kind: RingKind, urls: [URL], at point: CGPoint, mode: Mode) {
        closeRing(animated: false)
        self.kind = kind
        self.urls = urls
        self.mode = mode
        contextPoint = point
        frontApp = NSWorkspace.shared.frontmostApplication
        highlightedID = nil
        pendingDrop = nil
        closing = false

        let plan = RingLayoutEngine.plan(
            kind: kind,
            catalogue: Registry.items,
            defaultIDs: Registry.defaultLayout[kind] ?? [],
            userIDs: RingSettings.shared.layout(for: kind),
            urls: urls
        )
        levels = [RingLevel(allItems: plan.items)]
        let size = CGSize(width: RingOverlayView.diameter, height: RingOverlayView.diameter)
        let centre = RingGeometry.clampedCentre(point, size: size, screens: NSScreen.screens.map(\.visibleFrame))
        let panel = RingPanel(initialView: visualView(presented: false))
        wire(panel: panel)
        self.panel = panel
        panel.show(centredAt: centre)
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

    private func inferredDraggedURLs() -> [URL] {
        let pasteboard = NSPasteboard(name: .drag)
        let fileURLs = DropResolution.fileURLs(from: pasteboard)
        if !fileURLs.isEmpty { return fileURLs }
        let types = Set(pasteboard.types ?? [])
        if let imageType = DropResolution.imagePasteboardTypes.first(where: { types.contains($0.type) }) {
            return [URL(fileURLWithPath: "/tmp/dragged-image.\(imageType.ext)")]
        }
        if (pasteboard.pasteboardItems ?? []).contains(where: { DropResolution.linkString(from: $0) != nil }) {
            return [URL(fileURLWithPath: "/tmp/dragged-link.webloc")]
        }
        if !NSFilePromiseReceiver.readableDraggedTypes.isEmpty,
           types.contains(where: { NSFilePromiseReceiver.readableDraggedTypes.contains($0.rawValue) }),
           let receivers = pasteboard.readObjects(forClasses: [NSFilePromiseReceiver.self], options: nil) as? [NSFilePromiseReceiver] {
            let promised = receivers.map { receiver in
                let typeIdentifier = receiver.fileTypes.first
                let ext = typeIdentifier.flatMap { UTType($0)?.preferredFilenameExtension } ?? "promise"
                return URL(fileURLWithPath: "/tmp/promised-file.\(ext)")
            }
            if !promised.isEmpty { return promised }
            return [URL(fileURLWithPath: "/tmp/promised-file")]
        }
        return []
    }

    private func finderSelectionURLs() -> [URL] {
        guard !NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.finder").isEmpty else { return [] }
        let source = """
        tell application "Finder"
            set selectedItems to selection as alias list
            set output to {}
            repeat with anItem in selectedItems
                set end of output to POSIX path of anItem
            end repeat
            return output
        end tell
        """
        guard let script = NSAppleScript(source: source) else { return [] }
        var error: NSDictionary?
        let result = script.executeAndReturnError(&error)
        guard error == nil else { return [] }
        var urls: [URL] = []
        for index in 1...result.numberOfItems {
            guard let item = result.atIndex(index) else { continue }
            if let path = item.stringValue, path.hasPrefix("/") {
                urls.append(URL(fileURLWithPath: path))
            }
        }
        return urls
    }

    // MARK: Pointer and keyboard interaction

    private func visibleItems() -> [RingItem] {
        levels.last?.visibleItems ?? []
    }

    private func item(id: String?) -> RingItem? {
        visibleItems().first { $0.id == id }
    }

    private func updatePointer(_ point: CGPoint) {
        guard mode != .none, !closing else { return }
        hoverTask?.cancel()
        if let control = pageControl(at: point) {
            highlightedID = nil
            schedulePageControl(control)
            updatePanel(presented: true)
            return
        }
        let hit = RingGeometry.hit(
            at: point,
            centre: RingOverlayView.centre,
            count: visibleItems().count,
            innerRadius: RingOverlayView.hitInnerRadius(for: Look.shared.style),
            outerRadius: RingOverlayView.hitOuterRadius
        )
        switch hit {
        case let .slice(index):
            let items = visibleItems()
            guard items.indices.contains(index) else { return }
            highlightedID = items[index].id
            scheduleOpenChildren(items[index])
        case .centre:
            highlightedID = nil
        case .outside:
            highlightedID = nil
            if levels.count > 1, mode == .drag { schedulePopLevel() }
        }
        updatePanel(presented: true)
    }

    private func scheduleOpenChildren(_ item: RingItem) {
        guard hasChildren(item) else { return }
        let id = item.id
        hoverTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(430))
            guard !Task.isCancelled, let self, self.highlightedID == id else { return }
            self.openChildren(of: item)
        }
    }

    private func schedulePopLevel() {
        hoverTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(280))
            guard !Task.isCancelled, let self, self.levels.count > 1 else { return }
            self.levels.removeLast()
            self.highlightedID = nil
            self.updatePanel(presented: true)
        }
    }

    private func schedulePageControl(_ control: PageControl) {
        hoverTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(280))
            guard !Task.isCancelled, let self else { return }
            self.changePage(control == .next ? 1 : -1)
        }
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
        if let control = pageControl(at: point) {
            changePage(control == .next ? 1 : -1)
            return
        }
        if case .centre = hit(at: point), levels.count > 1 {
            levels.removeLast()
            highlightedID = nil
            centrePopConsumedMouseDown = true
            updatePanel(presented: true)
        }
    }

    private func mouseUpInRing(_ point: CGPoint) {
        guard mode == .starter else { return }
        if centrePopConsumedMouseDown {
            centrePopConsumedMouseDown = false
            return
        }
        if pageControl(at: point) != nil { return }
        switch hit(at: point) {
        case .slice:
            activateHighlighted()
        case .centre:
            if levels.count == 1 { closeRing() }
        case .outside:
            closeRing()
        }
    }

    private func hit(at point: CGPoint) -> RingHit {
        RingGeometry.hit(
            at: point,
            centre: RingOverlayView.centre,
            count: visibleItems().count,
            innerRadius: RingOverlayView.hitInnerRadius(for: Look.shared.style),
            outerRadius: RingOverlayView.hitOuterRadius
        )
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
        case 126:
            if levels.count > 1 {
                levels.removeLast()
                highlightedID = nil
                updatePanel(presented: true)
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
        highlightedID = nil
        updatePanel(presented: true)
    }

    private func finishStarterRelease() {
        guard mode == .starter, starterOpenedByGesture else { return }
        if let panel {
            let windowPoint = panel.convertPoint(fromScreen: NSEvent.mouseLocation)
            updatePointer(panel.container.convert(windowPoint, from: nil))
        }
        if highlightedID != nil {
            activateHighlighted()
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
        let context = RingContext(urls: urls, ring: kind, point: contextPoint, frontApp: frontApp)
        let eligible = RingLayoutEngine.eligibleChildren(of: item, context: context)
        guard !eligible.isEmpty else { return }
        levels.append(RingLevel(parentTitle: item.title, allItems: eligible))
        highlightedID = nil
        updatePanel(presented: true)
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
        run(item, urls: urls)
    }

    private func run(_ item: RingItem, urls runURLs: [URL]) {
        let context = RingContext(urls: runURLs, ring: kind, point: contextPoint, frontApp: frontApp)
        closeRing()
        item.run?(context)
    }

    func closeRing(animated: Bool = true) {
        guard let panel else { return }
        guard !closing else { return }
        closing = true
        hoverTask?.cancel()
        machine.ringClosed()
        starterOpenedByGesture = false
        mode = .none
        highlightedID = nil
        levels.removeAll()
        urls.removeAll()
        pendingDrop = nil
        if animated {
            panel.update(view: visualView(presented: false, empty: true))
        }
        self.panel = nil
        panel.dismiss(animated: animated) {
            // The panel owns its hosting view; ordering it out is sufficient.
        }
    }

    // MARK: Drop destination

    private func dragOperation(for info: NSDraggingInfo) -> NSDragOperation {
        guard mode == .drag,
              info.draggingSourceOperationMask.contains(.copy),
              let item = item(id: highlightedID),
              item.run != nil else { return [] }
        return .copy
    }

    private func performDrop(_ info: NSDraggingInfo) -> Bool {
        guard mode == .drag, !closing, info.draggingSourceOperationMask.contains(.copy) else { return false }
        guard let item = item(id: highlightedID), item.run != nil else { return false }
        let folder = DropResolution.newDropFolder()
        let resolution = DropResolution(pasteboard: info.draggingPasteboard, folder: folder) { [weak self] _ in
            self?.finishPendingDropIfReady()
        }
        pendingDrop = PendingDrop(item: item, resolution: resolution)
        return true
    }

    private func draggingEnded() {
        if let pendingDrop {
            pendingDrop.dragEnded = true
            finishPendingDropIfReady()
        } else if mode == .drag {
            closeRing()
        }
    }

    private func finishPendingDropIfReady() {
        guard let pending = pendingDrop, pending.dragEnded, !pending.executed else { return }
        switch pending.resolution.state {
        case .running:
            return
        case let .failed(message):
            pending.executed = true
            closeRing()
            Jobs.fail(message)
        case let .finished(resolvedURLs):
            pending.executed = true
            run(pending.item, urls: resolvedURLs)
        }
    }

    // MARK: View state

    private func updatePanel(presented: Bool) {
        panel?.update(view: visualView(presented: presented))
    }

    private func visualView(presented: Bool, empty: Bool = false) -> RingOverlayView {
        let look = Look.shared
        let items = empty ? [] : visibleItems()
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
        if empty {
            centreTitle = ""
        } else if let highlighted = item(id: highlightedID) {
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
                levelTitle: level?.parentTitle
            ),
            style: look.style,
            material: look.material,
            accent: look.accent,
            showsLabels: RingSettings.shared.showsLabels,
            presented: presented
        )
    }

    private func customImage(for id: String) -> NSImage? {
        guard let slice = RingSettings.shared.customSlices.first(where: { $0.id == id }) else { return nil }
        return CustomIconProvider.image(for: slice)
    }
}

private extension ModifierState {
    init(_ flags: NSEvent.ModifierFlags) {
        option = flags.contains(.option)
        command = flags.contains(.command)
        shift = flags.contains(.shift)
        control = flags.contains(.control)
        function = flags.contains(.function)
        capsLock = flags.contains(.capsLock)
    }

    init(_ flags: CGEventFlags) {
        option = flags.contains(.maskAlternate)
        command = flags.contains(.maskCommand)
        shift = flags.contains(.maskShift)
        control = flags.contains(.maskControl)
        function = flags.contains(.maskSecondaryFn)
        capsLock = flags.contains(.maskAlphaShift)
    }
}
