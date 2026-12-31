import AppKit
import SwiftUI
import UniformTypeIdentifiers

@MainActor enum SettingsWindowController {
    private static var window: EscapableWindow?
    private static var delegate: ToolWindow.WindowDelegate?
    /// Where the person left the window, for when it opens again.
    fileprivate static var lastPane: String?
    private static var lastFrame: NSRect?
    /// Tells a window that is already open which pane to show.
    static let showPane = Notification.Name("navring.settings.showPane")

    static func open(pane: String? = nil) {
        if let window {
            if let pane { NotificationCenter.default.post(name: showPane, object: pane) }
            window.present()
            return
        }
        let window = makeWindow(pane: pane)
        Task { await Permissions.launchSystemEvents() }
        window.present()
    }

    static func makeWindow(pane: String? = nil) -> EscapableWindow {
        let size = CGSize(width: 900, height: 600)
        let window = ToolWindow.make("Navring settings", size: size, resizable: true, SettingsRootView(selection: pane ?? lastPane))
        window.titleVisibility = .hidden // each pane shows its own title
        window.contentMinSize = CGSize(width: 760, height: 500)
        if let lastFrame, NSScreen.screens.contains(where: { $0.visibleFrame.intersects(lastFrame) }) { window.setFrame(lastFrame, display: false) }
        // A window that is kept goes on asking macOS about permissions long after it closed.
        let delegate = ToolWindow.WindowDelegate { [weak window] in
            lastFrame = window?.frame
            self.window = nil
            self.delegate = nil
        }
        window.delegate = delegate
        self.delegate = delegate
        self.window = window
        return window
    }
}

struct SettingsRootView: View {
    private static let titleBar: CGFloat = 52
    private let panes = Registry.modules.flatMap { $0.settings }
    @State private var selection: String?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(selection: String? = nil) {
        _selection = State(initialValue: selection ?? Registry.modules.flatMap { $0.settings }.first?.id)
    }

