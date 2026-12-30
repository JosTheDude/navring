import AppKit
import Carbon.HIToolbox
import Combine
import SwiftUI

enum ClipboardFilter: String, CaseIterable, Identifiable {
    case all, starred, text, link, color, image, file
    var id: String { rawValue }
    var kind: ClipboardKind? { ClipboardKind(rawValue: rawValue) }

    var title: String {
        switch self {
        case .all: "All"
        case .starred: "Starred"
        default: kind?.title ?? rawValue
        }
    }

    var symbol: String {
        switch self {
        case .all: "square.stack"
        case .starred: "star"
        default: kind?.symbol ?? "doc"
        }
    }
}

extension ClipboardKind {
    var symbol: String {
        switch self {
        case .text: "text.alignleft"
        case .link: "link"
        case .color: "paintpalette"
        case .image: "photo"
        case .file: "doc"
        }
    }
}

/// What the clipboard panel shows, and what each key does to it.
@MainActor final class ClipboardBrowser: ObservableObject {
    let store: ClipboardStore
    /// The app Return pastes into.
    let targetName: String?
    @Published var shown = false
    @Published private(set) var commandHeld = false
    @Published private(set) var visible: [ClipboardEntry] = []
    @Published var selectedID: UUID?
    @Published var search = "" { didSet { if search != oldValue { refresh(store.entries, keepSelection: false) } } }
    @Published var filter = ClipboardFilter.all { didSet { if filter != oldValue { refresh(store.entries, keepSelection: false) } } }
    var close: () -> Void = {}
    var paste: (ClipboardEntry) -> Void = { ClipboardCenter.shared.paste($0) }
    var pasteNext: () -> Void = { ClipboardCenter.shared.pasteNextInQueue() }
    var setPaused: (Bool) -> Void = { ClipboardCenter.shared.setPaused($0) }

    init(store: ClipboardStore, targetName: String? = nil) {
        self.store = store
        self.targetName = targetName
        // The publisher speaks before the store has the new value, so it is passed along.
        store.$entries.map { $0 }.sink { [weak self] entries in
            MainActor.assumeIsolated { self?.refresh(entries, keepSelection: true) }
        }.store(in: &subscriptions)
    }

    private var subscriptions: Set<AnyCancellable> = []

    var selected: ClipboardEntry? { selectedIndex.map { visible[$0] } }
    var selectedIndex: Int? { visible.firstIndex { $0.id == selectedID } }

    private func refresh(_ entries: [ClipboardEntry], keepSelection: Bool) {
        let old = selectedIndex
        visible = entries.filter { entry in
            guard filter == .all || (filter == .starred ? entry.starred : entry.kind == filter.kind) else { return false }
            return search.isEmpty || entry.title.localizedCaseInsensitiveContains(search)
                || entry.text?.localizedCaseInsensitiveContains(search) == true
                || entry.filePaths.contains { $0.localizedCaseInsensitiveContains(search) }
        }
        if keepSelection, selectedIndex != nil { return }
        // A deleted item hands the selection to the one that takes its place.
        let next = keepSelection ? min(old ?? 0, visible.count - 1) : 0
        selectedID = visible.indices.contains(next) ? visible[next].id : nil
    }

    func move(_ offset: Int) {
        guard !visible.isEmpty else { return }
        selectedID = visible[min(max((selectedIndex ?? 0) + offset, 0), visible.count - 1)].id
    }

    func cycleFilter(_ offset: Int) {
        let all = ClipboardFilter.allCases
        filter = all[((all.firstIndex(of: filter) ?? 0) + offset + all.count) % all.count]
    }

    /// With a queue, Return works through it.
    func pasteSelected() {
        if !store.queuedIDs.isEmpty { pasteNext() } else if let selected { paste(selected) }
    }

    func copySelected() {
        guard let selected else { return }
        guard store.writeToPasteboard(selected) else {
            Jobs.fail("That clipboard item could not be copied.")
            return
        }
        Jobs.note("Copied")
        close()
    }

