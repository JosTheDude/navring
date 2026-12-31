import AppKit
import CoreGraphics
import Foundation
import Testing
@testable import Navring

@Suite struct RingGeometryTests {
    private let centre = CGPoint(x: 200, y: 200)

    @Test @MainActor func theSmallRingIsHitWhereItIsDrawn() {
        let centre = RingOverlayView.centre, scale = RingOverlayView.scale(isSmall: true)
        let icon = CGPoint(x: centre.x, y: centre.y - 132 * scale) // the first slice, as drawn
        func hit(_ point: CGPoint) -> RingHit {
            RingGeometry.hit(at: RingOverlayView.ringPoint(point, scale: scale), centre: centre, count: 4,
                             innerRadius: RingOverlayView.hitInnerRadius(for: .ring), outerRadius: RingOverlayView.hitOuterRadius)
        }
        #expect(hit(icon) == .slice(0) && hit(centre) == .centre)
        #expect(hit(CGPoint(x: centre.x, y: centre.y - 150)) == .outside)
        #expect(RingOverlayView.ringPoint(icon, scale: 1) == icon)
    }

    @Test func sliceAnglesAreClockwiseFromTwelveOclock() {
        #expect(RingGeometry.hit(at: CGPoint(x: 200, y: 80), centre: centre, count: 4, innerRadius: 50, outerRadius: 150) == .slice(0))
        #expect(RingGeometry.hit(at: CGPoint(x: 320, y: 200), centre: centre, count: 4, innerRadius: 50, outerRadius: 150) == .slice(1))
        #expect(RingGeometry.hit(at: CGPoint(x: 200, y: 320), centre: centre, count: 4, innerRadius: 50, outerRadius: 150) == .slice(2))
        #expect(RingGeometry.hit(at: CGPoint(x: 80, y: 200), centre: centre, count: 4, innerRadius: 50, outerRadius: 150) == .slice(3))
    }

    @Test func sectorBoundariesBelongToTheNextSliceSymmetrically() {
        func point(atClockwiseAngle degrees: CGFloat) -> CGPoint {
            let angle = degrees * .pi / 180
            return CGPoint(x: centre.x + 100 * sin(angle), y: centre.y - 100 * cos(angle))
        }
        #expect(RingGeometry.hit(at: point(atClockwiseAngle: 44.9), centre: centre, count: 4, innerRadius: 50, outerRadius: 150) == .slice(0))
        #expect(RingGeometry.hit(at: point(atClockwiseAngle: 45.1), centre: centre, count: 4, innerRadius: 50, outerRadius: 150) == .slice(1))
    }

    @Test func centreAndOutsideAreDistinct() {
        #expect(RingGeometry.hit(at: centre, centre: centre, count: 4, innerRadius: 50, outerRadius: 150) == .centre)
        #expect(RingGeometry.hit(at: CGPoint(x: 200, y: 20), centre: centre, count: 4, innerRadius: 50, outerRadius: 150) == .outside)
    }

    @Test func wedgeArcAnglesAreCentredOnMatchingHitSectors() {
        let first = RingWedgeGeometry.angles(index: 0, count: 4, gapDegrees: 0)
        #expect(abs(first.start - -135) < 0.001)
        #expect(abs(first.end - -45) < 0.001)
        let second = RingWedgeGeometry.angles(index: 1, count: 4, gapDegrees: 0)
        #expect(abs(second.start - -45) < 0.001)
        #expect(abs(second.end - 45) < 0.001)
    }

    @Test func positionsMatchHitSectors() {
        for count in [1, 3, 10] {
            for index in 0..<count {
                let point = RingGeometry.position(index: index, count: count, centre: centre, radius: 100)
                #expect(RingGeometry.hit(at: point, centre: centre, count: count, innerRadius: 50, outerRadius: 150) == .slice(index))
            }
        }
    }

    @Test func clampsInsideScreensWithNegativeOrigins() {
        let screens = [
            CGRect(x: -1440, y: -200, width: 1440, height: 900),
            CGRect(x: 0, y: 0, width: 1512, height: 982),
        ]
        let size = CGSize(width: 440, height: 440)
        let clampedLeft = RingGeometry.clampedCentre(CGPoint(x: -1500, y: -250), size: size, screens: screens)
        #expect(abs(clampedLeft.x - (-1440 + 12 + 220)) < 0.01)
        #expect(abs(clampedLeft.y - (-200 + 12 + 220)) < 0.01)

        let insideRight = RingGeometry.clampedCentre(CGPoint(x: 700, y: 500), size: size, screens: screens)
        #expect(insideRight == CGPoint(x: 700, y: 500))

        let clampedRight = RingGeometry.clampedCentre(CGPoint(x: 1600, y: 900), size: size, screens: screens)
        #expect(abs(clampedRight.x - (1512 - 12 - 220)) < 0.01)
        #expect(abs(clampedRight.y - (982 - 12 - 220)) < 0.01)
    }
}

