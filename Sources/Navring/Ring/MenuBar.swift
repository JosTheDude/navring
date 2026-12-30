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

    /// Every item has an icon: with only some, macOS indents the rest unevenly.
    func rebuild(_ menu: NSMenu) {
        menu.removeAllItems()
        let paused = RingSettings.shared.isPaused
        add(menu, "Open Quick Ring", "circle.hexagongrid", #selector(openStarter), key: "o").isEnabled = !paused
        menu.addItem(.separator())
        add(menu, paused ? "Resume Rings" : "Pause Rings for an Hour", paused ? "play.circle" : "pause.circle", #selector(togglePause))
        add(menu, "Settings…", "gearshape", #selector(openSettings), key: ",")

        var running: [(String, String, Selector)] = []
        let updates = UpdateChecker.shared
        if let version = updates.available, !updates.isInstalling {
            running.append((updates.installed == version ? "Restart to Use Navring \(version)" : "Update to Navring \(version)", "arrow.down.circle", #selector(update)))
        }
        if FocusManager.shared.isActive { running.append(("Turn Off Focus", "eye.slash", #selector(stopFocus))) }
        if AwakeController.shared.isActive {
            running.append(("Turn Off Keep Awake", "cup.and.saucer", #selector(stopAwake)))
        } else if AwakeController.shared.sleepStillDisabled {
            running.append(("Let the Mac Sleep Again", "moon.zzz", #selector(stopAwake)))
        }
        if !ToastCenter.shared.toasts.isEmpty { running.append(("Use Job Cards with the Keyboard", "rectangle.stack", #selector(focusCards))) }
        if FloatController.shared.hasFiles { running.append(("Use Floating Files with the Keyboard", "square.stack.3d.up", #selector(focusFloat))) }
        if !running.isEmpty {
            menu.addItem(.separator())
            for (title, symbol, action) in running { add(menu, title, symbol, action) }
        }

        addRecentResults(to: menu)

        menu.addItem(.separator())
        add(menu, "About Navring", "info.circle", #selector(about))
        add(menu, "Quit Navring", "power", #selector(quit), key: "q")

        menu.addItem(.separator())
        menu.addItem(credit())
    }

    /// Small, grey and centred. It has its own view, so it never highlights.
    private func credit() -> NSMenuItem {
        let label = NSTextField(labelWithString: "Made by barnav.pizza")
        label.font = .systemFont(ofSize: 10.5)
        label.textColor = .tertiaryLabelColor
        let icon = NSImageView(image: PizzaSlice.templateImage(size: CGSize(width: 11, height: 12)))
        icon.contentTintColor = .tertiaryLabelColor
        icon.setAccessibilityElement(false)
        let line = NSStackView(views: [icon, label])
        line.spacing = 5
        line.translatesAutoresizingMaskIntoConstraints = false
        let view = NSView(frame: NSRect(x: 0, y: 0, width: 200, height: 22))
        view.autoresizingMask = .width
        view.addSubview(line)
        NSLayoutConstraint.activate([
            line.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            line.centerYAnchor.constraint(equalTo: view.centerYAnchor),
        ])
        let item = NSMenuItem()
        item.title = label.stringValue
        item.isEnabled = false
        item.view = view
        return item
    }

    private func addRecentResults(to menu: NSMenu) {
        let results = RecentResultsStore.shared.results
        guard !results.isEmpty else { return }
        menu.addItem(.separator())
        let parent = add(menu, "Recent Results", "clock", nil)
        let submenu = NSMenu()
        for result in results.suffix(5).reversed() {
            let title = result.urls.count == 1 ? result.urls[0].lastPathComponent : "\(result.urls.count) results"
            let item = add(submenu, title, "doc", #selector(showResult(_:)))
            item.representedObject = result.urls
            item.toolTip = result.title
        }
        parent.submenu = submenu
    }

    @discardableResult
    private func add(_ menu: NSMenu, _ title: String, _ symbol: String, _ action: Selector?, key: String = "") -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.target = self
        item.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
        menu.addItem(item)
        return item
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
        SettingsWindowController.open(pane: AppModule.creditsPane)
    }

    @objc private func update() {
        UpdateChecker.shared.update()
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
