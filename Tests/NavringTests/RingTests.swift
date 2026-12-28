import AppKit
import CoreGraphics
import Foundation
import Testing
@testable import Navring

@Suite struct RingGeometryTests {
    private let centre = CGPoint(x: 200, y: 200)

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
    private let optionCommand = ModifierState(option: true, command: true)

    @Test func dragStartsOnlyWhenPasteboardChangesAndOptionOpensRing() {
        var machine = RingGestureMachine(holdDelay: 0.5)
        #expect(machine.handle(.mouseDown(at: 0)).isEmpty)
        #expect(machine.handle(.mouseDragged(at: 0.1, point: CGPoint(x: 1, y: 1), pasteboardChanged: false)).isEmpty)
        #expect(machine.handle(.mouseDragged(at: 0.2, point: CGPoint(x: 2, y: 2), pasteboardChanged: true)).isEmpty)
        let effects = machine.handle(.modifiers(ModifierState(option: true), at: 0.3))
        #expect(effects == [.openDragRing(.zero)])
    }

    @Test func dragAlreadyInProgressOpensOnNextDraggedEventWhenOptionWasDown() {
        var machine = RingGestureMachine()
        _ = machine.handle(.mouseDown(at: 0))
        _ = machine.handle(.modifiers(ModifierState(option: true), at: 0.1))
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
        #expect(machine.handle(.modifiers(ModifierState(), at: 0.3)) == [.cancelStarter])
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
        #expect(machine.handle(.modifiers(ModifierState(option: true), at: 0.3)) == [.finishStarter])
    }

    @Test func extraModifierPreventsStarterGesture() {
        var machine = RingGestureMachine(holdDelay: 0.2)
        _ = machine.handle(.modifiers(ModifierState(option: true, command: true, shift: true), at: 0))
        #expect(machine.handle(.tick(1)).isEmpty)
    }

    @Test func extraModifierAfterOpenCancelsInsteadOfFinishing() {
        var machine = RingGestureMachine(holdDelay: 0.2)
        _ = machine.handle(.modifiers(optionCommand, at: 0))
        #expect(machine.handle(.tick(0.2)) == [.openStarter])
        #expect(machine.handle(.modifiers(ModifierState(option: true, command: true, shift: true), at: 0.3)) == [.cancelRing])
    }

    @Test func escapeCancelsAnOpenRing() {
        var machine = RingGestureMachine()
        #expect(machine.handle(.escape) == [.cancelRing])
    }

    @Test func escapeSuppressesDragRingUntilOptionIsPressedAgain() {
        var machine = RingGestureMachine()
        _ = machine.handle(.mouseDown(at: 0))
        _ = machine.handle(.mouseDragged(at: 0.1, point: .zero, pasteboardChanged: true))
        #expect(machine.handle(.modifiers(ModifierState(option: true), at: 0.2)) == [.openDragRing(.zero)])
        #expect(machine.handle(.escape) == [.cancelRing])
        machine.ringClosed()
        #expect(machine.handle(.tick(0.3)).isEmpty)
        _ = machine.handle(.modifiers(ModifierState(), at: 0.4))
        #expect(machine.handle(.modifiers(ModifierState(option: true), at: 0.5)) == [.openDragRing(.zero)])
    }

    @Test func clickingAnOpenStarterRingIsAllowedButAnotherKeyCancels() {
        var machine = RingGestureMachine(holdDelay: 0.2)
        _ = machine.handle(.modifiers(optionCommand, at: 0))
        #expect(machine.handle(.tick(0.2)) == [.openStarter])
        #expect(machine.handle(.mouseDown(at: 0.3)).isEmpty)
        #expect(machine.handle(.otherKeyDown) == [.cancelRing])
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
        let source = URL(fileURLWithPath: "/tmp/navring-drop-test.jpg")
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