    var body: some View {
        HStack(spacing: 0) {
            VStack(spacing: 2) {
                ForEach(panes) { pane in
                    SettingsSidebarRow(pane: pane, selected: selection == pane.id) { select(pane) }
                }
                Spacer()
            }
            // One highlight behind every row, so it never slides over a title.
            .background(alignment: .top) {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(.white.opacity(0.13))
                    .frame(height: SettingsSidebarRow.height)
                    .offset(y: CGFloat(position(of: selection)) * (SettingsSidebarRow.height + 2))
            }
            .padding(.horizontal, 10)
            .padding(.top, Self.titleBar)
            .frame(width: 196)
            .background(Color(white: 0.105))

            Rectangle()
                .fill(.white.opacity(0.08))
                .frame(width: 0.7)

            ZStack {
                if let pane = panes.first(where: { $0.id == selection }) {
                    VStack(alignment: .leading, spacing: 0) {
                        Text(pane.title)
                            .font(.system(size: 17, weight: .semibold))
                            .accessibilityAddTraits(.isHeader)
                            .padding(.leading, 30)
                            .frame(height: Self.titleBar)
                        pane.view()
                            .formStyle(.grouped)
                            .scrollContentBackground(.hidden)
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                            .padding(.top, -10) // a grouped form brings its own gap
                    }
                    .id(pane.id)
                    .transition(.asymmetric(
                        // The old text is gone before the new text shows. Always upwards: a form isn't drawn while it
                        // is offset above its place.
                        insertion: .opacity.combined(with: .offset(y: reduceMotion ? 0 : 14))
                            .animation(.smooth(duration: 0.28).delay(0.07)),
                        removal: .opacity.animation(.easeOut(duration: 0.07))
                    ))
                } else {
                    ContentUnavailableView("No settings", systemImage: "slider.horizontal.3", description: Text("Modules can add settings panes here."))
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .clipped()
            .background(Color(white: 0.13))
        }
        .ignoresSafeArea(.container, edges: .top)
        .foregroundStyle(.white.opacity(0.92))
        .preferredColorScheme(.dark)
        .onChange(of: selection, initial: true) { SettingsWindowController.lastPane = selection }
        .onReceive(NotificationCenter.default.publisher(for: SettingsWindowController.showPane)) { note in
            if let pane = panes.first(where: { $0.id == note.object as? String }) { select(pane) }
        }
    }

    private func position(of id: String?) -> Int { panes.firstIndex { $0.id == id } ?? 0 }

    private func select(_ pane: SettingsPane) {
        withAnimation(reduceMotion ? .easeOut(duration: 0.15) : .snappy(duration: 0.3)) { selection = pane.id }
    }
}

private struct SettingsSidebarRow: View {
    static let height: CGFloat = 32
    let pane: SettingsPane
    let selected: Bool
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 9) {
                // Symbols differ in width, so each gets the same box and the titles line up.
                Image(systemName: pane.symbol)
                    .font(.system(size: 13, weight: .medium))
                    .frame(width: 22)
                Text(pane.title)
                    .font(.system(size: 13, weight: .medium))
                Spacer(minLength: 0)
            }
            .foregroundStyle(.white.opacity(selected ? 0.96 : hovering ? 0.86 : 0.66))
            .padding(.horizontal, 8)
            .frame(height: Self.height)
            .background(.white.opacity(hovering && !selected ? 0.05 : 0), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { inside in withAnimation(.easeOut(duration: 0.12)) { hovering = inside } }
        .accessibilityLabel(pane.title)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

struct GeneralSettingsView: View {
    @AppStorage(DiscardPrompt.settingKey) private var asksBeforeDiscarding = true
    @ObservedObject private var settings = RingSettings.shared
    @State private var launchAtLogin = LaunchAtLogin.isEnabled
    @State private var launchError: String?

    var body: some View {
        Form {
            Section {
                Toggle("Launch at login", isOn: Binding(
                    get: { launchAtLogin },
                    set: { newValue in
                        do {
                            try LaunchAtLogin.setEnabled(newValue)
                            launchAtLogin = newValue
                            launchError = nil
                        } catch {
                            launchError = "Launch at login works after Navring is installed as an app. \(error.localizedDescription)"
                        }
                    }
                ))
                if let launchError {
                    Text(launchError)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Toggle("Offer the ring for selected Finder files", isOn: $settings.offerFinderSelection)
                Toggle("Ask before discarding edits", isOn: $asksBeforeDiscarding)
            }

            Section("Opening a ring") {
                shortcutRow("Drag ring", .drag, "Hold while dragging a file.")
                shortcutRow("Quick ring", .starter, "Hold with nothing dragged, for tools that need no file.")
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text("Hold delay")
                        Spacer()
                        Text("\(settings.holdDelay, format: .number.precision(.fractionLength(2))) seconds")
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                    }
                    HStack {
                        Text("0.3").font(.caption).foregroundStyle(.secondary)
                        Slider(value: Binding(
                            get: { settings.holdDelay },
                            set: { settings.holdDelay = ($0 * 20).rounded() / 20 }
                        ), in: 0.3...1.2)
                            .labelsHidden()
                            .accessibilityLabel("Hold delay")
                            .accessibilityValue("\(settings.holdDelay.formatted(.number.precision(.fractionLength(2)))) seconds")
                        Text("1.2").font(.caption).foregroundStyle(.secondary)
                    }
                }
            }

            Section("Permissions") {
                PermissionRows(compact: true)
            }

            UpdateSettingsSection()
        }
        .formStyle(.grouped)
    }

    private func shortcutRow(_ title: String, _ shortcut: RingShortcut, _ text: String) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                ShortcutHint(shortcut: shortcut, text: text).font(.caption)
            }
            Spacer()
            ShortcutButton(shortcut: shortcut)
        }
    }
}

struct LookSettingsView: View {
    @AppStorage("look.style") private var style = RingStyle.ring
    @AppStorage("look.material") private var material = RingMaterial.frosted
    @AppStorage("look.accent") private var accentHex = "#F5F5F7"
    @ObservedObject private var settings = RingSettings.shared
    @State private var highlighted: Int? = 1
    @State private var pull: CGFloat = 0
    @State private var chosen = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let previewScale: CGFloat = 0.68
    private static let previewSide = RingOverlayView.diameter * previewScale