    func toggleStar() {
        if let selected { store.setStarred(!selected.starred, for: selected.id) }
    }

    func toggleQueue() {
        guard let selected else { return }
        if store.queuedIDs.contains(selected.id) { store.removeFromQueue(selected.id) } else { store.enqueue(selected.id) }
    }

    func deleteSelected() {
        if let selected { store.delete(selected.id) }
    }

    func togglePause() { setPaused(!store.isPaused) }

    /// Escape takes one step back: first the search and filter, then the panel.
    func escape() {
        if search.isEmpty && filter == .all { close() } else {
            search = ""
            filter = .all
        }
    }

    /// The number row by position, so Command-1 works on every keyboard layout.
    private static let digits = [kVK_ANSI_1, kVK_ANSI_2, kVK_ANSI_3, kVK_ANSI_4, kVK_ANSI_5, kVK_ANSI_6, kVK_ANSI_7, kVK_ANSI_8, kVK_ANSI_9]

    /// Returns false for keys that belong to the search field.
    func handle(_ event: NSEvent) -> Bool {
        let modifiers = event.modifierFlags.intersection([.command, .control, .option, .shift])
        if event.type == .flagsChanged {
            commandHeld = modifiers == .command
            return false
        }
        // Moving may repeat while a key is held. Pasting or deleting again and again may not.
        func once(_ action: () -> Void) { if !event.isARepeat { action() } }
        let letter = event.charactersIgnoringModifiers?.lowercased()

        switch (Int(event.keyCode), modifiers) {
        case (kVK_UpArrow, []): move(-1)
        case (kVK_DownArrow, []): move(1)
        case (kVK_UpArrow, .command): move(-visible.count)
        case (kVK_DownArrow, .command): move(visible.count)
        case (kVK_Tab, []): cycleFilter(1)
        case (kVK_Tab, .shift): cycleFilter(-1)
        case (kVK_Return, []), (kVK_ANSI_KeypadEnter, []): once(pasteSelected)
        case (kVK_Return, .command): once(toggleQueue)
        case (kVK_Escape, []): once(escape)
        case (let key, .command) where Self.digits.contains(key):
            let index = Self.digits.firstIndex(of: key) ?? 0
            once { if visible.indices.contains(index) { paste(visible[index]) } }
        case (_, .command) where letter == "c": once(copySelected)
        case (_, .command) where letter == "p": once(toggleStar)
        case (_, .command) where letter == ".": once(togglePause)
        case (_, .control) where letter == "x": once(deleteSelected)
        case (_, .control) where letter == "p": move(-1)
        case (_, .control) where letter == "n": move(1)
        default: return false
        }
        return true
    }
}

/// The floating window. It takes the keyboard without bringing Navring forward, so the app that gets the paste stays in front.
@MainActor final class ClipboardPanel {
    nonisolated static let cardSize = CGSize(width: 740, height: 450)
    /// Room for the shadow, which the window would otherwise cut off.
    nonisolated static let margin: CGFloat = 44
    nonisolated static var windowSize: CGSize { CGSize(width: cardSize.width + margin * 2, height: cardSize.height + margin * 2) }

    let panel: KeyPanel
    let browser: ClipboardBrowser
    var onClose: () -> Void = {}
    private var closed = false
    private var focusObserver: NSObjectProtocol?

    init(browser: ClipboardBrowser, at point: CGPoint?) {
        self.browser = browser
        let anchor = point ?? NSEvent.mouseLocation
        let screen = NSScreen.screens.first { $0.frame.contains(anchor) } ?? NSScreen.main
        let frame = Self.frame(around: point, in: screen?.visibleFrame ?? .zero)
        panel = KeyPanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.level = .statusBar
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.isMovableByWindowBackground = true
        panel.appearance = NSAppearance(named: .darkAqua)
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.title = "Clipboard"
        panel.isReleasedWhenClosed = false
        let host = NSHostingView(rootView: ClipboardHistoryView(browser: browser))
        host.sizingOptions = []
        panel.contentView = host
        panel.onKey = { [weak browser] in browser?.handle($0) ?? false }
        panel.onEscape = { [weak browser] _ in browser?.escape() }
        browser.close = { [weak self] in self?.close() }
    }