@Suite struct RingLayoutTests {
    private func item(_ id: String, rings: Set<RingKind> = [.image], accepting: Bool = true, children: [RingItem] = []) -> RingItem {
        RingItem(id: id, title: id, symbol: "circle", rings: rings, children: children, accepts: { _ in accepting }, run: { _ in })
    }

    @Test func defaultOrderUnknownIDsAndOverflow() {
        let catalogue = [item("one"), item("two"), item("three"), item("four")]
        let plan = RingLayoutEngine.plan(kind: .image, catalogue: catalogue, defaultIDs: ["two", "missing", "one"], userIDs: nil, urls: [])
        #expect(plan.items.map(\.id) == ["two", "one", RingLayoutEngine.overflowID(for: .image)])
        #expect(plan.overflow.map(\.id) == ["three", "four"])
        #expect(plan.unknownIDs == ["missing"])
        #expect(plan.items.last?.children.map(\.id) == ["three", "four"])
    }

    @Test func starterOverflowIsCalledUtilities() {
        let plan = RingLayoutEngine.plan(kind: .starter, catalogue: [item("one", rings: [.starter])], defaultIDs: [], userIDs: nil, urls: [])
        #expect(plan.items.first?.title == "Utilities")
    }

    @Test func userLayoutReordersAndOmissionMovesItemsToOverflow() {
        let catalogue = [item("one"), item("two"), item("three")]
        let plan = RingLayoutEngine.plan(kind: .image, catalogue: catalogue, defaultIDs: ["one"], userIDs: ["three", "one"], urls: [])
        #expect(plan.items.map(\.id) == ["three", "one", RingLayoutEngine.overflowID(for: .image)])
        #expect(plan.overflow.map(\.id) == ["two"])
    }

    @Test func acceptsFilteringRemovesIneligibleItemsEverywhere() {
        let catalogue = [item("yes"), item("no", accepting: false)]
        let plan = RingLayoutEngine.plan(kind: .image, catalogue: catalogue, defaultIDs: ["yes", "no"], userIDs: nil, urls: [])
        #expect(plan.items.map(\.id) == ["yes"])
        #expect(plan.overflow.isEmpty)
    }

    @Test func duplicateLayoutIDsAndNestedCatalogueIDsAreHandledOnce() {
        let child = item("child")
        let parent = item("parent", children: [child])
        let plan = RingLayoutEngine.plan(kind: .image, catalogue: [parent], defaultIDs: ["child", "child", "parent"], userIDs: nil, urls: [])
        #expect(plan.items.map(\.id) == ["child", "parent"])
    }

    @Test func nestedChildrenDoNotReappearInOverflowWhenTheirParentIsPinned() {
        let child = item("child")
        let parent = item("parent", children: [child])
        let other = item("other")
        let plan = RingLayoutEngine.plan(kind: .image, catalogue: [parent, other], defaultIDs: ["parent"], userIDs: nil, urls: [])
        #expect(plan.overflow.map(\.id) == ["other"])
    }

    @MainActor @Test func nestedChildrenRemainVisibleWhenTheirParentBringsThemAcrossRings() {
        let child = item("child", rings: [.file])
        let parent = item("parent", rings: [.image], children: [child])
        let context = RingContext(urls: [], ring: .image, point: .zero, frontApp: nil)
        #expect(RingLayoutEngine.eligibleChildren(of: parent, context: context).map(\.id) == ["child"])
    }

    @Test func levelsOverTenItemsArePaged() {
        let items = (1...23).map { item("item\($0)") }
        #expect(RingLayoutPlan.pageCount(for: items) == 3)
        #expect(RingLayoutPlan.page(items, index: 0).count == 10)
        #expect(RingLayoutPlan.page(items, index: 1).count == 10)
        #expect(RingLayoutPlan.page(items, index: 2).map(\.id) == ["item21", "item22", "item23"])
        #expect(RingLayoutPlan.page(items, index: 99).first?.id == "item21")
    }
}

@Suite struct RingGestureMachineTests {
    private let optionCommand = ModifierState([.option, .command])

    @Test func dragStartsOnlyWhenPasteboardChangesAndOptionOpensRing() {
        var machine = RingGestureMachine(holdDelay: 0.5)
        #expect(machine.handle(.mouseDown(at: 0)).isEmpty)
        #expect(machine.handle(.mouseDragged(at: 0.1, point: CGPoint(x: 1, y: 1), pasteboardChanged: false)).isEmpty)
        #expect(machine.handle(.mouseDragged(at: 0.2, point: CGPoint(x: 2, y: 2), pasteboardChanged: true)).isEmpty)
        let effects = machine.handle(.modifiers(ModifierState([.option]), at: 0.3))
        #expect(effects == [.openDragRing(.zero)])
    }

