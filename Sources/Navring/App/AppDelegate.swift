import AppKit

@MainActor final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.mainMenu = Self.editMenu()
        Registry.modules.forEach { $0.start() }
    }

    /// Never seen, because the app has no menu bar of its own. Without it Command-V, Command-A and the rest do nothing
    /// in text fields.
    static func editMenu() -> NSMenu {
        let edit = NSMenu(title: "Edit")
        for (title, action, key) in [("Undo", Selector(("undo:")), "z"), ("Redo", Selector(("redo:")), "Z"),
                                     ("Cut", #selector(NSText.cut(_:)), "x"), ("Copy", #selector(NSText.copy(_:)), "c"),
                                     ("Paste", #selector(NSText.paste(_:)), "v"), ("Select All", #selector(NSText.selectAll(_:)), "a")] {
            edit.addItem(withTitle: title, action: action, keyEquivalent: key)
        }
        let menu = NSMenu()
        menu.addItem(withTitle: "Edit", action: nil, keyEquivalent: "").submenu = edit
        return menu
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