    /// The window's frame with the card centred on `point` and wholly on screen. Without a point, a little above the middle.
    nonisolated static func frame(around point: CGPoint?, in screen: CGRect) -> CGRect {
        let centre = point ?? CGPoint(x: screen.midX, y: screen.midY + screen.height * 0.08)
        let room = screen.insetBy(dx: 12, dy: 12)
        let x = max(room.minX, min(centre.x - cardSize.width / 2, room.maxX - cardSize.width))
        let y = max(room.minY, min(centre.y - cardSize.height / 2, room.maxY - cardSize.height))
        return CGRect(origin: CGPoint(x: x, y: y), size: cardSize).insetBy(dx: -margin, dy: -margin)
    }

    func focus() {
        panel.makeKeyAndOrderFront(nil)
        browser.shown = true
        guard focusObserver == nil else { return }
        focusObserver = NotificationCenter.default.addObserver(forName: NSWindow.didResignKeyNotification, object: panel, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.close() }
        }
    }

    /// Hands the keyboard back at once, then fades.
    func close() {
        guard !closed else { return }
        closed = true
        if let focusObserver { NotificationCenter.default.removeObserver(focusObserver) }
        panel.onKey = { _ in false }
        panel.ignoresMouseEvents = true
        panel.releaseKeyboard()
        browser.shown = false
        onClose()
        Task { [panel] in
            try? await Task.sleep(for: .milliseconds(220))
            panel.orderOut(nil)
        }
    }
}

struct ClipboardHistoryView: View {
    @ObservedObject var browser: ClipboardBrowser
    @ObservedObject private var store: ClipboardStore
    @ObservedObject private var look = Look.shared
    @FocusState private var searchFocused: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let rowHeight: CGFloat = 42

