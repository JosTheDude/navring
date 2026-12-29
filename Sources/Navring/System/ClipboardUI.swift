import AppKit
import SwiftUI

@MainActor final class ClipboardCenter {
    static let shared = ClipboardCenter()

    let store: ClipboardStore
    private weak var historyWindow: NSWindow?
    private var pasteTarget: NSRunningApplication?
    private var appSwitchObserver: NSObjectProtocol?

    private init() {
        let folder = AwakeController.defaultSupportFolder().appendingPathComponent("Clipboard", isDirectory: true)
        store = ClipboardStore(folder: folder, pasteboard: .general)
    }

    var isRecording: Bool {
        store.isMonitoring && !store.isPaused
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
        if let problem = store.loadProblem { Jobs.note("Clipboard history was damaged", detail: problem) }
    }

    func stop() {
        store.stopMonitoring()
        if let appSwitchObserver { NSWorkspace.shared.notificationCenter.removeObserver(appSwitchObserver) }
        appSwitchObserver = nil
    }

    func applySettings() {
        let defaults = UserDefaults.standard
        let enabled = defaults.object(forKey: "system.clipboard.enabled") as? Bool ?? true
        store.isPaused = defaults.bool(forKey: "system.clipboard.paused")
        let retention = max(1, defaults.object(forKey: "system.clipboard.retentionDays") as? Int ?? 30)
        let count = max(20, defaults.object(forKey: "system.clipboard.maxEntries") as? Int ?? 200)
        store.limits = ClipboardLimits(maxEntries: count, maxAge: TimeInterval(retention) * 24 * 60 * 60, maxImageBytes: 50 * 1024 * 1024)
        let excluded = (defaults.string(forKey: "system.clipboard.excludedBundleIDs") ?? "")
            .split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces).lowercased() }.filter { !$0.isEmpty }
        store.excludedBundleIDs = Set(excluded)
        enabled ? store.startMonitoring() : store.stopMonitoring()
    }

    func openHistory(frontApp: NSRunningApplication? = nil) {
        pasteTarget = frontApp ?? NSWorkspace.shared.frontmostApplication
        if let historyWindow {
            NSApp.activate(ignoringOtherApps: true)
            historyWindow.makeKeyAndOrderFront(nil)
            return
        }
        historyWindow = ToolWindow.show("Clipboard", size: CGSize(width: 560, height: 520)) {
            ClipboardHistoryView(store: store)
        }
    }

    func setPaused(_ paused: Bool) {
        UserDefaults.standard.set(paused, forKey: "system.clipboard.paused")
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
            case nil: Jobs.note("Paste queue is empty")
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
        historyWindow?.orderOut(nil)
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

private enum ClipboardFilter: String, CaseIterable, Identifiable {
    case all, text, link, color, image, file
    var id: String { rawValue }
    var title: String {
        self == .all ? "All" : ClipboardKind(rawValue: rawValue)?.title ?? rawValue
    }
}

struct ClipboardHistoryView: View {
    @ObservedObject var store: ClipboardStore
    @State private var search = ""
    @State private var filter = ClipboardFilter.all
    @State private var selectedID: UUID?
    @FocusState private var searchFocused: Bool
    @Environment(\.closeTool) private var closeTool

    private var filteredEntries: [ClipboardEntry] {
        store.entries.filter { entry in
            let matchesFilter = filter == .all || entry.kind.rawValue == filter.rawValue
            guard matchesFilter else { return false }
            guard !search.isEmpty else { return true }
            return entry.title.localizedCaseInsensitiveContains(search)
                || (entry.text?.localizedCaseInsensitiveContains(search) ?? false)
                || entry.filePaths.contains { $0.localizedCaseInsensitiveContains(search) }
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            VStack(spacing: 10) {
                TextField("Search clipboard", text: $search)
                    .textFieldStyle(.roundedBorder)
                    .focused($searchFocused)
                    .onSubmit(pasteSelected)
                    .accessibilityLabel("Search clipboard")
                Picker("Kind", selection: $filter) {
                    ForEach(ClipboardFilter.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .accessibilityLabel("Clipboard kind filter")
            }
            .padding(12)

            if filteredEntries.isEmpty {
                ContentUnavailableView(search.isEmpty ? "No clipboard items" : "No matches",
                                       systemImage: "clipboard",
                                       description: Text(store.isPaused ? "Clipboard history is paused." : "Copy something first."))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List(selection: $selectedID) {
                    ForEach(filteredEntries) { entry in
                        ClipboardRow(entry: entry, imageURL: store.imageURL(for: entry), queued: store.queuedIDs.contains(entry.id),
                                     star: { store.setStarred(!entry.starred, for: entry.id) },
                                     queue: { store.enqueue(entry.id) },
                                     delete: { store.delete(entry.id) })
                            .tag(entry.id)
                    }
                }
                .listStyle(.inset)
            }

            Divider()
            HStack(spacing: 10) {
                Text(store.queuedIDs.isEmpty ? "No paste queue" : "\(store.queuedIDs.count) in paste queue")
                    .font(.caption).foregroundStyle(.secondary)
                Spacer()
                if !store.queuedIDs.isEmpty {
                    Button("Clear queue") { store.clearQueue() }
                }
                Button(store.isPaused ? "Resume" : "Pause") { ClipboardCenter.shared.setPaused(!store.isPaused) }
                Button(store.queuedIDs.isEmpty ? "Paste" : "Paste next") { pasteSelected() }.keyboardShortcut(.defaultAction)
            }
            .padding(10)
        }
        .background(keyboardCommands)
        .onAppear {
            searchFocused = true
            if selectedID == nil { selectedID = filteredEntries.first?.id }
        }
        .onChange(of: search) { selectedID = filteredEntries.first?.id }
        .onChange(of: filter) { selectedID = filteredEntries.first?.id }
        .onExitCommand { closeTool() }
    }

    @ViewBuilder private var keyboardCommands: some View {
        VStack {
            Button("Move up") { moveSelection(-1) }.keyboardShortcut(.upArrow, modifiers: [])
            Button("Move down") { moveSelection(1) }.keyboardShortcut(.downArrow, modifiers: [])
            Button("Copy selection", action: copySelected).keyboardShortcut("c", modifiers: .command)
            Button("Star selection", action: starSelected).keyboardShortcut("p", modifiers: .command)
            Button("Queue selection", action: queueSelected).keyboardShortcut(.return, modifiers: .command)
            Button("Delete selection", action: deleteSelected).keyboardShortcut(.delete, modifiers: .command)
        }
        .frame(width: 0, height: 0)
        .opacity(0)
        .accessibilityHidden(true)
    }

    private func moveSelection(_ offset: Int) {
        guard !filteredEntries.isEmpty else { return }
        guard let selectedID, let index = filteredEntries.firstIndex(where: { $0.id == selectedID }) else {
            self.selectedID = offset < 0 ? filteredEntries.last?.id : filteredEntries.first?.id
            return
        }
        let next = min(max(index + offset, 0), filteredEntries.count - 1)
        self.selectedID = filteredEntries[next].id
    }

    private func pasteSelected() {
        if !store.queuedIDs.isEmpty {
            ClipboardCenter.shared.pasteNextInQueue()
            return
        }
        guard let selectedID, let entry = store.entry(withID: selectedID) else { return }
        ClipboardCenter.shared.paste(entry)
    }

    private func copySelected() {
        guard let selectedID, let entry = store.entry(withID: selectedID), store.writeToPasteboard(entry) else { return }
        Jobs.note("Copied")
    }

    private func starSelected() {
        guard let selectedID, let entry = store.entry(withID: selectedID) else { return }
        store.setStarred(!entry.starred, for: entry.id)
    }

    private func queueSelected() {
        guard let selectedID else { return }
        store.enqueue(selectedID)
    }

    private func deleteSelected() {
        guard let selectedID else { return }
        store.delete(selectedID)
        self.selectedID = filteredEntries.first?.id
    }
}

private struct ClipboardRow: View {
    let entry: ClipboardEntry
    let imageURL: URL?
    let queued: Bool
    let star: () -> Void
    let queue: () -> Void
    let delete: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            if entry.kind == .image, let imageURL, let image = NSImage(contentsOf: imageURL) {
                Image(nsImage: image)
                    .resizable().aspectRatio(contentMode: .fill)
                    .frame(width: 42, height: 42)
                    .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
            } else if entry.kind == .color, let text = entry.text, let color = HexColor.color(from: text) {
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(Color(nsColor: color))
                    .frame(width: 42, height: 42)
                    .overlay(RoundedRectangle(cornerRadius: 7).stroke(.white.opacity(0.25)))
            } else {
                Image(systemName: symbol)
                    .font(.title3)
                    .frame(width: 42, height: 42)
                    .foregroundStyle(.secondary)
            }
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 5) {
                    Text(entry.title).font(.callout.weight(.medium)).lineLimit(1)
                    if entry.starred { Image(systemName: "star.fill").foregroundStyle(.yellow).font(.caption) }
                    if queued { Image(systemName: "list.number").foregroundStyle(.secondary).font(.caption) }
                }
                HStack(spacing: 6) {
                    Text(entry.kind.title)
                    if let detail = entry.detail { Text("· \(detail)") }
                    Text("· \(entry.createdAt.formatted(date: .omitted, time: .shortened))")
                }
                .font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 0)
            Button(entry.starred ? "Unstar" : "Star", action: star)
                .buttonStyle(.borderless)
                .accessibilityLabel(entry.starred ? "Unstar clipboard item" : "Star clipboard item")
            Button(queued ? "Queued" : "Queue", action: queue)
                .buttonStyle(.borderless)
                .disabled(queued)
                .accessibilityLabel(queued ? "Clipboard item is in the paste queue" : "Add clipboard item to paste queue")
            Button("Delete", action: delete)
                .buttonStyle(.borderless)
                .accessibilityLabel("Delete clipboard item")
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .contain)
    }

    private var symbol: String {
        switch entry.kind {
        case .text: "text.alignleft"
        case .link: "link"
        case .color: "paintpalette"
        case .image: "photo"
        case .file: "doc"
        }
    }
}

struct ClipboardSettingsView: View {
    let store: ClipboardStore
    let applySettings: () -> Void

    @AppStorage("system.clipboard.enabled") private var enabled = true
    @AppStorage("system.clipboard.paused") private var paused = false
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
                Toggle("Pause recording", isOn: $paused).disabled(!enabled)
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
                    Button("Clear unstarred") { store.clear(includeStarred: false) }
                    Button("Clear all") { store.clear(includeStarred: true) }
                }
                Text("History is stored owner-only in Application Support. Images are capped at 50 MB in total.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .onAppear(perform: apply)
        .onChange(of: enabled) { _, _ in apply() }
        .onChange(of: paused) { _, _ in apply() }
        .onChange(of: retentionDays) { _, _ in apply() }
        .onChange(of: maxEntries) { _, _ in apply() }
        .onChange(of: excludedBundleIDs) { _, _ in apply() }
    }

    private func apply() {
        applySettings()
    }
}
