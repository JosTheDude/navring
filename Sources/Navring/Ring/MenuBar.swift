import AppKit

@MainActor final class MenuBarController: NSObject, NSMenuDelegate {
    static let shared = MenuBarController()

    private var statusItem: NSStatusItem?
    private var started = false

    func start() {
        guard !started else { return }
        started = true
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = menuImage()
        item.button?.image?.isTemplate = true
        item.button?.toolTip = "Navring"
        item.button?.setAccessibilityLabel("Navring")
        let menu = NSMenu()
        menu.autoenablesItems = false
        menu.delegate = self
        item.menu = menu
        statusItem = item
        RecentResultsStore.shared.start()
        rebuild(menu)
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        rebuild(menu)
    }

    private func rebuild(_ menu: NSMenu) {
        menu.removeAllItems()
        let openItem = NSMenuItem(title: "Open Starter ring", action: #selector(openStarter), keyEquivalent: "o")
        openItem.target = self
        openItem.isEnabled = !RingSettings.shared.isPaused
        menu.addItem(openItem)
        add(menu, title: "Settings…", action: #selector(openSettings), key: ",")
        if RingSettings.shared.isPaused {
            add(menu, title: "Resume rings", action: #selector(togglePause), key: "")
        } else {
            add(menu, title: "Pause for an hour", action: #selector(togglePause), key: "")
        }
        if FocusManager.shared.isActive { add(menu, title: "Turn off Focus", action: #selector(stopFocus), key: "") }
        if AwakeController.shared.isActive {
            add(menu, title: "Turn off Keep Awake", action: #selector(stopAwake), key: "")
        } else if AwakeController.shared.sleepStillDisabled {
            add(menu, title: "Let the Mac sleep again", action: #selector(stopAwake), key: "")
        }
        if !ToastCenter.shared.toasts.isEmpty { add(menu, title: "Use job cards with the keyboard", action: #selector(focusCards), key: "") }
        if FloatController.shared.hasFiles { add(menu, title: "Use floating files with the keyboard", action: #selector(focusFloat), key: "") }
        menu.addItem(.separator())

        let results = RecentResultsStore.shared.results
        if results.isEmpty {
            let empty = NSMenuItem(title: "No recent results", action: nil, keyEquivalent: "")
            empty.isEnabled = false
            menu.addItem(empty)
        } else {
            let header = NSMenuItem(title: "Recent results", action: nil, keyEquivalent: "")
            header.isEnabled = false
            menu.addItem(header)
            for result in results.suffix(5).reversed() {
                let title = result.urls.count == 1 ? result.urls[0].lastPathComponent : "\(result.urls.count) results"
                let item = NSMenuItem(title: title, action: #selector(showResult(_:)), keyEquivalent: "")
                item.target = self
                item.representedObject = result.urls
                item.toolTip = result.title
                menu.addItem(item)
            }
        }

        menu.addItem(.separator())
        add(menu, title: "About Navring", action: #selector(about), key: "")
        add(menu, title: "Quit Navring", action: #selector(quit), key: "q")
    }

    private func add(_ menu: NSMenu, title: String, action: Selector, key: String) {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.target = self
        menu.addItem(item)
    }

    @objc private func openStarter() {
        RingController.shared.openStarterRingAtMouse()
    }

    @objc private func openSettings() {
        SettingsWindowController.open()
    }

    @objc private func togglePause() {
        if RingSettings.shared.isPaused {
            RingSettings.shared.resume()
        } else {
            RingSettings.shared.pauseForOneHour()
        }
    }

    @objc private func focusCards() {
        ToastCenter.shared.takeKeyboard()
    }

    @objc private func focusFloat() {
        FloatController.shared.takeKeyboard()
    }

    @objc private func stopFocus() {
        FocusManager.shared.stop()
    }

    @objc private func stopAwake() {
        Task { await AwakeController.shared.stop() }
    }

    @objc private func showResult(_ sender: NSMenuItem) {
        guard let urls = sender.representedObject as? [URL] else { return }
        NSWorkspace.shared.activateFileViewerSelecting(urls)
    }

    @objc private func about() {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = "Navring"
        alert.informativeText = "A free, open source radial menu for file tools on the Mac."
        alert.addButton(withTitle: "Close")
        alert.runModal()
    }

    @objc private func quit() {
        NSApp.terminate(nil)
    }

    private func menuImage() -> NSImage? {
        let image = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { rect in
            guard !rect.isEmpty else { return false }
            NSColor.black.setStroke()
            let outer = NSBezierPath(ovalIn: rect.insetBy(dx: 2.2, dy: 2.2))
            outer.lineWidth = 1.7
            outer.stroke()
            let inner = NSBezierPath(ovalIn: rect.insetBy(dx: 7, dy: 7))
            inner.lineWidth = 1.5
            inner.stroke()
            for index in 0..<6 {
                let angle = CGFloat(index) / 6 * 2 * .pi
                let centre = CGPoint(x: rect.midX + sin(angle) * 6.0, y: rect.midY + cos(angle) * 6.0)
                NSBezierPath(ovalIn: CGRect(x: centre.x - 0.9, y: centre.y - 0.9, width: 1.8, height: 1.8)).fill()
            }
            return true
        }
        return image
    }
}
