import SwiftUI

struct RenameView: View {
    let urls: [URL]
    @Environment(\.closeTool) private var close
    @State private var pattern: String
    @State private var plans: [RenamePlan] = []
    @State private var error: String?

    init(urls: [URL], pattern: String? = nil) {
        self.urls = urls
        let initial = pattern ?? (urls.count == 1 ? urls[0].lastPathComponent : "{name} {n}.{ext}")
        _pattern = State(initialValue: initial)
    }

    var body: some View {
        ToolLayout {
            Group {
                if plans.isEmpty {
                    ContentUnavailableView("Nothing to rename", systemImage: "pencil", description: Text(error ?? "The pattern makes the same names."))
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    List {
                        ForEach(plans, id: \.source) { plan in
                            HStack(spacing: 10) {
                                Image(systemName: "doc")
                                    .foregroundStyle(.secondary)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(plan.source.lastPathComponent).font(.callout)
                                    Text(plan.target.lastPathComponent).font(.callout.weight(.semibold)).foregroundStyle(.primary)
                                }
                                Spacer()
                                Image(systemName: "arrow.right").foregroundStyle(.secondary)
                            }
                            .accessibilityLabel("Rename \(plan.source.lastPathComponent) to \(plan.target.lastPathComponent)")
                        }
                    }
                    .scrollContentBackground(.hidden)
                }
            }
        } controls: {
            VStack(alignment: .leading, spacing: 6) {
                Text(urls.count == 1 ? "New name" : "Batch pattern").font(.headline)
                TextField("New name or pattern", text: $pattern)
                    .textFieldStyle(.roundedBorder)
                    .accessibilityLabel("New name or pattern")
                Text(urls.count == 1 ? "Type the full new name, including its extension." : "Use {name}, {ext} and {n}. The extension is kept unless {ext} is in the pattern.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if let error { Text(error).font(.caption).foregroundStyle(.orange) }
            }
        } actions: {
            Button("Cancel") { close() }
            Button(plans.count == 1 ? "Rename" : "Rename \(plans.count) files") { apply() }
                .keyboardShortcut(.defaultAction)
                .disabled(plans.isEmpty)
        }
        .onExitCommand { close() }
        .onAppear(perform: update)
        .onChange(of: pattern) { update() }
    }

    private func update() {
        do {
            plans = try RenameEngine.plan(urls, pattern: pattern)
            error = nil
        } catch {
            plans = []
            self.error = error.localizedDescription
        }
    }

    private func apply() {
        let finalPlans = plans
        close()
        Jobs.run("Rename files") { _ in
            let outcome = try RenameEngine.apply(finalPlans)
            return JobResult(message: outcome.outputs.count == 1 ? "Renamed 1 file" : "Renamed \(outcome.outputs.count) files",
                             detail: outcome.detail,
                             urls: outcome.outputs,
                             undo: Undoer.closure(for: outcome.undoEntries))
        }
    }
}

struct FileInfoView: View {
    let info: FileInfo

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 14) {
                Image(nsImage: NSWorkspace.shared.icon(forFile: info.url.path))
                    .resizable()
                    .frame(width: 52, height: 52)
                VStack(alignment: .leading, spacing: 4) {
                    Text(info.url.lastPathComponent).font(.title3.weight(.semibold))
                    Text(info.url.deletingLastPathComponent().path).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer()
            }
            Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 18, verticalSpacing: 10) {
                GridRow { label("Kind"); value(info.kind) }
                GridRow { label("Size"); value(info.size.byteCountString) }
                if let dimensions = info.dimensions {
                    GridRow { label("Dimensions"); value("\(Int(dimensions.width)) × \(Int(dimensions.height))") }
                }
                if let created = info.created {
                    GridRow { label("Created"); value(created.formatted(date: .abbreviated, time: .shortened)) }
                }
                if let modified = info.modified {
                    GridRow { label("Modified"); value(modified.formatted(date: .abbreviated, time: .shortened)) }
                }
                if let sha256 = info.sha256 {
                    GridRow {
                        label("SHA-256")
                        Text(sha256).font(.system(.caption, design: .monospaced)).textSelection(.enabled).lineLimit(3)
                    }
                }
            }
            Spacer(minLength: 0)
        }
        .padding(22)
    }

    private func label(_ text: String) -> some View {
        Text(text).foregroundStyle(.secondary).gridColumnAlignment(.trailing)
    }

    private func value(_ text: String) -> some View {
        Text(text).textSelection(.enabled)
    }
}


