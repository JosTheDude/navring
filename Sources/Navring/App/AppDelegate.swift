import AppKit

@MainActor final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        Registry.modules.forEach { $0.start() }
    }

    /// Quitting waits up to ten seconds until sleep is allowed again. It is called off when sleep is only just being
    /// turned off: that command would finish after the app is gone.
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        let awake = AwakeController.shared
        guard awake.needsStopBeforeQuit else { return .terminateNow }
        Task {
            let canQuit = await awake.stopBeforeQuit()
            if !canQuit { Jobs.fail("Navring is still turning Keep Awake off. Quit again in a moment.") }
            sender.reply(toApplicationShouldTerminate: canQuit)
        }
        return .terminateLater
    }

    func applicationWillTerminate(_ notification: Notification) {
        Registry.modules.forEach { $0.stop() }
    }
}
