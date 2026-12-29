import AppKit
import SwiftUI
import UniformTypeIdentifiers

@MainActor enum SettingsWindowController {
    private static var window: NSWindow?

    static func open() {
        if let window {
            NSApp.activate(ignoringOtherApps: true)
            window.makeKeyAndOrderFront(nil)
            return
        }
        let size = CGSize(width: 900, height: 600)
        let window = ToolWindow.make("Navring settings", size: size, resizable: true, SettingsRootView())
        window.styleMask.insert(.miniaturizable)
        window.contentMinSize = CGSize(width: 760, height: 500)
        self.window = window
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }
}

struct SettingsRootView: View {
    private let panes = Registry.modules.flatMap { $0.settings }
    @State private var selection: String?

    init() {
        let first = Registry.modules.flatMap { $0.settings }.first?.id
        _selection = State(initialValue: first)
    }

    var body: some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 6) {
                Text("Navring")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.9))
                    .padding(.horizontal, 10)
                    .padding(.bottom, 10)
                ForEach(panes) { pane in
                    Button {
                        selection = pane.id
                    } label: {
                        Label(pane.title, systemImage: pane.symbol)
                            .font(.system(size: 13, weight: selection == pane.id ? .semibold : .regular))
                            .foregroundStyle(.white.opacity(selection == pane.id ? 0.95 : 0.72))
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 7)
                            .background(
                                selection == pane.id ? Color.white.opacity(0.13) : Color.clear,
                                in: RoundedRectangle(cornerRadius: 8, style: .continuous)
                            )
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(pane.title)
                }
                Spacer()
            }
            .padding(12)
            .frame(width: 205)
            .background(Color(white: 0.105))

            Rectangle()
                .fill(.white.opacity(0.08))
                .frame(width: 0.7)

            Group {
                if let pane = panes.first(where: { $0.id == selection }) {
                    pane.view()
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                } else {
                    ContentUnavailableView("No settings", systemImage: "slider.horizontal.3", description: Text("Modules can add settings panes here."))
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color(white: 0.13))
        }
        .foregroundStyle(.white.opacity(0.92))
        .preferredColorScheme(.dark)
    }
}

struct GeneralSettingsView: View {
    @ObservedObject private var settings = RingSettings.shared
    @State private var launchAtLogin = LaunchAtLogin.isEnabled
    @State private var launchError: String?
    @State private var accessibilityTrusted = PermissionStatus.accessibilityTrusted

    var body: some View {
        Form {
            Section("General") {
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
            }

            Section("Opening a ring") {
                shortcutRow("Drag ring", .drag, "Hold while dragging a file.")
                shortcutRow("Starter ring", .starter, "Hold with nothing dragged.")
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
                        Slider(value: $settings.holdDelay, in: 0.3...1.2, step: 0.05)
                            .accessibilityLabel("Hold delay")
                            .accessibilityValue("\(settings.holdDelay.formatted(.number.precision(.fractionLength(2)))) seconds")
                        Text("1.2").font(.caption).foregroundStyle(.secondary)
                    }
                }
            }

            Section("Permissions") {
                HStack(spacing: 10) {
                    Image(systemName: accessibilityTrusted ? "checkmark.shield" : "exclamationmark.shield")
                        .foregroundStyle(accessibilityTrusted ? .green : .orange)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(accessibilityTrusted ? "Accessibility access is on" : "Accessibility access is off")
                        Text("The ring works without it using a low-rate poll. Access makes modifier and key detection immediate.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    if !accessibilityTrusted {
                        Button("Grant access") {
                            PermissionStatus.promptForAccessibility()
                            refreshPermissionSoon()
                        }
                    }
                    Button("Refresh") { accessibilityTrusted = PermissionStatus.accessibilityTrusted }
                }
            }
        }
        .formStyle(.grouped)
        .padding()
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

    private func refreshPermissionSoon() {
        Task {
            try? await Task.sleep(for: .seconds(1))
            accessibilityTrusted = PermissionStatus.accessibilityTrusted
        }
    }
}