struct InfoWindowView: View {
    let urls: [URL]
    @Environment(\.closeTool) private var close
    @State private var infos: [FileInfo] = []
    @State private var error: String?
    @State private var loading = true

    var body: some View {
        Group {
            if loading {
                ProgressView("Reading file information…").frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let error {
                ContentUnavailableView("Could not read info", systemImage: "exclamationmark.triangle", description: Text(error))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if infos.count == 1, let info = infos.first {
                FileInfoView(info: info)
            } else {
                List(infos, id: \.url) { info in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(info.url.lastPathComponent).font(.headline)
                        Text("\(info.kind) — \(info.size.byteCountString)").font(.caption).foregroundStyle(.secondary)
                        if let hash = info.sha256 {
                            Text(hash).font(.system(.caption2, design: .monospaced)).foregroundStyle(.secondary).lineLimit(2)
                        }
                    }
                    .padding(.vertical, 4)
                }
                .scrollContentBackground(.hidden)
            }
        }
        .onExitCommand { close() }
        .task { await load() }
    }

    private func load() async {
        let urls = self.urls
        do {
            infos = try await Task.detached {
                var result: [FileInfo] = []
                for url in urls {
                    try Task.checkCancellation()
                    result.append(try await FileInfoEngine.info(for: url))
                }
                return result
            }.value
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
        loading = false
    }
}

struct OrganizeView: View {
    let folder: URL
    let previewMoves: [OrganizeMove]?
    @Environment(\.closeTool) private var close
    @State private var moves: [OrganizeMove]
    @State private var error: String?
    @State private var loading: Bool

    init(folder: URL, previewMoves: [OrganizeMove]? = nil) {
        self.folder = folder
        self.previewMoves = previewMoves
        _moves = State(initialValue: previewMoves ?? [])
        _loading = State(initialValue: previewMoves == nil)
    }

    var body: some View {
        ToolLayout {
            Group {
                if loading {
                    ProgressView("Reading folder…").frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if moves.isEmpty {
                    ContentUnavailableView("Nothing to organize",
                                           systemImage: "tray",
                                           description: Text(error ?? "Loose files in this folder are already tidy."))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    List {
                        ForEach(OrganizeCategory.allCases, id: \.self) { category in
                            let categoryMoves = moves.filter { $0.category == category }
                            if !categoryMoves.isEmpty {
                                Section("\(category.rawValue) — \(categoryMoves.count)") {
                                    ForEach(categoryMoves, id: \.source) { move in
                                        HStack {
                                            Text(move.source.lastPathComponent).lineLimit(1)
                                            Spacer()
                                            Image(systemName: "arrow.right").foregroundStyle(.secondary)
                                            Text(move.target.lastPathComponent).foregroundStyle(.secondary).lineLimit(1)
                                        }
                                        .accessibilityLabel("Move \(move.source.lastPathComponent) to \(category.rawValue)")
                                    }
                                }
                            }
                        }
                    }
                    .scrollContentBackground(.hidden)
                }
            }
        } controls: {
            VStack(alignment: .leading, spacing: 4) {
                Text(folder.lastPathComponent).font(.headline)
                Text("Folders and hidden files stay where they are. Only the files shown here move.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if let error, !moves.isEmpty { Text(error).font(.caption).foregroundStyle(.orange) }
            }
        } actions: {
            Button("Cancel") { close() }
            Button("Organize \(moves.count) files") { apply() }
                .keyboardShortcut(.defaultAction)
                .disabled(moves.isEmpty || loading)
        }
        .onExitCommand { close() }
        .task { await load() }
    }

    private func load() async {
        guard previewMoves == nil else { return }
        let folder = self.folder
        do {
            let home = FileManager.default.homeDirectoryForCurrentUser
            moves = try await Task.detached { try OrganizeEngine.scan(folder: folder, home: home) }.value
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
        loading = false
    }

    private func apply() {
        let finalMoves = moves
        let folder = self.folder
        close()
        Jobs.run("Organize folder") { progress in
            let outcome = try OrganizeEngine.apply(finalMoves, folder: folder, home: FileManager.default.homeDirectoryForCurrentUser)
            progress(1)
            return JobResult(message: "Organized \(outcome.outputs.count) files",
                             detail: outcome.detail,
                             urls: outcome.outputs,
                             undo: Undoer.closure(for: outcome.undoEntries))
        }
    }
}

@MainActor final class UninstallModel: ObservableObject {
    @Published var scan: UninstallScan?
    @Published var candidates: [SupportCandidate] = []
    @Published var error: String?
    @Published var loading = true
    @Published var runningApp: NSRunningApplication?
    let appURL: URL
    private let preview: UninstallScan?

    init(appURL: URL, preview: UninstallScan? = nil) {
        self.appURL = appURL
        self.preview = preview
        if let preview {
            scan = preview
            candidates = preview.candidates
            loading = false
        }
    }

    func scanNow() async {
        guard preview == nil else { return }
        loading = true
        error = nil
        runningApp = nil
        let app = appURL
        do {
            let identity = try await Task.detached { try AppIdentityReader.identity(for: app) }.value
            if let running = NSWorkspace.shared.runningApplications.first(where: { $0.bundleIdentifier == identity.bundleID }) {
                runningApp = running
                error = "Quit \(identity.name) before uninstalling it."
                loading = false
                return
            }
            let home = FileManager.default.homeDirectoryForCurrentUser
            let runningIDs = Set(NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier))
            let registered = NSWorkspace.shared.urlsForApplications(withBundleIdentifier: identity.bundleID).filter { !$0.path.contains("/.Trash/") }
            let result = try await Task.detached {
                let installed = LeftoversEngine.installedIdentities(applicationsRoots: LeftoversEngine.applicationsRoots(home: home))
                return try UninstallEngine.inspect(appAt: app,
                                                   home: home,
                                                   runningBundleIDs: runningIDs,
                                                   installedBundleIDs: Set(installed.map(\.bundleID)),
                                                   installedCopies: registered + installed.filter { $0.bundleID == identity.bundleID }.compactMap(\.url))
            }.value
            scan = result
            candidates = result.candidates
        } catch {
            self.error = error.localizedDescription
        }
        loading = false
    }

    func quitAndScan() async {
        runningApp?.terminate()
        let app = runningApp
        for _ in 0..<30 {
            if app?.isTerminated != false { break }
            try? await Task.sleep(for: .milliseconds(200))
        }
        await scanNow()
    }
}

struct UninstallView: View {
    @StateObject private var model: UninstallModel
    @Environment(\.closeTool) private var close

    init(appURL: URL, preview: UninstallScan? = nil) {
        _model = StateObject(wrappedValue: UninstallModel(appURL: appURL, preview: preview))
    }

    var body: some View {
        ToolLayout {
            Group {
                if model.loading {
                    ProgressView("Finding app data…").frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if model.candidates.isEmpty {
                    ContentUnavailableView("Nothing found", systemImage: "checkmark.shield", description: Text(model.error ?? "No support files matched this app."))
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    List {
                        ForEach($model.candidates) { $candidate in
                            Toggle(isOn: $candidate.included) {
                                HStack(spacing: 10) {
                                    Image(systemName: candidate.kind == .app ? "app.fill" : "folder")
                                        .foregroundStyle(.secondary)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(candidate.url.lastPathComponent).font(.callout.weight(.medium))
                                        Text(candidate.reason).font(.caption).foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    Text(candidate.size.byteCountString).font(.caption).foregroundStyle(.secondary)
                                }
                            }
                            .toggleStyle(.checkbox)
                            .help(candidate.url.path)
                            .accessibilityLabel("Delete \(candidate.url.lastPathComponent)")
                        }
                    }
                    .scrollContentBackground(.hidden)
                }
            }
        } controls: {
            VStack(alignment: .leading, spacing: 4) {
                Text(model.scan?.identity.name ?? model.appURL.deletingPathExtension().lastPathComponent).font(.headline)
                Text("Anything that might belong to another app starts unticked. Ticked items move to the Trash, never away for good.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if let error = model.error { Text(error).font(.caption).foregroundStyle(.orange) }
            }
        } actions: {
            Button("Cancel") { close() }
            if model.runningApp != nil {
                Button("Quit app and scan again") {
                    Task { await model.quitAndScan() }
                }
            }
            Button("Trash ticked items") { trash() }
                .keyboardShortcut(.defaultAction)
                .disabled(model.loading || model.runningApp != nil || !model.candidates.contains(where: \.included))
        }
        .onExitCommand { close() }
        .task { await model.scanNow() }
    }

    private func trash() {
        guard let scan = model.scan else { return }
        let candidates = model.candidates
        close()
        Jobs.run("Uninstall \(scan.identity.name)") { _ in
            let outcome = try UninstallEngine.trash(scan,
                                                    candidates: candidates,
                                                    home: FileManager.default.homeDirectoryForCurrentUser,
                                                    runningBundleIDs: { Set(NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier)) })
            return JobResult(message: "Moved \(outcome.outputs.count) items to the Trash",
                             detail: outcome.detail,
                             urls: outcome.outputs,
                             undo: Undoer.closure(for: outcome.undoEntries))
        }
    }
}

struct LeftoversView: View {
    let preview: [SupportCandidate]?
    @Environment(\.closeTool) private var close
    @State private var candidates: [SupportCandidate]
    @State private var error: String?
    @State private var loading: Bool

    init(preview: [SupportCandidate]? = nil) {
        self.preview = preview
        _candidates = State(initialValue: preview ?? [])
        _loading = State(initialValue: preview == nil)
    }

    var body: some View {
        ToolLayout {
            Group {
                if loading {
                    ProgressView("Looking for leftovers…").frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if candidates.isEmpty {
                    ContentUnavailableView("No leftovers found", systemImage: "checkmark.circle", description: Text(error ?? "Support files here belong to installed apps."))
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    List {
                        ForEach($candidates) { $candidate in
                            Toggle(isOn: $candidate.included) {
                                HStack(spacing: 10) {
                                    Image(systemName: "questionmark.folder").foregroundStyle(.secondary)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(candidate.url.lastPathComponent).font(.callout.weight(.medium))
                                        Text(candidate.reason).font(.caption).foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    Text(candidate.size.byteCountString).font(.caption).foregroundStyle(.secondary)
                                }
                            }
                            .toggleStyle(.checkbox)
                            .help(candidate.url.path)
                        }
                    }
                    .scrollContentBackground(.hidden)
                }
            }
        } controls: {
            VStack(alignment: .leading, spacing: 4) {
                Text("App leftovers").font(.headline)
                Text("Everything starts unticked. Check names carefully before moving anything to the Trash.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if let error { Text(error).font(.caption).foregroundStyle(.orange) }
            }
        } actions: {
            Button("Cancel") { close() }
            Button("Trash ticked items") { trash() }
                .keyboardShortcut(.defaultAction)
                .disabled(loading || !candidates.contains(where: \.included))
        }
        .onExitCommand { close() }
        .task { await load() }
    }

    private func load() async {
        guard preview == nil else { return }
        let home = FileManager.default.homeDirectoryForCurrentUser
        let roots = LeftoversEngine.applicationsRoots(home: home)
        do {
            candidates = try await Task.detached { try LeftoversEngine.scan(home: home, applicationsRoots: roots) }.value
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
        loading = false
    }

    private func trash() {
        let selected = candidates
        close()
        Jobs.run("Remove app leftovers") { _ in
            let outcome = try LeftoversEngine.trash(selected, home: FileManager.default.homeDirectoryForCurrentUser)
            return JobResult(message: "Moved \(outcome.outputs.count) items to the Trash",
                             detail: outcome.detail,
                             urls: outcome.outputs,
                             undo: Undoer.closure(for: outcome.undoEntries))
        }
    }
}

struct FilesSettingsView: View {
    @State private var favorites: [URL]
    private let previewFavorites: [URL]?

    init(previewFavorites: [URL]? = nil) {
        self.previewFavorites = previewFavorites
        _favorites = State(initialValue: previewFavorites ?? [])
    }

    var body: some View {
        Form {
            Section("Favorite folders") {
                if favorites.isEmpty {
                    Text("No favorite folders yet.").foregroundStyle(.secondary)
                } else {
                    ForEach(favorites, id: \.path) { folder in
                        HStack {
                            Image(systemName: "star.fill").foregroundStyle(.yellow)
                            Text(folder.path).lineLimit(1).truncationMode(.middle)
                            Spacer()
                            Button("Remove") {
                                favorites.removeAll { $0 == folder }
                                FolderMemory.setFavorites(favorites)
                            }
                        }
                    }
                }
                Button("Add folder…") { chooseFolder() }
            }
            Section {
                Text("Favorite and recent folders appear as children of Move to and Copy to.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .padding()
        .onAppear {
            if let previewFavorites { favorites = previewFavorites }
            else { favorites = FolderMemory.favorites() }
        }
    }

    private func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.prompt = "Add favorite"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        if !favorites.contains(url) { favorites.append(url) }
        FolderMemory.setFavorites(favorites)
    }
}