    var body: some View {
        Form {
            Section {
                preview
                    .frame(maxWidth: .infinity)
            }
            Section {
                Picker("Style", selection: $style) {
                    ForEach(RingStyle.allCases, id: \.self) { Text($0.rawValue.capitalized).tag($0) }
                }
                .pickerStyle(.segmented)
                Picker("Material", selection: $material) {
                    ForEach(RingMaterial.allCases, id: \.self) { Text($0.rawValue.capitalized).tag($0) }
                }
                .pickerStyle(.segmented)
                LabeledContent("Accent") {
                    HStack(spacing: 10) {
                        ForEach(Look.accents, id: \.hex) { accent in
                            swatch(accent.name, accent.hex)
                        }
                        customSwatch
                    }
                }
                Picker("Size", selection: $settings.isSmall) {
                    Text("Small").tag(true)
                    Text("Regular").tag(false)
                }
                .pickerStyle(.segmented)
                Toggle("Show slice labels", isOn: settings.isSmall ? .constant(false) : $settings.showsLabels)
                    .disabled(settings.isSmall)
            } footer: {
                Text("The small ring has icons only. The name shows in the middle when you point at a slice.")
            }
            Section {
                Picker("Pull to choose", selection: $settings.pull) {
                    ForEach(RingPull.allCases, id: \.self) { Text($0.rawValue.capitalized).tag($0) }
                }
                .pickerStyle(.segmented)
                Toggle("Pull to open submenus", isOn: $settings.pullOpensSubmenus)
                    .disabled(settings.pull == .off)
            } footer: {
                Text("Pull the pointer outward from a slice to stretch it until it is chosen, or until its submenu opens. While dragging files, drop to choose. Click the preview to see a slice being chosen.")
            }
        }
        .formStyle(.grouped)
        .animation(reduceMotion ? nil : .smooth(duration: 0.35), value: style)
        .animation(reduceMotion ? nil : .smooth(duration: 0.25), value: material)
        .animation(reduceMotion ? nil : .smooth(duration: 0.25), value: accentHex)
        .animation(reduceMotion ? nil : .smooth(duration: 0.25), value: settings.showsLabels)
        .animation(reduceMotion ? nil : .spring(response: 0.35, dampingFraction: 0.75), value: settings.isSmall)
    }

    /// Follows the pointer like the real ring.
    private var preview: some View {
        ZStack {
            RingOverlayView(
                state: RingSampleData.state(highlighted: highlighted, pull: pull, chosen: chosen),
                style: style,
                material: material,
                accent: Color(hex: accentHex) ?? .white,
                showsLabels: settings.showsLabels && !settings.isSmall,
                presented: true,
                isSmall: settings.isSmall
            )
            .scaleEffect(Self.previewScale)
            .frame(width: Self.previewSide, height: Self.previewSide)
            .id(style)
            .transition(.opacity.combined(with: .scale(scale: 0.9)))
        }
        .frame(width: Self.previewSide, height: Self.previewSide)
        .contentShape(Rectangle())
        .onContinuousHover { phase in
            guard case let .active(point) = phase else { return pull = 0 }
            let full = CGPoint(x: point.x / Self.previewScale, y: point.y / Self.previewScale)
            let ringPoint = RingOverlayView.ringPoint(full, scale: RingOverlayView.scale(isSmall: settings.isSmall))
            let hit = RingGeometry.hit(
                at: ringPoint,
                centre: RingOverlayView.centre,
                count: RingSampleData.slices().count,
                innerRadius: RingOverlayView.hitInnerRadius(for: style),
                outerRadius: RingOverlayView.hitOuterRadius
            )
            if case let .slice(index) = hit, index != highlighted { highlighted = index }
            pull = settings.pull.progress(at: ringPoint, centre: RingOverlayView.centre)
        }
        .onTapGesture {
            chosen = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { chosen = false }
        }
        .accessibilityLabel("Preview")
    }

    /// A colour wheel until a colour of your own is chosen, then that colour.
    private var customSwatch: some View {
        let isCustom = !Look.accents.contains { $0.hex == accentHex }
        let accent = Binding(
            get: { Color(hex: accentHex) ?? .white },
            set: { if let hex = HexColor.hex(from: NSColor($0)) { accentHex = hex } }
        )
        let wheel = AngularGradient(colors: (0...6).map { Color(hue: Double($0) / 6, saturation: 0.75, brightness: 1) }, center: .center)
        return ColorButton(title: "Custom accent colour", selection: accent) {
            dot(isCustom ? AnyShapeStyle(accent.wrappedValue) : AnyShapeStyle(wheel), selected: isCustom)
        }
    }

    private func dot(_ fill: some ShapeStyle, selected: Bool) -> some View {
        Circle()
            .fill(fill)
            .frame(width: 18, height: 18)
            .padding(3)
            .overlay(Circle().strokeBorder(.white.opacity(selected ? 0.9 : 0), lineWidth: 1.5).scaleEffect(selected ? 1 : 0.7))
            .contentShape(Circle())
    }

