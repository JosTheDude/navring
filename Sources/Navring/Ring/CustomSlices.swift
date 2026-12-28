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
        Jobs.run("Copy to \(folder.lastPathComponent)") { _ in
            var copied: [URL] = []
            for source in context.urls {
                let destination = Output.free(in: folder, base: source.deletingPathExtension().lastPathComponent, ext: source.pathExtension)
                try FileManager.default.copyItem(at: source, to: destination)
                copied.append(destination)
            }
            return JobResult(
                message: copied.count == 1 ? "Copied 1 item" : "Copied \(copied.count) items",
                detail: folder.path,
                urls: copied
            )
        }
    }

    @MainActor private static func runShortcut(_ slice: CustomSlice, context: RingContext) {
        Jobs.run("Run \(slice.title)") { _ in
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/shortcuts")
            process.arguments = ["run", slice.payload] + context.urls.map(\.path)
            let errorPipe = Pipe()
            process.standardError = errorPipe
            try process.run()
            process.waitUntilExit()
            guard process.terminationStatus == 0 else {
                let message = String(data: errorPipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8)?
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                throw ToolError(message.flatMap { $0.isEmpty ? nil : $0 } ?? "The shortcut did not finish.")
            }
            return JobResult(message: "Shortcut finished", detail: slice.payload)
        }
    }
}
