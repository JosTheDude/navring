import AppKit
import SwiftUI

enum Permission: String, CaseIterable {
    case accessibility, screenRecording, automation

    var title: String {
        switch self {
        case .accessibility: "Accessibility"
        case .screenRecording: "Screen Recording"
        case .automation: "Automation"
        }
    }

    var symbol: String {
        switch self {
        case .accessibility: "keyboard"
        case .screenRecording: "camera.viewfinder"
        case .automation: "gearshape.2"
        }
    }

    var reason: String {
        switch self {
        case .accessibility: "Opens rings the moment you press the keys, pastes from clipboard history and locks the keyboard for cleaning."
        case .screenRecording: "Takes screenshots. macOS may ask you to reopen Navring afterwards."
        case .automation: "Switches Dark Mode, locks the Mac, reads the Finder selection and controls Music and Spotify. macOS asks once per app."
        }
    }

    fileprivate var settingsURL: URL? {
        let pane = switch self {
        case .accessibility: "Privacy_Accessibility"
        case .screenRecording: "Privacy_ScreenCapture"
        case .automation: "Privacy_Automation"
        }
        return URL(string: "x-apple.systempreferences:com.apple.preference.security?\(pane)")
    }
}

/// What macOS lets Navring do, shown in the welcome window and in Settings.
@MainActor final class Permissions: ObservableObject {
    static let shared = Permissions()

    @Published private(set) var granted: Set<Permission> = []
    @Published private(set) var askingAutomation = false
    private var automationAnswers: [String: OSStatus] = [:]
    private var promptedAccessibility = false

    private nonisolated static let systemEvents = "com.apple.systemevents"
    private nonisolated static let needed = [systemEvents, "com.apple.finder"]
    /// Asked about only while they are open. Otherwise macOS asks when the player is first used.
    private nonisolated static let players = ["com.apple.Music", "com.spotify.client"]

    init() { refreshInstantOnes() }

    private func refreshInstantOnes() {
        set(.accessibility, PermissionStatus.accessibilityTrusted)
        set(.screenRecording, CGPreflightScreenCaptureAccess())
    }

    /// Never makes macOS ask anything.
    func refresh() async {
        refreshInstantOnes()
        guard !askingAutomation else { return }
        record(await Self.answers(for: Self.needed, ask: false))
    }

    func request(_ permission: Permission) async {
        switch permission {
        case .accessibility:
            if promptedAccessibility { openSettings(permission) } else { PermissionStatus.promptForAccessibility() }
            promptedAccessibility = true
        case .screenRecording:
            // macOS shows its own prompt only once, ever.
            let key = "ring.askedForScreenRecording"
            let askedBefore = UserDefaults.standard.bool(forKey: key)
            UserDefaults.standard.set(true, forKey: key)
            if !CGRequestScreenCaptureAccess(), askedBefore { openSettings(permission) }
        case .automation:
            guard !askingAutomation else { return }
            askingAutomation = true
            await Self.launchSystemEvents()
            let answers = await Self.answers(for: Self.needed + Self.players, ask: true)
            askingAutomation = false
            record(answers)
            // After a No, macOS doesn't ask again.
            if Self.needed.contains(where: { answers[$0] == OSStatus(errAEEventNotPermitted) }) { openSettings(permission) }
        }
        await refresh()
    }

    /// macOS only answers questions about apps that are running, and System Events quits when idle.
    nonisolated static func launchSystemEvents() async {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: systemEvents) else { return }
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = false
        configuration.addsToRecentItems = false
        _ = try? await NSWorkspace.shared.openApplication(at: url, configuration: configuration)
    }

    func record(_ answers: [String: OSStatus]) {
        // An app that isn't running gives no answer, so the last one stands.
        for (app, status) in answers where status != OSStatus(procNotFound) { automationAnswers[app] = status }
        set(.automation, Self.needed.allSatisfy { automationAnswers[$0] == noErr })
    }

    private func set(_ permission: Permission, _ isGranted: Bool) {
        guard granted.contains(permission) != isGranted else { return }
        if isGranted { granted.insert(permission) } else { granted.remove(permission) }
    }

    private func openSettings(_ permission: Permission) {
        if let url = permission.settingsURL { NSWorkspace.shared.open(url) }
    }

    /// Asking waits until the person answers, so it stays off the main thread.
    private nonisolated static func answers(for apps: [String], ask: Bool) async -> [String: OSStatus] {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                var answers: [String: OSStatus] = [:]
                for app in apps {
                    let target = NSAppleEventDescriptor(bundleIdentifier: app)
                    guard let address = target.aeDesc else { continue }
                    answers[app] = withExtendedLifetime(target) {
                        AEDeterminePermissionToAutomateTarget(address, typeWildCard, typeWildCard, ask)
                    }
                }
                continuation.resume(returning: answers)
            }
        }
    }
}

/// One row per permission, kept up to date while visible.
struct PermissionRows: View {
    /// Matches the other rows in Settings.
    var compact = false
    @ObservedObject private var permissions = Permissions.shared

    var body: some View {
        ForEach(Permission.allCases, id: \.self) { permission in
            let granted = permissions.granted.contains(permission)
            HStack(spacing: compact ? 10 : 14) {
                Image(systemName: permission.symbol)
                    .font(.system(size: compact ? 14 : 18))
                    .frame(width: compact ? 22 : 28)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    Text(permission.title).font(compact ? .body : .headline)
                    Text(permission.reason)
                        .font(compact ? .caption : .callout)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 12)
                if granted {
                    Label("Allowed", systemImage: "checkmark.circle.fill")
                        .foregroundStyle(.green)
                        .transition(.opacity.combined(with: .scale(scale: 0.8, anchor: .trailing)))
                        .accessibilityLabel("\(permission.title) allowed")
                } else {
                    Button("Allow…") { Task { await permissions.request(permission) } }
                        .disabled(permission == .automation && permissions.askingAutomation)
                        .accessibilityLabel("Allow \(permission.title)")
                }
            }
            .animation(.snappy(duration: 0.3), value: granted)
        }
        .task {
            while !Task.isCancelled {
                await permissions.refresh()
                try? await Task.sleep(for: .seconds(1.5), tolerance: .milliseconds(300))
            }
        }
    }
}
