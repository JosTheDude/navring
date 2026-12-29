import AppKit

enum CustomSliceFactory {
    @MainActor static func items() -> [RingItem] {
        RingSettings.shared.customSlices.map(item(for:))
    }

    @MainActor static func item(for slice: CustomSlice) -> RingItem {
        RingItem(
            id: slice.id,
            title: slice.title,
            symbol: slice.kind.symbol,
            rings: slice.rings,
            run: { context in run(slice, context: context) }
        )
    }

    @MainActor private static func run(_ slice: CustomSlice, context: RingContext) {
        switch slice.kind {
        case .app:
            openApp(slice, context: context)
        case .website:
            openWebsite(slice)
        case .folder:
            openOrCopyToFolder(slice, context: context)
        case .shortcut:
            runShortcut(slice, context: context)
        }
    }

    @MainActor private static func openApp(_ slice: CustomSlice, context: RingContext) {
        let appURL = URL(fileURLWithPath: slice.payload)
        guard FileManager.default.fileExists(atPath: appURL.path) else {
            Jobs.fail("The app no longer exists at \(slice.payload).")
            return
        }
        let configuration = NSWorkspace.OpenConfiguration()
        if context.urls.isEmpty {
            NSWorkspace.shared.openApplication(at: appURL, configuration: configuration) { _, error in
                if let error { Task { @MainActor in Jobs.fail(error.localizedDescription) } }
            }
        } else {
            NSWorkspace.shared.open(context.urls, withApplicationAt: appURL, configuration: configuration) { _, error in
                if let error { Task { @MainActor in Jobs.fail(error.localizedDescription) } }
            }
        }
    }

    @MainActor private static func openWebsite(_ slice: CustomSlice) {
        guard let url = URL(string: slice.payload), url.scheme?.lowercased() == "https" else {
            Jobs.fail("Website slices need an https address.")
            return
        }
        NSWorkspace.shared.open(url)
    }

    @MainActor private static func openOrCopyToFolder(_ slice: CustomSlice, context: RingContext) {
        let folder = URL(fileURLWithPath: slice.payload)
        var isFolder: ObjCBool = false
        guard FileManager.default.fileExists(atPath: folder.path, isDirectory: &isFolder), isFolder.boolValue else {
            Jobs.fail("The folder no longer exists at \(slice.payload).")
            return
        }
        guard !context.urls.isEmpty else {
            NSWorkspace.shared.open(folder)
            return
        }
        let name = folder.lastPathComponent
        Jobs.run("Copy to \(name)") { progress in
            try await Jobs.batch(context.urls, progress: progress, message: { $0 == 1 ? "Copied 1 item to \(name)" : "Copied \($0) items to \(name)" }) { source, _ in
                let destination = Output.free(in: folder, base: source.deletingPathExtension().lastPathComponent, ext: source.pathExtension)
                try FileManager.default.copyItem(at: source, to: destination)
                return destination
            }
        }
    }

    static func shortcutArguments(name: String, urls: [URL]) -> [String] {
        ["run", name] + urls.flatMap { ["--input-path", $0.path] }
    }

    @MainActor private static func runShortcut(_ slice: CustomSlice, context: RingContext) {
        Jobs.run("Run \(slice.title)") { _ in
            let result = try await ProcessCommandRunner().run("/usr/bin/shortcuts", shortcutArguments(name: slice.payload, urls: context.urls))
            guard result.status == 0 else {
                throw ToolError(SystemCommandError.message(result, fallback: "The shortcut did not finish."))
            }
            return JobResult(message: "Shortcut finished", detail: slice.payload)
        }
    }
}
