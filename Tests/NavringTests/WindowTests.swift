import AppKit
import SwiftUI
import Testing
@testable import Navring

@MainActor @Suite struct WindowTests {
    private func settledHeight(_ window: NSWindow) -> CGFloat {
        window.layoutIfNeeded()
        window.contentView?.layoutSubtreeIfNeeded()
        return window.contentLayoutRect.height
    }

    /// The first release opened this window more than three times too tall, with everything pushed off the screen.
    @Test(arguments: 0..<FirstRunView.pages) func theWelcomeWindowFitsItsText(page: Int) {
        let window = ToolWindow.make("Test", size: FirstRunView.size, resizable: false, FirstRunView(page: page, still: true, finish: {}))
        let height = settledHeight(window)
        #expect(height >= FirstRunView.size.height && height < FirstRunView.size.height + 40)
    }

    /// Quitting to allow something used to end the setup for good.
    @Test func theSetupComesBackUntilItsLastPage() throws {
        let suite = "\(NSTemporaryDirectory())navring-setup-test-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        for page in 0..<FirstRunView.pages - 1 {
            defaults.set(page, forKey: FirstRunView.pageKey)
            FirstRunController.closed(defaults)
            #expect(!defaults.bool(forKey: "ring.firstRunComplete") && defaults.integer(forKey: FirstRunView.pageKey) == page)
        }
        defaults.set(FirstRunView.pages - 1, forKey: FirstRunView.pageKey)
        FirstRunController.closed(defaults)
        #expect(defaults.bool(forKey: "ring.firstRunComplete"))
    }

    @Test func thePermissionCardStaysOnScreenNextToSettings() {
        let screen = CGRect(x: 0, y: 0, width: 1512, height: 944), size = CGSize(width: 488, height: 128)
        let settings = CGRect(x: 400, y: 300, width: 715, height: 600)
        let below = PermissionHelper.place(size: size, by: settings, in: screen)
        #expect(below.y + size.height - PermissionHelperView.margin <= settings.minY)
        // No room below, or partly off a side
        for settings in [CGRect(x: 400, y: 20, width: 715, height: 900), CGRect(x: 1300, y: 300, width: 715, height: 600), CGRect(x: -600, y: -80, width: 715, height: 600)] {
            let card = CGRect(origin: PermissionHelper.place(size: size, by: settings, in: screen), size: size).insetBy(dx: PermissionHelperView.margin, dy: PermissionHelperView.margin)
            #expect(screen.contains(card))
        }
    }

    /// Kept windows went on asking macOS about permissions until the app quit.
    @Test func closedSettingsAreReleasedAndOpenWhereTheyWere() async throws {
        weak var closed: NSWindow?
        var frame = NSRect.zero
        autoreleasepool {
            let window = SettingsWindowController.makeWindow()
            window.alphaValue = 0
            window.ignoresMouseEvents = true
            window.orderBack(nil)
            settle()
            window.setFrame(window.frame.insetBy(dx: 20, dy: 20), display: true)
            frame = window.frame
            window.close()
            closed = window
        }
        for _ in 0..<40 where closed != nil { try await Task.sleep(for: .milliseconds(50)) }
        #expect(closed == nil)
        let window = SettingsWindowController.makeWindow()
        defer { window.close() }
        #expect(window.frame == frame)
    }

    @Test func colourHandlesStayPutWhenAColourCannotDescribeThem() throws {
        var hsb = HSB(hue: 0.6, saturation: 0.8, brightness: 0.5)
        hsb.adopt(.white)
        #expect(hsb.hex == "#FFFFFF" && hsb.hue == 0.6)
        hsb.saturation = 0.8
        hsb.adopt(.black)
        #expect(hsb.hex == "#000000" && hsb.hue == 0.6 && hsb.saturation == 0.8)
        for hex in ["#FFB340", "#A9DDF7", "#7A5CFF", "#010203"] {
            hsb.adopt(try #require(HexColor.color(from: hex)))
            #expect(hsb.hex == hex)
        }
    }

    @Test func automationNeedsEveryAppAndSurvivesAnIdleSystemEvents() {
        let permissions = Permissions()
        let finder = "com.apple.finder", events = "com.apple.systemevents"
        permissions.record([finder: noErr, events: OSStatus(procNotFound)])
        #expect(!permissions.granted.contains(.automation))
        permissions.record([finder: noErr, events: noErr])
        #expect(permissions.granted.contains(.automation))
        permissions.record([finder: noErr, events: OSStatus(procNotFound)])
        #expect(permissions.granted.contains(.automation))
        permissions.record([finder: OSStatus(errAEEventNotPermitted)])
        #expect(!permissions.granted.contains(.automation))
    }

    @Test(arguments: [true, false]) func longTextDoesNotStretchAWindow(resizable: Bool) {
        let text = Text(String(repeating: "Some words that wrap. ", count: 12)).fixedSize(horizontal: false, vertical: true)
        let size = CGSize(width: 500, height: 300)
        let window = ToolWindow.make("Test", size: size, resizable: resizable, HStack { text; text; text })
        #expect(abs(settledHeight(window) - size.height) < 1)
        #expect(abs(window.frame.width - size.width) < 1)
    }

    @Test func aWindowKnowsWhenThereIsSomethingToLose() async throws {
        let regions = [RedactionRegion(rect: CGRect(x: 0, y: 0, width: 0.5, height: 0.5), kind: .manual, text: "Manual")]
        let image = try #require(DemoImage.make(width: 90, height: 60))
        let url = URL(fileURLWithPath: "/nowhere/demo.png")
        #expect(!open(AnyView(RedactToolView(url: url, initialImage: image, initialRegions: regions)), size: CGSize(width: 700, height: 500)).hasEdits)

        final class Work: ObservableObject { @Published var edited = false }
        struct Tool: View {
            @ObservedObject var work: Work
            var body: some View { Color.clear.asksBeforeDiscarding(work.edited) }
        }
        let work = Work()
        let window = open(AnyView(Tool(work: work)), size: CGSize(width: 300, height: 200))
        defer { window.close() }
        settle()
        #expect(!window.hasEdits && window.mayClose())
        work.edited = true
        settle()
        #expect(window.hasEdits)
        UserDefaults.standard.set(false, forKey: DiscardPrompt.settingKey)
        defer { UserDefaults.standard.removeObject(forKey: DiscardPrompt.settingKey) }
        #expect(window.mayClose())
    }

    /// An invisible window that is laid out like one on screen.
    private func open(_ view: AnyView, size: CGSize) -> EscapableWindow {
        let window = ToolWindow.make("Test", size: size, resizable: true, view)
        window.alphaValue = 0
        window.ignoresMouseEvents = true
        window.orderBack(nil)
        return window
    }

    private func settle(_ seconds: Double = 0.06) { RunLoop.main.run(until: Date().addingTimeInterval(seconds)) }

    /// Frames of an upright video used to stretch the strip and push its handles out of it.
    @Test func theTimelineLooksTheSameForUprightVideos() throws {
        func picture(frame: CGSize) throws -> Data {
            let image = NSImage(size: frame, flipped: false) { NSColor.gray.setFill(); $0.fill(); return true }
            let model = MediaTimelineModel(url: nil, kind: .filmstrip, thumbnails: Array(repeating: image, count: 10))
            let window = open(AnyView(MediaTimelineView(model: model)), size: CGSize(width: 700, height: 400))
            defer { window.close() }
            settle()
            let view = try #require(window.contentView)
            let strip = CGRect(x: 0, y: view.isFlipped ? view.bounds.height - 150 : 0, width: view.bounds.width, height: 150)
            let bitmap = try #require(view.bitmapImageRepForCachingDisplay(in: strip))
            view.cacheDisplay(in: strip, to: bitmap)
            return try #require(bitmap.representation(using: .png, properties: [:]))
        }
        #expect(try picture(frame: CGSize(width: 90, height: 160)) == picture(frame: CGSize(width: 160, height: 90)))
    }

    /// Rows that didn't wrap used to push the buttons out of these windows.
    @Test(arguments: ["media-", "images-", "pdf-", "files-"]) func everyToolFitsItsWindowEvenAtItsNarrowest(module: String) {
        let skipped = ["files-float", "files-settings", "pdf-password", "pdf-unlock", "pdf-openlocked"] // panels and fixed windows
        let tools = Registry.modules.flatMap { $0.snapshots }.filter { $0.name.hasPrefix(module) }
        #expect(!tools.isEmpty)
        for tool in tools where !skipped.contains(where: tool.name.hasPrefix) {
            let window = ToolWindow.make("Test", size: tool.size, resizable: true, tool.view())
            settle()
            for width in [tool.size.width, tool.size.width * 0.7] {
                // As small as a person could drag it
                window.setContentSize(CGSize(width: width, height: window.contentMinSize.height))
                settle()
                #expect(window.need > 0 && window.contentLayoutRect.height >= window.need - 1, "\(tool.name) needs \(window.need) of \(window.contentLayoutRect.height) at \(width)")
                let wanted = NSHostingController(rootView: tool.view()).sizeThatFits(in: CGSize(width: width, height: 2000)).width
                #expect(wanted <= width + 1, "\(tool.name) wants \(wanted) of \(width)")
            }
            window.close()
        }
    }

    private final class Rows: ObservableObject { @Published var more = false }
    private struct RowsView: View {
        @ObservedObject var rows: Rows
        var body: some View {
            ToolLayout { Color.clear } controls: {
                if rows.more { Color.clear.frame(height: 200) }
            } actions: { Button("Save") {} }
        }
    }

    @Test func aWindowMakesRoomForANewRowAndGivesItBack() async throws {
        let rows = Rows()
        let window = open(AnyView(RowsView(rows: rows)), size: CGSize(width: 500, height: 300))
        defer { window.close() }
        try await Task.sleep(for: .seconds(0.1))
        let start = window.frame
        rows.more = true
        try await Task.sleep(for: .seconds(0.6))
        #expect(window.frame.height > start.height + 50 && window.contentLayoutRect.height >= window.need - 1)
        #expect(window.contentMinSize.height >= window.need)
        rows.more = false
        try await Task.sleep(for: .seconds(0.6))
        #expect(abs(window.frame.height - start.height) < 1)
    }
}

