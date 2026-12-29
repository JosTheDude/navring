import AppKit
import SwiftUI

enum ScreenshotKind: String, CaseIterable {
    case area, window, screen

    var title: String {
        switch self {
        case .area: "Area"
        case .window: "Window"
        case .screen: "Screen"
        }
    }

    var arguments: [String] {
        switch self {
        case .area: ["-i", "-x"]
        case .window: ["-w", "-x"]
        case .screen: ["-x"]
        }
    }
}

enum ScreenshotFolder {
    static func resolve(fileManager: FileManager = .default,
                        defaults: UserDefaults? = UserDefaults(suiteName: "com.apple.screencapture")) -> URL {
        let configured = defaults?.string(forKey: "location")?.trimmingCharacters(in: .whitespacesAndNewlines)
        let path: String
        if let configured, !configured.isEmpty {
            path = configured
        } else {
            path = fileManager.homeDirectoryForCurrentUser.appendingPathComponent("Desktop").path
        }
        return URL(fileURLWithPath: (path as NSString).expandingTildeInPath, isDirectory: true)
    }
}

struct Screenshotter: Sendable {
    var runner: any CommandRunning = ProcessCommandRunner()

    func capture(_ kind: ScreenshotKind, into folder: URL, now: Date = Date()) async throws -> URL? {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd 'at' HH.mm.ss"
        let base = "Screen Shot \(formatter.string(from: now))"
        let destination = Output.free(in: folder, base: base, ext: "png")
        let captureTemp = Output.temporary(ext: "png")
        defer { try? FileManager.default.removeItem(at: captureTemp) }
        let result = try await runner.run("/usr/sbin/screencapture", kind.arguments + [captureTemp.path])
        // Pressing Escape can also give a non-zero status, but then there is nothing on stderr
        guard result.status == 0 || result.stderr.isEmpty else {
            throw ToolError(SystemCommandError.message(result, fallback: "screencapture did not finish."))
        }
        guard FileManager.default.fileExists(atPath: captureTemp.path),
              let size = try? FileManager.default.attributesOfItem(atPath: captureTemp.path)[.size] as? NSNumber,
              size.intValue > 0 else { return nil }
        try await Output.write(to: destination) { staging in
            try FileManager.default.moveItem(at: captureTemp, to: staging)
        }
        return destination
    }
}

@MainActor enum ScreenshotAction {
    static func take(_ kind: ScreenshotKind) {
        Jobs.run("Taking screenshot") { _ in
            let folder = ScreenshotFolder.resolve()
            guard let url = try await Screenshotter().capture(kind, into: folder) else {
                return JobResult(message: "Screenshot cancelled")
            }
            await MainActor.run { ScreenshotResultController.shared.show(url) }
            return JobResult(message: "Screenshot saved", urls: [url])
        }
    }
}

@MainActor final class ScreenshotResultController {
    static let shared = ScreenshotResultController()
    private var panel: KeyPanel?

    func show(_ url: URL) {
        panel?.close()
        let panel = KeyPanel(contentRect: NSRect(x: 0, y: 0, width: 360, height: 210),
                             styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isReleasedWhenClosed = false
        panel.onEscape = { $0.close() }
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.level = .floating
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        panel.contentView = NSHostingView(rootView: ScreenshotResultCard(url: url) { [weak panel] in panel?.close() })
        if let frame = (NSScreen.main ?? NSScreen.screens.first)?.visibleFrame {
            panel.setFrameOrigin(NSPoint(x: frame.maxX - 376, y: frame.minY + 104))
        }
        panel.orderFrontRegardless()
        panel.makeKey()
        self.panel = panel
    }
}

struct ScreenshotResultCard: View {
    let url: URL
    let close: () -> Void

    var body: some View {
        HStack(spacing: 14) {
            if let image = NSImage(contentsOf: url) {
                Image(nsImage: image)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
                    .frame(width: 130, height: 118)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .accessibilityLabel("Screenshot preview")
            }
            VStack(alignment: .leading, spacing: 8) {
                Text("Screenshot saved").font(.headline)
                Text(url.lastPathComponent).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                HStack {
                    Button("Annotate") { Registry.run("image.annotate", urls: [url]); close() }
                    Button("Share safely") { Registry.run("image.shareSafely", urls: [url]); close() }
                }
                HStack {
                    Button("Show") { NSWorkspace.shared.activateFileViewerSelecting([url]); close() }
                    Button("Close", action: close)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(14)
        .frame(width: 360, height: 150)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(.white.opacity(0.14)))
        .onExitCommand(perform: close)
        .accessibilityElement(children: .contain)
    }
}
