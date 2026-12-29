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
    @Test func theWelcomeWindowFitsItsText() {
        let height = settledHeight(FirstRunController.makeWindow())
        #expect(height >= FirstRunView.size.height && height < FirstRunView.size.height + 40)
    }

    @Test(arguments: [true, false]) func longTextDoesNotStretchAWindow(resizable: Bool) {
        let text = Text(String(repeating: "Some words that wrap. ", count: 12)).fixedSize(horizontal: false, vertical: true)
        let size = CGSize(width: 500, height: 300)
        let window = ToolWindow.make("Test", size: size, resizable: resizable, HStack { text; text; text })
        #expect(abs(settledHeight(window) - size.height) < 1)
        #expect(abs(window.frame.width - size.width) < 1)
    }
}