extension WindowTests {
    @Test func quittingWhileHiddenStillFindsUnsavedEdits() {
        let window = ToolWindow.make("Test", size: CGSize(width: 300, height: 200), resizable: true, Color.clear)
        window.checkEdits = { true }
        #expect(AppDelegate.unsaved(in: [window], isHidden: false) == nil)
        #expect(AppDelegate.unsaved(in: [window], isHidden: true) === window)
    }

    /// The window used to close first, so a save that failed took the edits with it.
    @Test func aWindowStaysUntilItsSaveWorks() throws {
        let window = open(AnyView(Color.clear.asksBeforeDiscarding(true)), size: CGSize(width: 300, height: 200))
        defer { window.close() }
        settle()
        window.beginSaving()
        #expect(window.isVisible && AppDelegate.unsaved(in: [window], isHidden: false) === window)
        window.endSaving(saved: false)
        #expect(window.isVisible && window.hasEdits && !window.saving.isOn)

        // Closing early only puts it out of the way, without asking about edits
        window.beginSaving()
        #expect(!window.mayClose() && !window.isVisible && window.attachedSheet == nil)
        #expect(AppDelegate.unsaved(in: [window], isHidden: false) === window)
        window.orderBack(nil)
        window.endSaving(saved: true)
        #expect(!window.isVisible && !window.saving.isOn)
        // A window that was thrown away does not come back
        window.endSaving(saved: false)
        #expect(!window.isVisible)
    }

    @Test func nothingCanBeChangedWhileSaving() throws {
        final class Clicks: NSView {
            var count = 0
            override var acceptsFirstResponder: Bool { true }
            override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
            override func mouseDown(with event: NSEvent) { count += 1 }
            override func keyDown(with event: NSEvent) { count += 1 }
        }
        let window = open(AnyView(Color.clear), size: CGSize(width: 300, height: 200))
        defer { window.close() }
        let view = Clicks(frame: CGRect(x: 0, y: 0, width: 300, height: 200))
        window.contentView = view
        func click() throws {
            window.sendEvent(try #require(NSEvent.mouseEvent(with: .leftMouseDown, location: CGPoint(x: 50, y: 50), modifierFlags: [], timestamp: 0,
                                                             windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)))
            window.sendEvent(try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber,
                                                           context: nil, characters: "a", charactersIgnoringModifiers: "a", isARepeat: false, keyCode: 0)))
        }
        window.makeFirstResponder(view)
        try click()
        #expect(view.count == 2)
        window.beginSaving()
        try click()
        #expect(view.count == 2)
        window.endSaving(saved: false)
        window.makeFirstResponder(view)
        try click()
        #expect(view.count == 4)
    }
}