    @Test func dragAlreadyInProgressOpensOnNextDraggedEventWhenOptionWasDown() {
        var machine = RingGestureMachine()
        _ = machine.handle(.mouseDown(at: 0))
        _ = machine.handle(.modifiers(ModifierState([.option]), at: 0.1))
        let effects = machine.handle(.mouseDragged(at: 0.2, point: CGPoint(x: 30, y: 40), pasteboardChanged: true))
        #expect(effects == [.openDragRing(CGPoint(x: 30, y: 40))])
    }

    @Test func optionCommandHoldOpensStarterOnlyAfterDelay() {
        var machine = RingGestureMachine(holdDelay: 0.5)
        _ = machine.handle(.modifiers(optionCommand, at: 1))
        #expect(machine.handle(.tick(1.49)).isEmpty)
        #expect(machine.handle(.tick(1.5)) == [.openStarter])
    }

    @Test func releasingBeforeDelayCancelsStarter() {
        var machine = RingGestureMachine(holdDelay: 0.5)
        _ = machine.handle(.modifiers(optionCommand, at: 0))
        #expect(machine.handle(.modifiers(ModifierState([]), at: 0.3)) == [.cancelStarter])
    }

    @Test func anotherKeyOrMouseButtonCancelsStarterHold() {
        var machine = RingGestureMachine(holdDelay: 0.5)
        _ = machine.handle(.modifiers(optionCommand, at: 0))
        #expect(machine.handle(.otherKeyDown) == [.cancelStarter])

        machine = RingGestureMachine(holdDelay: 0.5)
        _ = machine.handle(.modifiers(optionCommand, at: 0))
        #expect(machine.handle(.mouseDown(at: 0.2)) == [.cancelStarter])
    }

    @Test func releaseAfterOpenFinishesOverHighlightedSliceRatherThanCancelling() {
        var machine = RingGestureMachine(holdDelay: 0.2)
        _ = machine.handle(.modifiers(optionCommand, at: 0))
        #expect(machine.handle(.tick(0.2)) == [.openStarter])
        #expect(machine.handle(.modifiers(ModifierState([.option]), at: 0.3)) == [.finishStarter])
    }

    @Test func extraModifierPreventsStarterGesture() {
        var machine = RingGestureMachine(holdDelay: 0.2)
        _ = machine.handle(.modifiers(ModifierState([.option, .command, .shift]), at: 0))
        #expect(machine.handle(.tick(1)).isEmpty)
    }

    @Test func extraModifierAfterOpenCancelsInsteadOfFinishing() {
        var machine = RingGestureMachine(holdDelay: 0.2)
        _ = machine.handle(.modifiers(optionCommand, at: 0))
        #expect(machine.handle(.tick(0.2)) == [.openStarter])
        #expect(machine.handle(.modifiers(ModifierState([.option, .command, .shift]), at: 0.3)) == [.cancelRing])
    }

    @Test func extraModifierCancelsEvenWhenOneKeyIsAlreadyUp() {
        var machine = RingGestureMachine(holdDelay: 0.55)
        _ = machine.handle(.modifiers(ModifierState([.option, .command]), at: 0))
        #expect(machine.handle(.tick(0.6)) == [.openStarter])
        #expect(machine.handle(.modifiers(ModifierState([.option, .shift]), at: 0.8)) == [.cancelRing])
    }

    @Test func aSliceThatAppearedUnderAStillPointerWasNotAimedAt() {
        // Opened next to the screen edge, so a slice is under the pointer at once
        let opened = RingAim(point: CGPoint(x: 1340, y: 450))
        #expect(!opened.isDeliberate(at: CGPoint(x: 1342, y: 451), now: 100))
        #expect(opened.isDeliberate(at: CGPoint(x: 1300, y: 450), now: 100))
        let secondLevel = RingAim(point: .zero, changedAt: 100)
        #expect(!secondLevel.isDeliberate(at: .zero, now: 105))
        #expect(!secondLevel.isDeliberate(at: CGPoint(x: 20, y: 0), now: 100.1))
        #expect(secondLevel.isDeliberate(at: CGPoint(x: 20, y: 0), now: 100.5))
    }

    @MainActor @Test func aDropWithAMissingFileDoesNothing() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("navring-missing-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let here = folder.appendingPathComponent("here.txt"), gone = folder.appendingPathComponent("gone.txt")
        try Data("x".utf8).write(to: here)
        let pasteboard = NSPasteboard(name: NSPasteboard.Name("navring-missing-\(UUID().uuidString)"))
        defer { pasteboard.releaseGlobally() }
        pasteboard.clearContents()
        pasteboard.writeObjects([here as NSURL, gone as NSURL])
        guard case .failed = DropResolution(pasteboard: pasteboard, folder: folder, finish: { _ in }).state else {
            Issue.record("A drop with a missing file must fail")
            return
        }
        let shelf = try ShelfStore(folder: folder.appendingPathComponent("shelf"))
        #expect(throws: ToolError.self) { try shelf.add([here, gone]) }
        #expect(shelf.load().isEmpty)
    }