    private func swatch(_ name: String, _ hex: String) -> some View {
        let selected = accentHex == hex
        return Button { accentHex = hex } label: { dot(Color(hex: hex) ?? .white, selected: selected) }
        .buttonStyle(.plain)
        .help(name)
        .accessibilityLabel(name)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

struct RingsSettingsView: View {
    @ObservedObject private var settings = RingSettings.shared
    @State private var kind = RingKind.starter
    @State private var editingSlice: CustomSlice?
    @State private var editorIsPresented = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private func animated(_ change: () -> Void) {
        withAnimation(reduceMotion ? nil : .snappy(duration: 0.3), change)
    }

    private var defaultIDs: [String] { Registry.defaultLayout[kind] ?? [] }
    private var ids: [String] { settings.effectiveLayout(for: kind, defaultIDs: defaultIDs) }
    private var catalogue: [RingItem] {
        RingLayoutEngine.flatten(Registry.items).filter { $0.rings.contains(kind) }
    }

    var body: some View {
        Form {
            Section {
                Picker("Ring", selection: $kind) {
                    ForEach(RingKind.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
            }

            Section {
                SliceLayoutList(ids: Binding(
                    get: { ids },
                    set: { settings.setLayout($0, for: kind) }
                ), catalogue: catalogue)
                .listRowInsets(EdgeInsets())
            } header: {
                HStack {
                    Text("Top-level slices")
                    Spacer()
                    Button("Reset ring") { animated { settings.resetLayout(for: kind) } }
                        .disabled(settings.layout(for: kind) == nil)
                    addSliceMenu.fixedSize()
                }
                .controlSize(.small)
            }

            Section {
                if settings.customSlices.isEmpty {
                    Text("Add an app, website, folder or Shortcut. Custom slices can be placed on any ring.")
                        .foregroundStyle(.secondary)
                }
                ForEach(settings.customSlices) { slice in
                    HStack(spacing: 10) {
                        Group {
                            if let image = CustomIconProvider.image(for: slice) {
                                Image(nsImage: image).resizable()
                            } else {
                                Image(systemName: slice.kind.symbol)
                            }
                        }
                        .frame(width: 20, height: 20)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(slice.title)
                            Text(slice.payload)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                        Spacer()
                        Text(slice.rings.map(\.rawValue).sorted().joined(separator: ", "))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Button("Edit") {
                            editingSlice = slice
                            editorIsPresented = true
                        }
                        Button("Delete", role: .destructive) { animated { settings.deleteCustomSlice(slice) } }
                    }
                }
            } header: {
                HStack {
                    Text("Custom slices")
                    Spacer()
                    Button("Add custom slice") {
                        editingSlice = nil
                        editorIsPresented = true
                    }
                    .controlSize(.small)
                }
            }
        }
        .formStyle(.grouped)
        .animation(reduceMotion ? nil : .snappy(duration: 0.3), value: kind)
        .sheet(isPresented: $editorIsPresented) {
            CustomSliceEditor(slice: editingSlice) { slice in
                if settings.customSlices.contains(where: { $0.id == slice.id }) {
                    settings.updateCustomSlice(slice)
                } else {
                    settings.addCustomSlice(slice)
                    if slice.rings.contains(kind), !ids.contains(slice.id) {
                        var next = ids
                        next.append(slice.id)
                        settings.setLayout(next, for: kind)
                    }
                }
                CustomIconProvider.fetchWebsiteIconIfNeeded(for: slice)
            }
        }
    }

    private var addSliceMenu: some View {
        Menu("Add slice") {
            let missing = catalogue.filter { item in !ids.contains(item.id) }
            if missing.isEmpty {
                Text("Everything is already in this ring")
            } else {
                ForEach(missing, id: \.id) { item in
                    Button(item.title) {
                        var next = ids
                        next.append(item.id)
                        animated { settings.setLayout(next, for: kind) }
                    }
                }
            }
        }
    }
}

struct SliceLayoutList: View {
    private static let rowHeight: CGFloat = 38
    @Binding var ids: [String]
    let catalogue: [RingItem]
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        List {
            ForEach(ids, id: \.self) { id in
                let item = catalogue.first { $0.id == id }
                HStack(spacing: 10) {
                    Image(systemName: item?.symbol ?? "questionmark.circle")
                        .frame(width: 22)
                    Text(item?.title ?? id)
                    if item == nil {
                        Text("Not available yet")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    button("chevron.up", "Move up") { move(id, by: -1) }
                        .disabled(id == ids.first)
                    button("chevron.down", "Move down") { move(id, by: 1) }
                        .disabled(id == ids.last)
                    button("minus.circle", "Remove") { animated { ids.removeAll { $0 == id } } }
                }
                .frame(height: Self.rowHeight)
                .listRowInsets(EdgeInsets(top: 0, leading: 10, bottom: 0, trailing: 10))
                .listRowBackground(Color.clear)
                .accessibilityElement(children: .contain)
            }
            .onMove { source, destination in
                ids.move(fromOffsets: source, toOffset: destination)
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .scrollDisabled(true)
        .environment(\.defaultMinListRowHeight, Self.rowHeight)
        .frame(height: max(1, CGFloat(ids.count)) * Self.rowHeight)
    }

    private func button(_ symbol: String, _ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: symbol).frame(width: 20, height: 20).contentShape(Rectangle()) }
            .buttonStyle(.borderless)
            .help(title)
            .accessibilityLabel(title)
    }

    private func animated(_ change: () -> Void) {
        withAnimation(reduceMotion ? nil : .snappy(duration: 0.25), change)
    }

    private func move(_ id: String, by delta: Int) {
        guard let index = ids.firstIndex(of: id), ids.indices.contains(index + delta) else { return }
        animated { ids.swapAt(index, index + delta) }
    }
}

struct CustomSliceEditor: View {
    @Environment(\.dismiss) private var dismiss
    @State private var title: String
    @State private var kind: CustomSliceKind
    @State private var payload: String
    @State private var rings: Set<RingKind>
    private let existingID: String?
    private let onSave: (CustomSlice) -> Void

    init(slice: CustomSlice?, onSave: @escaping (CustomSlice) -> Void) {
        existingID = slice?.id
        _title = State(initialValue: slice?.title ?? "")
        _kind = State(initialValue: slice?.kind ?? .app)
        _payload = State(initialValue: slice?.payload ?? "")
        _rings = State(initialValue: slice?.rings ?? [.starter])
        self.onSave = onSave
    }

    private var valid: Bool {
        guard !title.trimmingCharacters(in: .whitespaces).isEmpty, !payload.isEmpty, !rings.isEmpty else { return false }
        if kind == .website {
            guard let url = URL(string: payload), url.scheme?.lowercased() == "https", url.host != nil else { return false }
        }
        if kind == .app || kind == .folder {
            var isDirectory: ObjCBool = false
            guard FileManager.default.fileExists(atPath: payload, isDirectory: &isDirectory) else { return false }
            if kind == .app { guard isDirectory.boolValue, payload.hasSuffix(".app") else { return false } }
            if kind == .folder { guard isDirectory.boolValue else { return false } }
        }
        return true
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(existingID == nil ? "Add custom slice" : "Edit custom slice")
                .font(.title2.weight(.semibold))
            Form {
                TextField("Name", text: $title)
                    .textFieldStyle(.roundedBorder)
                Picker("Type", selection: $kind) {
                    ForEach(CustomSliceKind.allCases) { Text($0.title).tag($0) }
                }
                HStack {
                    TextField(payloadLabel, text: $payload)
                        .textFieldStyle(.roundedBorder)
                    if kind == .app || kind == .folder {
                        Button("Choose") { choosePayload() }
                    }
                }
                if kind == .website, !payload.isEmpty, !valid {
                    Text("Use a complete https address.")
                        .font(.caption)
                        .foregroundStyle(.orange)
                }
                if kind == .shortcut {
                    Text("Use the Shortcut's exact name in the Shortcuts app.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                VStack(alignment: .leading, spacing: 8) {
                    Text("Rings")
                    HStack {
                        ForEach(RingKind.allCases) { ring in
                            Toggle(ring.title, isOn: binding(for: ring))
                                .toggleStyle(.checkbox)
                        }
                    }
                }
            }
            .formStyle(.grouped)
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }
                Button(existingID == nil ? "Add slice" : "Save slice") {
                    onSave(CustomSlice(id: existingID ?? "custom.\(UUID().uuidString.lowercased())", title: title.trimmingCharacters(in: .whitespaces), kind: kind, payload: payload, rings: rings))
                    dismiss()
                }
                .buttonStyle(.borderedProminent)
                .disabled(!valid)
            }
        }
        .padding(20)
        .frame(width: 560, height: 430)
    }

    private var payloadLabel: String {
        switch kind {
        case .app: "App"
        case .website: "https address"
        case .folder: "Folder"
        case .shortcut: "Shortcut name"
        }
    }

    private func binding(for ring: RingKind) -> Binding<Bool> {
        Binding(
            get: { rings.contains(ring) },
            set: { enabled in
                if enabled { rings.insert(ring) } else { rings.remove(ring) }
            }
        )
    }

    private func choosePayload() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = kind == .app
        panel.canChooseDirectories = kind == .folder
        panel.allowsMultipleSelection = false
        if kind == .app { panel.allowedContentTypes = [.application] }
        if panel.runModal() == .OK, let url = panel.url {
            payload = url.path
            if title.isEmpty { title = url.deletingPathExtension().lastPathComponent }
        }
    }
}