struct LookSettingsView: View {
    @AppStorage("look.style") private var style = RingStyle.ring
    @AppStorage("look.material") private var material = RingMaterial.frosted
    @AppStorage("look.accent") private var accentHex = "#F5F5F7"
    @ObservedObject private var settings = RingSettings.shared

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                HStack(alignment: .top, spacing: 24) {
                    VStack(alignment: .leading, spacing: 16) {
                        Picker("Style", selection: $style) {
                            ForEach(RingStyle.allCases, id: \.self) { Text($0.rawValue.capitalized).tag($0) }
                        }
                        .pickerStyle(.segmented)

                        Picker("Material", selection: $material) {
                            ForEach(RingMaterial.allCases, id: \.self) { Text($0.rawValue.capitalized).tag($0) }
                        }
                        .pickerStyle(.segmented)

                        Toggle("Show slice labels", isOn: $settings.showsLabels)

                        VStack(alignment: .leading, spacing: 8) {
                            Text("Accent")
                            HStack(spacing: 8) {
                                ForEach(Look.accents, id: \.hex) { accent in
                                    Button {
                                        accentHex = accent.hex
                                    } label: {
                                        Circle()
                                            .fill(Color(hex: accent.hex) ?? .white)
                                            .frame(width: 24, height: 24)
                                            .overlay(Circle().strokeBorder(.white.opacity(accentHex == accent.hex ? 0.95 : 0.18), lineWidth: accentHex == accent.hex ? 2 : 0.7))
                                    }
                                    .buttonStyle(.plain)
                                    .help(accent.name)
                                    .accessibilityLabel(accent.name)
                                }
                                AccentColorWell(hex: $accentHex)
                                    .frame(width: 34, height: 24)
                                    .accessibilityLabel("Custom accent colour")
                            }
                        }
                    }
                    .frame(width: 310)

                    VStack(alignment: .leading, spacing: 8) {
                        Text("Live preview")
                            .font(.headline)
                        RingOverlayView(
                            state: RingSampleData.state(),
                            style: style,
                            material: material,
                            accent: Color(hex: accentHex) ?? .white,
                            showsLabels: settings.showsLabels,
                            presented: true
                        )
                        .scaleEffect(0.73)
                        .frame(width: 322, height: 322)
                        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(.white.opacity(0.10)))
                    }
                }
            }
            .padding(24)
        }
    }
}

struct AccentColorWell: NSViewRepresentable {
    @Binding var hex: String

    func makeCoordinator() -> Coordinator { Coordinator(hex: $hex) }

    func makeNSView(context: Context) -> NSColorWell {
        let well = NSColorWell()
        well.color = NSColor(hex: hex) ?? .white
        well.target = context.coordinator
        well.action = #selector(Coordinator.changed(_:))
        return well
    }

    func updateNSView(_ well: NSColorWell, context: Context) {
        context.coordinator.hex = $hex
        if well.color.hexString != hex { well.color = NSColor(hex: hex) ?? .white }
    }

    final class Coordinator: NSObject {
        var hex: Binding<String>
        init(hex: Binding<String>) { self.hex = hex }
        @objc func changed(_ sender: NSColorWell) {
            if let value = sender.color.hexString { hex.wrappedValue = value }
        }
    }
}

struct RingsSettingsView: View {
    @ObservedObject private var settings = RingSettings.shared
    @State private var kind = RingKind.starter
    @State private var editingSlice: CustomSlice?
    @State private var editorIsPresented = false