    @Test func bothGesturesFollowTheChosenKeys() {
        var machine = RingGestureMachine(holdDelay: 0.2)
        machine.dragKeys = .shift
        machine.starterKeys = [.control, .shift]
        _ = machine.handle(.modifiers(optionCommand, at: 0))
        #expect(machine.handle(.tick(1)).isEmpty)
        _ = machine.handle(.modifiers([], at: 1))
        _ = machine.handle(.modifiers([.control, .shift], at: 2))
        #expect(machine.handle(.tick(2.3)) == [.openStarter])
        #expect(machine.handle(.modifiers([], at: 2.5)) == [.finishStarter])
        machine.ringClosed()
        _ = machine.handle(.mouseDown(at: 3))
        _ = machine.handle(.mouseDragged(at: 3.1, point: .zero, pasteboardChanged: true))
        #expect(machine.handle(.modifiers(.option, at: 3.2)).isEmpty)
        #expect(machine.handle(.modifiers(.shift, at: 3.3)) == [.openDragRing(.zero)])
    }

    @Test func escapeCancelsAnOpenRing() {
        var machine = RingGestureMachine()
        #expect(machine.handle(.escape) == [.cancelRing])
    }

    @Test func escapeSuppressesDragRingUntilOptionIsPressedAgain() {
        var machine = RingGestureMachine()
        _ = machine.handle(.mouseDown(at: 0))
        _ = machine.handle(.mouseDragged(at: 0.1, point: .zero, pasteboardChanged: true))
        #expect(machine.handle(.modifiers(ModifierState([.option]), at: 0.2)) == [.openDragRing(.zero)])
        #expect(machine.handle(.escape) == [.cancelRing])
        machine.ringClosed()
        #expect(machine.handle(.tick(0.3)).isEmpty)
        _ = machine.handle(.modifiers(ModifierState([]), at: 0.4))
        #expect(machine.handle(.modifiers(ModifierState([.option]), at: 0.5)) == [.openDragRing(.zero)])
    }

    @Test func repeatedPollsNeitherFinishAnOpenRingNorRestartACancelledHold() {
        var machine = RingGestureMachine(holdDelay: 0.2)
        _ = machine.handle(.modifiers(optionCommand, at: 0))
        #expect(machine.handle(.tick(0.2)) == [.openStarter])
        #expect(machine.handle(.modifiers(optionCommand, at: 0.4)).isEmpty)

        machine = RingGestureMachine(holdDelay: 0.2)
        _ = machine.handle(.modifiers(optionCommand, at: 0))
        #expect(machine.handle(.otherKeyDown) == [.cancelStarter])
        _ = machine.handle(.modifiers(optionCommand, at: 0.1))
        #expect(machine.handle(.tick(5)).isEmpty)
    }

    @Test func closedDragRingWaitsForAFreshOptionPress() {
        var machine = RingGestureMachine()
        _ = machine.handle(.mouseDown(at: 0))
        _ = machine.handle(.modifiers(ModifierState([.option]), at: 0.1))
        #expect(machine.handle(.mouseDragged(at: 0.2, point: CGPoint(x: 1, y: 1), pasteboardChanged: true)).count == 1)
        machine.ringClosed()
        #expect(machine.handle(.mouseDragged(at: 0.3, point: CGPoint(x: 2, y: 2), pasteboardChanged: true)).isEmpty)
    }

    @Test func aDragThatCouldNotOpenARingDoesNotBlockTheNextOne() {
        var machine = RingGestureMachine()
        for start in [0.0, 1.0] {
            _ = machine.handle(.modifiers(ModifierState([]), at: start))
            _ = machine.handle(.mouseDown(at: start))
            _ = machine.handle(.mouseDragged(at: start + 0.1, point: .zero, pasteboardChanged: true))
            // The controller never reports ringClosed, because nothing opened.
            #expect(machine.handle(.modifiers(ModifierState([.option]), at: start + 0.2)) == [.openDragRing(.zero)])
            _ = machine.handle(.mouseUp(at: start + 0.3))
        }
    }

    @Test func clickingAnOpenStarterRingIsAllowedButAnotherKeyCancels() {
        var machine = RingGestureMachine(holdDelay: 0.2)
        _ = machine.handle(.modifiers(optionCommand, at: 0))
        #expect(machine.handle(.tick(0.2)) == [.openStarter])
        #expect(machine.handle(.mouseDown(at: 0.3)).isEmpty)
        #expect(machine.handle(.otherKeyDown) == [.cancelRing])
    }
}


