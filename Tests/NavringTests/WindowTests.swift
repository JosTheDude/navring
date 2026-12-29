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
    @Test(arguments: [0, 1]) func theWelcomeWindowFitsItsText(page: Int) {
        let window = ToolWindow.make("Test", size: FirstRunView.size, resizable: false, FirstRunView(page: page, finish: {}))
        let height = settledHeight(window)
        #expect(height >= FirstRunView.size.height && height < FirstRunView.size.height + 40)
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
}