    private var defaultIDs: [String] { Registry.defaultLayout[kind] ?? [] }
    private var ids: [String] { settings.effectiveLayout(for: kind, defaultIDs: defaultIDs) }
    private var catalogue: [RingItem] {
        RingLayoutEngine.flatten(Registry.items).filter { $0.rings.contains(kind) }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                HStack {
                    Picker("Ring", selection: $kind) {
                        ForEach(RingKind.allCases) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    Spacer()
                    Button("Reset ring") { settings.resetLayout(for: kind) }
                        .disabled(settings.layout(for: kind) == nil)
                }

                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("Top-level slices")
                            .font(.headline)
                        Spacer()
                        addSliceMenu
                    }
                    SliceLayoutList(ids: Binding(
                        get: { ids },
                        set: { settings.setLayout($0, for: kind) }
                    ), catalogue: catalogue)
                }

                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("Custom slices")
                            .font(.headline)
                        Spacer()
                        Button("Add custom slice") {
                            editingSlice = nil
                            editorIsPresented = true
                        }
                    }
                    if settings.customSlices.isEmpty {
                        Text("Add an app, website, folder or Shortcut. Custom slices can be placed on any ring.")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .padding(12)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(.quaternary.opacity(0.35), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    } else {
                        ForEach(settings.customSlices) { slice in
                            HStack(spacing: 10) {
                                if let image = CustomIconProvider.image(for: slice) {
                                    Image(nsImage: image)
                                        .resizable()
                                        .frame(width: 20, height: 20)
                                } else {
                                    Image(systemName: slice.kind.symbol)
                                        .frame(width: 20, height: 20)
                                }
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
                                Button("Delete", role: .destructive) { settings.deleteCustomSlice(slice) }
                            }
                            .padding(10)
                            .background(.quaternary.opacity(0.32), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                        }
                    }
                }
            }
            .padding(24)
        }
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
                        settings.setLayout(next, for: kind)
                    }
                }
            }
        }
    }
}

struct SliceLayoutList: View {
    @Binding var ids: [String]
    let catalogue: [RingItem]

    var body: some View {
        List {
            ForEach(Array(ids.enumerated()), id: \.offset) { index, id in
                HStack(spacing: 10) {
                    Image(systemName: item(for: id)?.symbol ?? "questionmark.circle")
                        .frame(width: 20)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(item(for: id)?.title ?? id)
                        if item(for: id) == nil {
                            Text("Not available yet")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    Spacer()
                    Button { move(index, by: -1) } label: { Image(systemName: "chevron.up") }
                        .buttonStyle(.borderless)
                        .disabled(index == 0)
                        .accessibilityLabel("Move up")
                    Button { move(index, by: 1) } label: { Image(systemName: "chevron.down") }
                        .buttonStyle(.borderless)
                        .disabled(index >= ids.count - 1)
                        .accessibilityLabel("Move down")
                    Button("Remove") { ids.remove(at: index) }
                        .controlSize(.small)
                }
                .accessibilityElement(children: .contain)
            }
            .onMove { source, destination in
                ids.move(fromOffsets: source, toOffset: destination)
            }
        }
        .frame(minHeight: 220, maxHeight: 300)
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    private func move(_ index: Int, by delta: Int) {
        let destination = index + delta
        guard ids.indices.contains(index), ids.indices.contains(destination) else { return }
        ids.swapAt(index, destination)
    }

    private func item(for id: String) -> RingItem? {
        catalogue.first { $0.id == id }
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

private extension NSColor {
    convenience init?(hex: String) {
        let digits = hex.hasPrefix("#") ? String(hex.dropFirst()) : hex
        guard digits.count == 6, let number = UInt32(digits, radix: 16) else { return nil }
        self.init(
            srgbRed: CGFloat(number >> 16 & 255) / 255,
            green: CGFloat(number >> 8 & 255) / 255,
            blue: CGFloat(number & 255) / 255,
            alpha: 1
        )
    }

    var hexString: String? {
        guard let rgb = usingColorSpace(.sRGB) else { return nil }
        return String(format: "#%02X%02X%02X", Int((rgb.redComponent * 255).rounded()), Int((rgb.greenComponent * 255).rounded()), Int((rgb.blueComponent * 255).rounded()))
    }
}