@MainActor @Suite struct RingShortcutTests {
    @Test func recordedKeysAreSavedOnceAllAreReleased() throws {
        let name = "\(NSTemporaryDirectory())navring-keys-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let settings = RingSettings(defaults: defaults)
        let recorder = ShortcutRecorder(settings: settings)
        #expect(settings.keys(for: .starter) == [.option, .command])

        recorder.toggle(.starter)
        recorder.modifiersChanged(.control)
        recorder.modifiersChanged([])
        #expect(recorder.problem != nil && recorder.active == .starter)
        for keys: ModifierState in [.control, [.control, .shift], .shift] { recorder.modifiersChanged(keys) }
        #expect(settings.keys(for: .starter) == [.option, .command])
        recorder.modifiersChanged([])
        #expect(recorder.active == nil)
        #expect(RingSettings(defaults: defaults).keys(for: .starter) == [.control, .shift])

        // A drop with Command held is offered as a move, which the ring refuses.
        recorder.toggle(.drag)
        recorder.modifiersChanged(.command)
        recorder.modifiersChanged([])
        #expect(recorder.active == .drag && settings.keys(for: .drag) == .option)
        recorder.toggle(.drag)
        #expect(recorder.active == nil)
    }
}

@MainActor @Suite struct RingBackTests {
    private let middle = RingOverlayView.centre

    /// A ring that is never shown, with its second level open.
    private func openSecondLevel(_ mode: RingController.Mode) throws -> (RingController, RingContainerView) {
        let controller = RingController()
        controller.showPanel = { _, _, _ in }
        controller.openRing(kind: .starter, urls: [], at: .zero, mode: mode)
        let ring = try #require(controller.panel?.container)
        let items = controller.visibleItems()
        let parent = try #require(items.firstIndex { !$0.children.isEmpty })
        ring.onMove(RingGeometry.position(index: parent, count: items.count, centre: middle, radius: 140))
        return (controller, ring)
    }

    private func wait(for depth: Int, in controller: RingController) async throws {
        for _ in 0..<60 where controller.depth != depth { try await Task.sleep(for: .milliseconds(50)) }
        #expect(controller.depth == depth)
    }

    @Test(arguments: [RingController.Mode.drag, .starter]) func restingOnTheMiddleGoesBack(mode: RingController.Mode) async throws {
        let (controller, ring) = try openSecondLevel(mode)
        defer { controller.closeRing(animated: false) }
        try await wait(for: 2, in: controller)
        ring.onMove(middle)
        try await wait(for: 1, in: controller)
        #expect(controller.isOpen)
    }

    @Test func clickingTheMiddleGoesBackAndADoubleClickDoesNotClose() async throws {
        let (controller, ring) = try openSecondLevel(.starter)
        defer { controller.closeRing(animated: false) }
        try await wait(for: 2, in: controller)
        for _ in 0..<2 {
            ring.onDown(middle)
            ring.onUp(middle)
            #expect(controller.depth == 1)
        }
        try await Task.sleep(for: .milliseconds(350))
        ring.onDown(middle)
        ring.onUp(middle)
        #expect(!controller.isOpen)
    }
}

