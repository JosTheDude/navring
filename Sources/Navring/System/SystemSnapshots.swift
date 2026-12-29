import AppKit
import SwiftUI


private struct SendableSnapshotView: @unchecked Sendable {
    var view: AnyView
}

private struct SnapshotCommandRunner: CommandRunning {
    func run(_ executable: String, _ arguments: [String]) async throws -> CommandResult {
        CommandResult(status: 0, stdout: "", stderr: "")
    }
}

private struct SnapshotAssertions: PowerAsserting {
    func acquire(reason: String) -> IOPMAssertionID? { 1 }
    func release(_ assertion: IOPMAssertionID) {}
}

@MainActor enum SystemSnapshotSamples {
    static func clipboardStore() -> ClipboardStore {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("navring-clipboard-snapshot-\(UUID().uuidString)")
        let pasteboard = NSPasteboard(name: NSPasteboard.Name("navring-clipboard-snapshot-\(UUID().uuidString)"))
        let store = ClipboardStore(folder: folder, pasteboard: pasteboard, sourceBundleID: { "com.example.editor" })

        pasteboard.clearContents()
        pasteboard.setString("A short note copied from the editor", forType: .string)
        store.captureNow(at: Date().addingTimeInterval(-60))
        if let first = store.entries.first { store.setStarred(true, for: first.id) }

        pasteboard.clearContents()
        pasteboard.setString("https://example.com/design", forType: .string)
        store.captureNow(at: Date().addingTimeInterval(-240))

        if let png = samplePNGData() {
            pasteboard.clearContents()
            pasteboard.setData(png, forType: .png)
            store.captureNow(at: Date().addingTimeInterval(-420))
        }

        pasteboard.clearContents()
        pasteboard.writeObjects([NSColor(srgbRed: 74.0 / 255, green: 144.0 / 255, blue: 217.0 / 255, alpha: 1)])
        store.captureNow(at: Date().addingTimeInterval(-600))
        return store
    }

    static func awakeController() -> AwakeController {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("navring-awake-snapshot-\(UUID().uuidString)")
        let suite = UserDefaults(suiteName: "navring-awake-snapshot-\(UUID().uuidString)") ?? .standard
        return AwakeController(runner: SnapshotCommandRunner(), assertions: SnapshotAssertions(), battery: { BatteryStatus(isOnBattery: false, percent: 100) },
                               thermal: { .nominal }, defaults: suite, supportFolder: folder, initiallyInstalled: true)
    }

    static func screenshotURL() -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("navring-screenshot-snapshot.png")
        if let data = samplePNGData() { try? data.write(to: url) }
        return url
    }

    static func samplePNGData() -> Data? {
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 96, pixelsHigh: 64, bitsPerSample: 8,
                                         samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                         colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return nil }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        NSColor.systemBlue.setFill()
        NSRect(x: 0, y: 0, width: 96, height: 64).fill()
        NSColor.white.setFill()
        NSBezierPath(roundedRect: NSRect(x: 14, y: 14, width: 68, height: 36), xRadius: 8, yRadius: 8).fill()
        NSGraphicsContext.restoreGraphicsState()
        return rep.representation(using: .png, properties: [:])
    }
}


struct FocusOverlaySnapshotView: View {
    var body: some View {
        ZStack {
            LinearGradient(colors: [.indigo, .teal], startPoint: .topLeading, endPoint: .bottomTrailing)
            mockWindow(title: "Notes", width: 280, height: 165)
                .blur(radius: 7)
                .position(x: 180, y: 125)
            mockWindow(title: "Browser", width: 280, height: 145)
                .blur(radius: 7)
                .position(x: 350, y: 205)
            FocusOverlayView()
            mockWindow(title: "Active document", width: 310, height: 165)
                .overlay {
                    Text("The active window stays sharp")
                        .font(.callout.weight(.medium))
                        .padding(.top, 34)
                }
                .position(x: 260, y: 165)
            FocusPill {}
                .frame(maxHeight: .infinity, alignment: .bottom)
        }
        .clipped()
    }

    private func mockWindow(title: String, width: CGFloat, height: CGFloat) -> some View {
        RoundedRectangle(cornerRadius: 10, style: .continuous)
            .fill(.regularMaterial)
            .frame(width: width, height: height)
            .overlay(alignment: .topLeading) {
                VStack(alignment: .leading, spacing: 8) {
                    Text(title).font(.caption.weight(.semibold))
                    ForEach(0..<4, id: \.self) { line in
                        RoundedRectangle(cornerRadius: 2).fill(.secondary.opacity(0.45))
                            .frame(width: width * (line == 3 ? 0.48 : 0.72), height: 4)
                    }
                }
                .padding(10)
            }
            .shadow(radius: 8)
    }
}

struct SystemColorRecentSnapshotView: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Recent colours").font(.headline)
            HStack(spacing: 8) {
                ForEach(["#4A90D9", "#E9D3A8", "#7D5FFF", "#34C759"], id: \.self) { hex in
                    VStack(spacing: 4) {
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(Color(hex: hex) ?? .clear)
                            .frame(width: 42, height: 42)
                        Text(hex).font(.caption2)
                    }
                }
            }
        }
        .padding(16)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }
}

enum SystemSnapshots {
    static let all: [Snapshot] = [
        Snapshot(name: "system-clipboard-history", size: ClipboardPanel.windowSize) {
            MainActor.assumeIsolated {
                let browser = ClipboardBrowser(store: SystemSnapshotSamples.clipboardStore(), targetName: "Notes")
                browser.shown = true
                return SendableSnapshotView(view: AnyView(ClipboardHistoryView(browser: browser)))
            }.view
        },
        Snapshot(name: "system-clipboard-settings", size: CGSize(width: 560, height: 640)) {
            MainActor.assumeIsolated { SendableSnapshotView(view: AnyView(ClipboardSettingsView(store: SystemSnapshotSamples.clipboardStore(), applySettings: {}))) }.view
        },
        Snapshot(name: "system-awake-settings", size: CGSize(width: 560, height: 500)) {
            MainActor.assumeIsolated { SendableSnapshotView(view: AnyView(AwakeSettingsView(controller: SystemSnapshotSamples.awakeController()))) }.view
        },
        Snapshot(name: "system-focus-overlay", size: CGSize(width: 520, height: 320)) {
            AnyView(FocusOverlaySnapshotView())
        },
        Snapshot(name: "system-screenshot-result", size: CGSize(width: 380, height: 170)) {
            MainActor.assumeIsolated { SendableSnapshotView(view: AnyView(ScreenshotResultCard(url: SystemSnapshotSamples.screenshotURL(), close: {}))) }.view
        },
        Snapshot(name: "system-color-recent", size: CGSize(width: 320, height: 130)) {
            AnyView(SystemColorRecentSnapshotView())
        },
    ]
}