    init(browser: ClipboardBrowser) {
        self.browser = browser
        store = browser.store
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 24, style: .continuous)
        VStack(spacing: 0) {
            header
            line
            HStack(spacing: 0) {
                if browser.visible.isEmpty {
                    emptyState
                } else {
                    list.frame(width: 320)
                    Rectangle().fill(.white.opacity(0.08)).frame(width: 1)
                    if let entry = browser.selected {
                        ClipboardPreview(entry: entry, imageURL: store.imageURL(for: entry))
                            .id(entry.id)
                            .transition(.asymmetric(insertion: .opacity.animation(.easeOut(duration: 0.12)), removal: .identity))
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            line
            footer
        }
        .frame(width: ClipboardPanel.cardSize.width, height: ClipboardPanel.cardSize.height)
        .background(.black.opacity(look.material.darkening), in: shape)
        .background(look.material.fill, in: shape)
        .clipShape(shape)
        .overlay(shape.strokeBorder(.white.opacity(0.14), lineWidth: 0.8))
        .shadow(color: .black.opacity(0.30), radius: 20, y: 10)
        .tint(look.accent)
        // The same way in and out as the ring.
        .scaleEffect(browser.shown || reduceMotion ? 1 : 0.86)
        .opacity(browser.shown ? 1 : 0)
        .blur(radius: browser.shown || reduceMotion ? 0 : 8)
        .animation(reduceMotion ? .easeOut(duration: 0.12) : .spring(response: 0.32, dampingFraction: 0.78), value: browser.shown)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onAppear { searchFocused = true }
    }

    private var line: some View { Rectangle().fill(.white.opacity(0.08)).frame(height: 1) }

    // MARK: Search and filters

    private var header: some View {
        HStack(spacing: 12) {
            Image(systemName: "magnifyingglass").font(.system(size: 16, weight: .medium)).foregroundStyle(.secondary)
            TextField("Search clipboard", text: $browser.search)
                .textFieldStyle(.plain)
                .font(.system(size: 18))
                .focused($searchFocused)
                .accessibilityLabel("Search clipboard")
            HStack(spacing: 4) {
                ForEach(ClipboardFilter.allCases) { filter in filterButton(filter) }
            }
            .animation(motion, value: browser.filter)
        }
        .padding(.horizontal, 18)
        .frame(height: 58)
    }

    private func filterButton(_ filter: ClipboardFilter) -> some View {
        let selected = browser.filter == filter
        return Button { browser.filter = filter } label: {
            HStack(spacing: 5) {
                Image(systemName: filter.symbol).font(.system(size: 12, weight: .medium))
                if selected { Text(filter.title).font(.system(size: 12, weight: .medium)).fixedSize() }
            }
            .foregroundStyle(selected ? .primary : .secondary)
            .padding(.horizontal, selected ? 10 : 0)
            .frame(minWidth: 28, minHeight: 28)
            .background(look.accent.opacity(selected ? 0.22 : 0), in: Capsule(style: .circular))
            .overlay(Capsule(style: .circular).strokeBorder(look.accent.opacity(selected ? 0.6 : 0), lineWidth: 1))
            .contentShape(Capsule(style: .circular))
        }
        .buttonStyle(.plain)
        .focusable(false)
        .help("\(filter.title) (Tab for the next one)")
        .accessibilityLabel("Show \(filter.title)")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var motion: Animation? { reduceMotion ? nil : .spring(response: 0.22, dampingFraction: 0.82) }

    // MARK: List

    private var list: some View {
        ScrollViewReader { scroll in
            ScrollView {
                ZStack(alignment: .top) {
                    if let index = browser.selectedIndex {
                        // One highlight that glides, like the ring's.
                        RoundedRectangle(cornerRadius: 11, style: .continuous)
                            .fill(look.accent.opacity(0.20))
                            .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).strokeBorder(look.accent.opacity(0.55), lineWidth: 1))
                            .frame(height: Self.rowHeight)
                            .offset(y: CGFloat(index) * Self.rowHeight)
                            .animation(motion, value: index)
                    }
                    LazyVStack(spacing: 0) {
                        ForEach(Array(browser.visible.enumerated()), id: \.element.id) { index, entry in
                            row(entry, index: index)
                        }
                    }
                }
                .padding(.horizontal, 8)
            }
            .contentMargins(.vertical, 8, for: .scrollContent)
            .scrollIndicators(.never)
            .onChange(of: browser.selectedID) { _, id in
                guard let id else { return }
                withAnimation(motion) { scroll.scrollTo(id) }
            }
        }
    }

    private func row(_ entry: ClipboardEntry, index: Int) -> some View {
        HStack(spacing: 10) {
            ClipboardIcon(entry: entry, imageURL: store.imageURL(for: entry))
            Text(entry.title).font(.system(size: 13)).lineLimit(1).truncationMode(entry.kind == .link ? .middle : .tail)
            Spacer(minLength: 4)
            if let position = store.queuedIDs.firstIndex(of: entry.id) {
                Text("\(position + 1)")
                    .font(.system(size: 10.5, weight: .bold))
                    .foregroundStyle(.black.opacity(0.8))
                    .frame(width: 18, height: 18)
                    .background(look.accent, in: Circle())
                    .transition(.scale.combined(with: .opacity))
            }
            if entry.starred { Image(systemName: "star.fill").font(.system(size: 10)).foregroundStyle(.yellow) }
            if browser.commandHeld, index < 9 {
                Text("⌘\(index + 1)").modifier(KeyCapStyle(small: true)).transition(.opacity)
            }
        }
        .padding(.horizontal, 9)
        .frame(height: Self.rowHeight)
        .contentShape(Rectangle())
        .animation(motion, value: store.queuedIDs)
        .animation(motion, value: browser.commandHeld)
        .onTapGesture(count: 2) { browser.paste(entry) }
        .simultaneousGesture(TapGesture().onEnded { browser.selectedID = entry.id })
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityText(entry))
        .accessibilityAddTraits(entry.id == browser.selectedID ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction { browser.paste(entry) }
        .id(entry.id)
    }

    private func accessibilityText(_ entry: ClipboardEntry) -> String {
        var parts = [entry.kind.title, entry.title]
        if entry.starred { parts.append("starred") }
        if let position = store.queuedIDs.firstIndex(of: entry.id) { parts.append("number \(position + 1) in the paste queue") }
        return parts.joined(separator: ", ")
    }

    private var emptyState: some View {
        let searching = !browser.search.isEmpty || browser.filter != .all
        return VStack(spacing: 10) {
            Image(systemName: searching ? "magnifyingglass" : store.isPaused ? "pause" : "clipboard")
                .font(.system(size: 24, weight: .light))
                .foregroundStyle(.secondary)
                .frame(width: 64, height: 64)
                .overlay(Circle().strokeBorder(look.accent.opacity(0.35), lineWidth: 1))
            Text(searching ? "Nothing matches" : store.isPaused ? "Recording is off" : "Nothing copied yet").font(.headline)
            Text(searching ? "Press Escape to see everything." : store.isPaused ? "Press ⌘. to turn it on." : "Copy something and it shows up here.")
                .font(.callout).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: Footer

    private var footer: some View {
        HStack(spacing: 4) {
            action(store.isPaused ? "Not recording" : "Recording", key: "⌘.", hint: store.isPaused ? "Turn recording on" : "Turn recording off",
                   dot: store.isPaused ? .orange : .green, run: browser.togglePause)
            if !store.queuedIDs.isEmpty {
                action("Clear queue", key: nil, hint: "Empty the paste queue", run: store.clearQueue)
            }
            Spacer(minLength: 8)
            if let entry = browser.selected {
                action("Delete", key: "⌃X", hint: "Delete this item", run: browser.deleteSelected)
                action(entry.starred ? "Unstar" : "Star", key: "⌘P", hint: "Starred items are kept", run: browser.toggleStar)
                action(store.queuedIDs.contains(entry.id) ? "Unqueue" : "Queue", key: "⌘↩", hint: "Paste several items in order", run: browser.toggleQueue)
                action("Copy", key: "⌘C", hint: "Copy without pasting", run: browser.copySelected)
            }
            if browser.selected != nil || !store.queuedIDs.isEmpty {
                action(pasteTitle, key: "↩", hint: pasteTitle, prominent: true, run: browser.pasteSelected)
            }
        }
        .padding(.horizontal, 10)
        .frame(height: 44)
    }

    private var pasteTitle: String {
        if !store.queuedIDs.isEmpty { return "Paste next of \(store.queuedIDs.count)" }
        return browser.targetName.map { "Paste to \($0)" } ?? "Paste"
    }

    private func action(_ title: String, key: String?, hint: String, dot: Color? = nil, prominent: Bool = false, run: @escaping () -> Void) -> some View {
        Button(action: run) {
            HStack(spacing: 6) {
                if let dot { Circle().fill(dot).frame(width: 7, height: 7) }
                Text(title).font(.system(size: 12, weight: prominent ? .semibold : .regular)).lineLimit(1)
                    .foregroundStyle(prominent ? .primary : .secondary)
                if let key { Text(key).modifier(KeyCapStyle(lit: prominent, small: true)) }
            }
        }
        .buttonStyle(FooterButtonStyle())
        .focusable(false)
        .help(hint)
        .accessibilityLabel(title)
        .accessibilityHint(hint)
    }
}

private struct FooterButtonStyle: ButtonStyle {
    @State private var hovering = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .padding(.horizontal, 8)
            .frame(height: 28)
            .background(.white.opacity(configuration.isPressed ? 0.16 : hovering ? 0.08 : 0), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            .contentShape(Rectangle())
            .onHover { hovering = $0 }
            .animation(.easeOut(duration: 0.12), value: hovering)
    }
}

private struct ClipboardIcon: View {
    let entry: ClipboardEntry
    let imageURL: URL?

    var body: some View {
        Group {
            if let imageURL {
                FileThumbnailView(url: imageURL, size: 28)
            } else if entry.kind == .file, let path = entry.filePaths.first {
                Image(nsImage: NSWorkspace.shared.icon(forFile: path)).resizable().scaledToFit()
            } else if entry.kind == .color, let color = entry.text.flatMap(HexColor.color(from:)) {
                Circle().fill(Color(nsColor: color)).overlay(Circle().strokeBorder(.white.opacity(0.25))).padding(3)
            } else {
                Image(systemName: entry.kind.symbol).font(.system(size: 13, weight: .medium)).foregroundStyle(.secondary)
                    .frame(width: 28, height: 28)
                    .background(.white.opacity(0.07), in: Circle())
            }
        }
        .frame(width: 28, height: 28)
    }
}

private struct ClipboardPreview: View {
    let entry: ClipboardEntry
    let imageURL: URL?
    @State private var image: NSImage?

    /// Laying out a whole copied log file would stall the panel.
    private static let longest = 6000

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            content.frame(maxWidth: .infinity, maxHeight: .infinity)
            HStack(spacing: 6) {
                if let app { Image(nsImage: app.icon).resizable().frame(width: 16, height: 16); Text(app.name) }
                Spacer(minLength: 8)
                Text(facts)
            }
            .font(.system(size: 11))
            .foregroundStyle(.secondary)
            .lineLimit(1)
            .padding(.horizontal, 16)
            .frame(height: 34)
        }
        .task(id: imageURL) {
            guard let imageURL else { return }
            image = await Task.detached(priority: .userInitiated) { FileThumbnailMaker.make(url: imageURL, maximumPixelSize: 900) }.value
        }
    }

    @ViewBuilder private var content: some View {
        switch entry.kind {
        case .image:
            if let image {
                Image(nsImage: image).resizable().scaledToFit()
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .frame(maxWidth: image.size.width, maxHeight: image.size.height)
                    .padding(16)
                    .transition(.opacity)
            }
        case .color:
            let hex = entry.text ?? ""
            VStack(spacing: 14) {
                Circle()
                    .fill(HexColor.color(from: hex).map(Color.init(nsColor:)) ?? .clear)
                    .overlay(Circle().strokeBorder(.white.opacity(0.2)))
                    .frame(width: 132, height: 132)
                Text(hex).font(.system(size: 17, weight: .semibold, design: .monospaced))
            }
        case .file:
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(entry.filePaths, id: \.self) { path in
                        HStack(spacing: 10) {
                            FileThumbnailView(url: URL(fileURLWithPath: path), size: 36)
                            VStack(alignment: .leading, spacing: 2) {
                                Text((path as NSString).lastPathComponent).font(.system(size: 13, weight: .medium))
                                Text(((path as NSString).deletingLastPathComponent as NSString).abbreviatingWithTildeInPath)
                                    .font(.system(size: 11)).foregroundStyle(.secondary).truncationMode(.middle)
                            }
                            .lineLimit(1)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(16)
            }
        case .text, .link:
            ScrollView {
                Text((entry.text ?? "").prefix(Self.longest))
                    .font(.system(size: 13))
                    .lineSpacing(3)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(16)
            }
        }
    }

    private var app: (name: String, icon: NSImage)? {
        guard let id = entry.sourceBundleID, let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) else { return nil }
        return (FileManager.default.displayName(atPath: url.path), NSWorkspace.shared.icon(forFile: url.path))
    }

    private var facts: String {
        var parts: [String] = []
        if entry.kind == .text, let count = entry.text?.count { parts.append(count == 1 ? "1 character" : "\(count.formatted()) characters") }
        if entry.kind == .image, let detail = entry.detail { parts.append(detail) }
        parts.append(entry.createdAt.formatted(.relative(presentation: .named)))
        return parts.joined(separator: " · ")
    }
}