@MainActor @Test func menuBarItemsAllHaveIconsAndNoEmptyGroups() {
    let menu = NSMenu()
    MenuBarController.shared.rebuild(menu)
    for item in menu.items where !item.isSeparatorItem && item.view == nil { #expect(item.image != nil, "\(item.title)") }
    #expect(menu.items.first?.isSeparatorItem == false && menu.items.last?.isSeparatorItem == false)
    #expect(!zip(menu.items, menu.items.dropFirst()).contains { $0.isSeparatorItem && $1.isSeparatorItem })
}

@MainActor @Suite struct RingPullTests {
    private let middle = RingOverlayView.centre
    private var commit: CGFloat { RingPull.short.end }

    /// A ring of four harmless slices that is never shown. The first slice points up.
    private func open(_ mode: RingController.Mode, run: @escaping @MainActor () -> Void) -> (RingController, RingContainerView)? {
        let controller = RingController()
        controller.showPanel = { _, _, _ in }
        controller.catalogue = {
            ["system.clipboard", "system.focus", "system.darkMode", "system.missionControl"].map { id in
                RingItem(id: id, title: id, symbol: "circle", rings: [.starter], run: { _ in run() })
            }
        }
        controller.openRing(kind: .starter, urls: [], at: .zero, mode: mode)
        #expect(controller.visibleItems().count == 4)
        return controller.panel.map { (controller, $0.container) }
    }

    private func up(_ distance: CGFloat) -> CGPoint { CGPoint(x: middle.x, y: middle.y - distance) }

    @Test func pullingASliceOutChoosesItOnce() async throws {
        var runs = 0
        let (controller, ring) = try #require(open(.starter) { runs += 1 })
        ring.onMove(up(140))
        try await Task.sleep(for: .milliseconds(200))
        ring.onMove(up(commit - 4))
        #expect(controller.isOpen)
        ring.onMove(up(commit))
        ring.onMove(up(commit + 5))
        #expect(!controller.isOpen)
        for _ in 0..<40 where runs == 0 { try await Task.sleep(for: .milliseconds(50)) }
        #expect(runs == 1)
    }

    @Test func leavingInAHurryChoosesNothing() async throws {
        var runs = 0
        let (controller, ring) = try #require(open(.starter) { runs += 1 })
        defer { controller.closeRing(animated: false) }
        ring.onMove(up(140))
        ring.onMove(up(commit + 5))
        try await Task.sleep(for: .milliseconds(200))
        ring.onMove(up(commit + 6))
        #expect(controller.isOpen)
        #expect(runs == 0)
    }

    @Test func aDragIsNotChosenUntilItIsDropped() async throws {
        let (controller, ring) = try #require(open(.drag) { Issue.record("A drag ran without a drop") })
        defer { controller.closeRing(animated: false) }
        ring.onMove(up(140))
        try await Task.sleep(for: .milliseconds(200))
        ring.onMove(up(commit + 5))
        try await Task.sleep(for: .milliseconds(400))
        #expect(controller.isOpen)
    }

    /// A submenu of two on the first slice, opened by pulling it out.
    private func pullOpen(_ mode: RingController.Mode) async throws -> (RingController, RingContainerView) {
        let controller = RingController()
        controller.showPanel = { _, _, _ in }
        controller.catalogue = {
            let children = ["one", "two"].map { id in
                RingItem(id: id, title: id, symbol: "circle", rings: [.starter], run: { _ in Issue.record("A slice of the submenu ran") })
            }
            return [RingItem(id: "system.clipboard", title: "Parent", symbol: "circle", rings: [.starter], children: children)]
        }
        controller.openRing(kind: .starter, urls: [], at: .zero, mode: mode)
        let ring = try #require(controller.panel?.container)
        ring.onMove(up(140))
        try await Task.sleep(for: .milliseconds(200))
        ring.onMove(up(commit))
        return (controller, ring)
    }

    @Test(arguments: [RingController.Mode.starter, .drag])
    func pullingOpensASubmenuAndGoesNoFurther(_ mode: RingController.Mode) async throws {
        let (controller, ring) = try await pullOpen(mode)
        defer { controller.closeRing(animated: false) }
        #expect(controller.depth == 2)
        // Still outside: neither chosen nor left, however long it takes.
        ring.onMove(up(commit + 5))
        try await Task.sleep(for: .milliseconds(500))
        ring.onMove(up(200))
        try await Task.sleep(for: .milliseconds(200))
        ring.onMove(up(commit + 5))
        #expect(controller.isOpen)
        #expect(controller.depth == 2)
    }

    @Test func pullingOpensNoSubmenuWhenTurnedOff() async throws {
        let before = RingSettings.shared.pullOpensSubmenus
        RingSettings.shared.pullOpensSubmenus = false
        defer { RingSettings.shared.pullOpensSubmenus = before }
        let (controller, _) = try await pullOpen(.starter)
        defer { controller.closeRing(animated: false) }
        #expect(controller.depth == 1)
    }

    @Test func offNeverPulls() {
        #expect(RingPull.off.progress(at: up(400), centre: middle) == 0)
        #expect(RingPull.short.progress(at: up(100), centre: middle) == 0)
        #expect(RingPull.long.progress(at: up(400), centre: middle) == 1)
    }

    /// The panel is larger than the ring, but its points are still the ring's.
    @Test func panelMarginKeepsRingCoordinates() throws {
        let (controller, ring) = try #require(open(.starter) {})
        defer { controller.closeRing(animated: false) }
        #expect(ring.convert(CGPoint(x: ring.frame.midX, y: ring.frame.midY), from: nil) == middle)
    }
}

@Suite struct DropResolutionTests {
    @MainActor private func resolve(_ pasteboard: NSPasteboard) -> (DropResolution, URL) {
        let folder = DropResolution.newDropFolder()
        let resolution = DropResolution(pasteboard: pasteboard, folder: folder) { _ in }
        return (resolution, folder)
    }

    @MainActor @Test func fileURLsAreUsedDirectlyWithoutCopying() async {
        let pasteboard = NSPasteboard.withUniqueName()
        let source = FileManager.default.temporaryDirectory.appendingPathComponent("navring-drop-\(UUID().uuidString).jpg")
        try? Data("x".utf8).write(to: source)
        defer { try? FileManager.default.removeItem(at: source) }
        let item = NSPasteboardItem()
        item.setString(source.absoluteString, forType: .fileURL)
        pasteboard.clearContents()
        #expect(pasteboard.writeObjects([item]))

        let (resolution, folder) = resolve(pasteboard)
        guard case let .finished(urls) = resolution.state else {
            Issue.record("Expected file URLs to resolve")
            return
        }
        #expect(urls == [source])
        #expect(!FileManager.default.fileExists(atPath: folder.path))
    }

    @MainActor @Test func draggedPNGDataIsWrittenToTemporaryFolder() async {
        guard let pngData = Data(base64Encoded: "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==") else {
            Issue.record("PNG fixture should decode")
            return
        }
        let pasteboard = NSPasteboard.withUniqueName()
        let item = NSPasteboardItem()
        item.setData(pngData, forType: .png)
        pasteboard.clearContents()
        #expect(pasteboard.writeObjects([item]))

        let (resolution, folder) = resolve(pasteboard)
        defer { try? FileManager.default.removeItem(at: folder) }
        guard case let .finished(urls) = resolution.state else {
            Issue.record("Expected PNG data to resolve")
            return
        }
        #expect(urls.count == 1)
        #expect(urls[0].pathExtension == "png")
        #expect((try? Data(contentsOf: urls[0])) == pngData)
    }

    @MainActor @Test func draggedLinksBecomeWebLocationFiles() async {
        let pasteboard = NSPasteboard.withUniqueName()
        let item = NSPasteboardItem()
        item.setString("https://example.com", forType: .URL)
        pasteboard.clearContents()
        #expect(pasteboard.writeObjects([item]))

        let (resolution, folder) = resolve(pasteboard)
        defer { try? FileManager.default.removeItem(at: folder) }
        guard case let .finished(urls) = resolution.state else {
            Issue.record("Expected link data to resolve")
            return
        }
        #expect(urls.count == 1)
        #expect(urls[0].pathExtension == "webloc")
        let plist = try? PropertyListSerialization.propertyList(from: Data(contentsOf: urls[0]), format: nil) as? [String: String]
        #expect(plist?["URL"] == "https://example.com")
    }

    @MainActor @Test func draggedURLTextBecomesWebLocationFile() async {
        let pasteboard = NSPasteboard.withUniqueName()
        let item = NSPasteboardItem()
        item.setString("https://example.com/text-drag", forType: .string)
        pasteboard.clearContents()
        #expect(pasteboard.writeObjects([item]))

        let (resolution, folder) = resolve(pasteboard)
        defer { try? FileManager.default.removeItem(at: folder) }
        guard case let .finished(urls) = resolution.state else {
            Issue.record("Expected URL text to resolve")
            return
        }
        #expect(urls.count == 1)
        #expect(urls[0].pathExtension == "webloc")
    }

    @MainActor @Test func emptyDropsFailInPlainWords() async {
        let pasteboard = NSPasteboard.withUniqueName()
        pasteboard.clearContents()
        let (resolution, folder) = resolve(pasteboard)
        defer { try? FileManager.default.removeItem(at: folder) }
        guard case let .failed(message) = resolution.state else {
            Issue.record("Expected an empty drop to fail")
            return
        }
        #expect(message.contains("file, image or link"))
    }
}

@Suite struct RingSupportTests {
    @MainActor @Test func resultsOfDraggedInImagesAreNotLeftInTheTemporaryFolder() {
        let dropped = DropResolution.newDropFolder().appendingPathComponent("Dragged image.png")
        #expect(Output.folder(for: dropped).lastPathComponent == "Downloads")
        let ordinary = FileManager.default.temporaryDirectory.appendingPathComponent("photo.png")
        #expect(Output.folder(for: ordinary).path == FileManager.default.temporaryDirectory.path)
    }

    @MainActor @Test func aFileAndALinkDroppedTogetherBothArrive() {
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        let file = NSPasteboardItem(), link = NSPasteboardItem()
        let source = FileManager.default.temporaryDirectory.appendingPathComponent("navring-drop-\(UUID().uuidString).jpg")
        try? Data("x".utf8).write(to: source)
        defer { try? FileManager.default.removeItem(at: source) }
        file.setString(source.absoluteString, forType: .fileURL)
        link.setString("https://example.com/page", forType: .URL)
        pasteboard.clearContents()
        #expect(pasteboard.writeObjects([file, link]))
        let folder = DropResolution.newDropFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let resolution = DropResolution(pasteboard: pasteboard, folder: folder) { _ in }
        guard case let .finished(urls) = resolution.state else { Issue.record("Expected both items"); return }
        #expect(urls.map(\.pathExtension) == ["jpg", "webloc"])
    }

    @MainActor @Test func shelvedDropsAreCopiedOutOfTheFolderThatIsCleared() throws {
        let drop = DropResolution.newDropFolder(), shelf = FileManager.default.temporaryDirectory.appendingPathComponent("navring-shelf-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: drop); try? FileManager.default.removeItem(at: shelf) }
        try FileManager.default.createDirectory(at: drop, withIntermediateDirectories: true)
        let image = drop.appendingPathComponent("Dragged image.png")
        try Data([1, 2, 3]).write(to: image)
        let store = try ShelfStore(folder: shelf)
        try store.add([image])
        try FileManager.default.removeItem(at: drop)
        let entry = try #require(store.load().first)
        #expect(try Data(contentsOf: entry.url) == Data([1, 2, 3]))
    }

    @Test func websiteIconsOnlyComeFromTheSiteItself() {
        let site = URL(string: "https://example.com:8443/favicon.ico")
        #expect(SameSiteRedirects.allows(URL(string: "https://example.com:8443/icons/a.ico"), from: site))
        for other in ["https://cdn.example.net/a.ico", "http://example.com:8443/a.ico", "https://example.com/a.ico"] {
            #expect(!SameSiteRedirects.allows(URL(string: other), from: site))
        }
    }

    @MainActor @Test func finderSelectionMayBeEmpty() {
        let list = NSAppleEventDescriptor.list()
        #expect(RingController.fileURLs(from: list).isEmpty)
        list.insert(NSAppleEventDescriptor(string: "/tmp/a b.png"), at: 1)
        list.insert(NSAppleEventDescriptor(string: "not a path"), at: 2)
        #expect(RingController.fileURLs(from: list).map(\.path) == ["/tmp/a b.png"])
    }

    @Test func shortcutsReceiveEveryFileAsInput() {
        let urls = ["/tmp/a.png", "/tmp/b c.png"].map { URL(fileURLWithPath: $0) }
        #expect(CustomSliceFactory.shortcutArguments(name: "Resize", urls: urls)
            == ["run", "Resize", "--input-path", "/tmp/a.png", "--input-path", "/tmp/b c.png"])
    }

    @Test func commandsWithMoreOutputThanAPipeHoldsStillFinish() async throws {
        let script = "head -c 300000 /dev/zero | tr '\\0' a; head -c 300000 /dev/zero | tr '\\0' b >&2"
        let result = try await ProcessCommandRunner().run("/bin/sh", ["-c", script])
        #expect(result.stdout.count == 300_000)
        #expect(result.stderr.count == 300_000)
    }
}

extension DropResolutionTests {
    @MainActor @Test func aDropWithAnItemThatCannotBeReadDoesNothing() {
        let file = NSPasteboardItem(), odd = NSPasteboardItem(), promise = NSPasteboardItem()
        file.setString(URL(fileURLWithPath: "/tmp/navring-drop-test.jpg").absoluteString, forType: .fileURL)
        odd.setString("x", forType: NSPasteboard.PasteboardType("io.github.navring.test-unknown"))
        promise.setString("nonsense", forType: NSPasteboard.PasteboardType(NSFilePromiseReceiver.readableDraggedTypes[0]))
        for items in [[file, odd], [file, promise]] {
            let copies = items.map { item in
                let copy = NSPasteboardItem()
                for type in item.types { copy.setData(item.data(forType: type) ?? Data(), forType: type) }
                return copy
            }
            let pasteboard = NSPasteboard.withUniqueName()
            pasteboard.clearContents()
            #expect(pasteboard.writeObjects(copies))
            guard case .failed = resolve(pasteboard).0.state else {
                Issue.record("Expected the whole drop to be refused")
                continue
            }
        }
    }

    @MainActor @Test func theRingIsChosenFromEveryDraggedItem() {
        let file = NSPasteboardItem(), link = NSPasteboardItem()
        file.setString(URL(fileURLWithPath: "/tmp/navring-drop-test.jpg").absoluteString, forType: .fileURL)
        link.setString("https://example.com/", forType: .URL)
        let pasteboard = NSPasteboard.withUniqueName()
        pasteboard.clearContents()
        #expect(pasteboard.writeObjects([file, link]))
        let announced = DropResolution.announcedURLs(from: pasteboard)
        #expect(announced.map(\.pathExtension) == ["jpg", "webloc"])
        #expect(RingKind.ring(for: announced) == .file)
    }
}

@Suite struct SingleSourceTests {
    @Test func toolsForOneFileAreNotOfferedForTwo() async {
        await MainActor.run {
            let two = [URL(fileURLWithPath: "/tmp/a.mov"), URL(fileURLWithPath: "/tmp/b.mov")]
            let all = MediaModule.items.flatMap { [$0] + $0.children }
            for id in ["video.trim", "video.split", "video.crop", "video.frames", "video.convert.gif", "audio.trim", "audio.split"] {
                let item = all.first { $0.id == id }
                #expect(item?.accepts(two) == false, "\(id)")
                #expect(item?.accepts([two[0]]) == true, "\(id)")
            }
            #expect(all.first { $0.id == "video.convert.mp4" }?.accepts(two) == true)
        }
    }
}
