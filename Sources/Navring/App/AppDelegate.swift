import AppKit

@MainActor final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.mainMenu = mainMenu()
        Registry.modules.forEach { $0.start() }
    }

    /// Command-Q leaves the app running, so opening it again has to bring an unfinished setup back.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        FirstRunController.showIfNeeded()
        return true
    }

    /// Shown while a window is open. It also makes Command-V, Command-A and the rest work in text fields.
    private func mainMenu() -> NSMenu {
        let app = NSMenu(title: "Navring")
        app.addItem(withTitle: "About Navring", action: #selector(openCredits), keyEquivalent: "").target = self
        app.addItem(withTitle: "Settings…", action: #selector(openSettings), keyEquivalent: ",").target = self
        app.addItem(.separator())
        app.addItem(withTitle: "Hide Navring", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        app.addItem(.separator())
        // Command-Q only closes the window: the ring has to keep running.
        app.addItem(withTitle: "Close Window", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "q")
        app.addItem(withTitle: "Quit Navring Completely", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "")

        let edit = NSMenu(title: "Edit")
        for (title, action, key) in [("Undo", Selector(("undo:")), "z"), ("Redo", Selector(("redo:")), "Z"),
                                     ("Cut", #selector(NSText.cut(_:)), "x"), ("Copy", #selector(NSText.copy(_:)), "c"),
                                     ("Paste", #selector(NSText.paste(_:)), "v"), ("Select All", #selector(NSText.selectAll(_:)), "a")] {
            edit.addItem(withTitle: title, action: action, keyEquivalent: key)
        }
        let window = NSMenu(title: "Window")
        window.addItem(withTitle: "Close", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        window.addItem(withTitle: "Minimize", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        window.addItem(withTitle: "Zoom", action: #selector(NSWindow.performZoom(_:)), keyEquivalent: "")
        NSApp.windowsMenu = window

        let menu = NSMenu()
        for submenu in [app, edit, window] { menu.addItem(withTitle: submenu.title, action: nil, keyEquivalent: "").submenu = submenu }
        return menu
    }

    @objc private func openCredits() { SettingsWindowController.open(pane: AppModule.creditsPane) }
    @objc private func openSettings() { SettingsWindowController.open() }

    /// No window counts as visible while the app is hidden. One that is still saving counts too: quitting would stop it.
    static func unsaved(in windows: [NSWindow], isHidden: Bool) -> EscapableWindow? {
        windows.lazy.compactMap { $0 as? EscapableWindow }.first { $0.saving.isOn || ($0.isVisible || $0.isMiniaturized || isHidden) && $0.hasEdits }
    }

    /// Quitting waits up to ten seconds until sleep is allowed again. It is called off when sleep is only just being
    /// turned off: that command would finish after the app is gone.
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        if let edited = Self.unsaved(in: sender.windows, isHidden: sender.isHidden) {
            edited.present()
            edited.askToDiscard { edited.close(); sender.terminate(nil) } // asks again for the next one
            return .terminateCancel
        }
        let awake = AwakeController.shared
        guard awake.needsStopBeforeQuit else { return .terminateNow }
        Task {
            let canQuit = await awake.stopBeforeQuit()
            if !canQuit {
                UpdateChecker.shared.isRestarting = false
                Jobs.fail("Navring is still turning Keep Awake off. Quit again in a moment.")
            }
            sender.reply(toApplicationShouldTerminate: canQuit)
        }
        return .terminateLater
    }

    func applicationWillTerminate(_ notification: Notification) {
        Registry.modules.forEach { $0.stop() }
    }
}
