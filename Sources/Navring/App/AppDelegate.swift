import AppKit

@MainActor final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        Registry.modules.forEach { $0.start() }
    }

    func applicationWillTerminate(_ notification: Notification) {
        Registry.modules.forEach { $0.stop() }
    }
}
