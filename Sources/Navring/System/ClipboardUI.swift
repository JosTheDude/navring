import AppKit
import Carbon.HIToolbox
import SwiftUI

@MainActor final class ClipboardCenter {
    static let shared = ClipboardCenter()

    let store: ClipboardStore
    private var history: ClipboardPanel?
    private var hotKey: HotKey?
    private var pasteTarget: NSRunningApplication?
    private var appSwitchObserver: NSObjectProtocol?

    private init() {
        let folder = AwakeController.defaultSupportFolder().appendingPathComponent("Clipboard", isDirectory: true)
        store = ClipboardStore(folder: folder, pasteboard: .general)
    }

    var isRecording: Bool {
        store.isMonitoring && !store.isPaused
    }

    /// Pausing was once a second switch next to this one. Whoever had paused stays off.
    static func recordingIsOn(_ defaults: UserDefaults = .standard) -> Bool {
        if defaults.bool(forKey: "system.clipboard.paused") {
            defaults.set(false, forKey: "system.clipboard.enabled")
            defaults.removeObject(forKey: "system.clipboard.paused")
        }
        return defaults.object(forKey: "system.clipboard.enabled") as? Bool ?? true
    }

    func start() {
        applySettings()
        // Reads at every app switch, so a copy is always checked against the app it came from.
        appSwitchObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { [weak self] note in
            let app = (note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?.bundleIdentifier
            MainActor.assumeIsolated {
                guard let self, self.store.isMonitoring else { return }
                self.store.noteActivated(app)
                // After any other activation that is already waiting: the copy may have come from that app.
                Task { self.store.captureNow() }
            }
        }
        applyHotKey()
        if let problem = store.loadProblem { Jobs.warn("Clipboard history was damaged", detail: problem) }
    }

    func stop() {
        store.stopMonitoring()
        hotKey?.release()
        hotKey = nil
        if let appSwitchObserver { NSWorkspace.shared.notificationCenter.removeObserver(appSwitchObserver) }
        appSwitchObserver = nil
    }

    func applySettings() {
        let defaults = UserDefaults.standard
        store.isPaused = !Self.recordingIsOn(defaults)
        let retention = max(1, defaults.object(forKey: "system.clipboard.retentionDays") as? Int ?? 30)
        let count = max(20, defaults.object(forKey: "system.clipboard.maxEntries") as? Int ?? 200)
        store.limits = ClipboardLimits(maxEntries: count, maxAge: TimeInterval(retention) * 24 * 60 * 60, maxImageBytes: 50 * 1024 * 1024)
        let excluded = (defaults.string(forKey: "system.clipboard.excludedBundleIDs") ?? "")
            .split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces).lowercased() }.filter { !$0.isEmpty }
        store.excludedBundleIDs = Set(excluded)
        // Also while off, when it reads nothing but still removes items that are too old.
        store.startMonitoring()
    }

    /// Control-Command-V, unless it is turned off in settings.
    func applyHotKey() {
        hotKey?.release()
        hotKey = nil
        guard UserDefaults.standard.object(forKey: "system.clipboard.hotKey") as? Bool ?? true else { return }
        hotKey = HotKey(keyCode: kVK_ANSI_V, modifiers: controlKey | cmdKey) { [weak self] in
            guard let self else { return }
            if let history = self.history { history.close() } else { self.openHistory() }
        }
    }

    /// Opens where the ring was, or in the middle of the screen when there was no ring.
    func openHistory(frontApp: NSRunningApplication? = nil, at point: CGPoint? = nil) {
        if let history {
            history.focus()
            return
        }
        pasteTarget = frontApp ?? NSWorkspace.shared.frontmostApplication
        let target = pasteTarget == NSRunningApplication.current ? nil : pasteTarget?.localizedName
        let panel = ClipboardPanel(browser: ClipboardBrowser(store: store, targetName: target), at: point)
        panel.onClose = { [weak self, weak panel] in
            if self?.history === panel { self?.history = nil }
        }
        history = panel
        panel.focus()
    }

    func setPaused(_ paused: Bool) {
        UserDefaults.standard.set(!paused, forKey: "system.clipboard.enabled")
        applySettings()
    }

    func paste(_ entry: ClipboardEntry) {
        returnToPasteTarget { targetIsFront in
            let trusted = targetIsFront && ClipboardPastePoster.accessibilityTrusted()
            switch self.store.paste(entry, accessibilityTrusted: trusted, postPaste: self.postToTarget) {
            case .pasted: Jobs.note("Pasted")
            case .copiedOnly: Jobs.note("Copied. Press Command-V")
            case .unavailable: Jobs.fail("That clipboard item could not be copied.")
            }
        }
    }

    func pasteNextInQueue() {
        returnToPasteTarget { targetIsFront in
            let trusted = targetIsFront && ClipboardPastePoster.accessibilityTrusted()
            let outcome = self.store.pasteNext(accessibilityTrusted: trusted, postPaste: self.postToTarget)
            let left = self.store.queuedIDs.count
            let detail = left == 0 ? "That was the last item in the queue" : "\(left) left in the queue"
            switch outcome {
            case .pasted: Jobs.note("Pasted", detail: detail)
            case .copiedOnly: Jobs.note("Copied. Press Command-V", detail: detail)
            case .unavailable: Jobs.fail("That clipboard item could not be copied.")
            case nil: Jobs.warn("Paste queue is empty")
            }
        }
    }

    /// Reading a large picture takes time, and the person may have switched apps meanwhile.
    private func postToTarget() -> Bool {
        guard let pasteTarget, !pasteTarget.isTerminated,
              NSWorkspace.shared.frontmostApplication?.processIdentifier == pasteTarget.processIdentifier else { return false }
        return ClipboardPastePoster.postCommandV()
    }

    /// Command-V must reach the app that was in front before the ring. When that app has quit or does not come forward,
    /// the item is only copied: what is on the clipboard may be private.
    private func returnToPasteTarget(_ action: @escaping @MainActor (_ targetIsFront: Bool) -> Void) {
        history?.close()
        guard let pasteTarget, !pasteTarget.isTerminated, pasteTarget != NSRunningApplication.current else {
            action(false)
            return
        }
        pasteTarget.activate()
        Task { @MainActor in
            var isFront = false
            for _ in 0..<5 {
                try? await Task.sleep(for: .milliseconds(150))
                isFront = NSWorkspace.shared.frontmostApplication?.processIdentifier == pasteTarget.processIdentifier
                if isFront { break }
            }
            action(isFront)
        }
    }
}

struct ClipboardSettingsView: View {
    let store: ClipboardStore
    let applySettings: () -> Void

    @AppStorage("system.clipboard.enabled") private var enabled = true
    @AppStorage("system.clipboard.hotKey") private var hotKey = true
    @AppStorage("system.clipboard.retentionDays") private var retentionDays = 30
    @AppStorage("system.clipboard.maxEntries") private var maxEntries = 200
    @AppStorage("system.clipboard.excludedBundleIDs") private var excludedBundleIDs = ""

    init(store: ClipboardStore, applySettings: @escaping () -> Void) {
        self.store = store
        self.applySettings = applySettings
    }

    var body: some View {
        Form {
            Section("Clipboard history") {
                Toggle("Record clipboard history", isOn: $enabled)
                Toggle("Open with ⌃⌘V from any app", isOn: $hotKey)
                    .onChange(of: hotKey) { ClipboardCenter.shared.applyHotKey() }
                Stepper("Keep up to \(maxEntries) items", value: $maxEntries, in: 20...1000, step: 20)
                Stepper("Keep items for \(retentionDays) days", value: $retentionDays, in: 1...365)
                Text("Starred items are never removed automatically.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Excluded apps") {
                TextEditor(text: $excludedBundleIDs)
                    .frame(minHeight: 72)
                    .font(.system(.body, design: .monospaced))
                    .accessibilityLabel("Excluded bundle identifiers")
                Text("One bundle identifier per line, for example com.example.passwordmanager.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Stored items") {
                HStack {
                    DoneButton("Clear unstarred", done: "Cleared") { store.clear(includeStarred: false) }
                    DoneButton("Clear all", done: "Cleared") { store.clear(includeStarred: true) }
                }
                Text("History is stored in Application Support, where only your account can read it. It is not encrypted. Time Machine leaves it out, but other backup apps may not. Images are capped at 50 MB in total.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .onAppear(perform: apply)
        .onChange(of: enabled) { _, _ in apply() }
        .onChange(of: retentionDays) { _, _ in apply() }
        .onChange(of: maxEntries) { _, _ in apply() }
        .onChange(of: excludedBundleIDs) { _, _ in apply() }
    }

    private func apply() {
        applySettings()
    }
}
