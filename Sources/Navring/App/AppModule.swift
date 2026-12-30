import SwiftUI

/// What belongs to the app as a whole: credits and updates. Registered last, so Credits ends the settings sidebar.
enum AppModule: Module {
    static let creditsPane = "app.credits"

    static var items: [RingItem] { [] }

    static var settings: [SettingsPane] {
        [SettingsPane(id: creditsPane, title: "Credits", symbol: "heart") { AnyView(CreditsView()) }]
    }

    static var snapshots: [Snapshot] {
        [Snapshot(name: "settings-window-credits", size: CGSize(width: 900, height: 600)) {
            AnyView(SettingsRootView(selection: creditsPane).frame(width: 900, height: 600))
        }]
    }

    static func start() { UpdateChecker.shared.start() }
    static func stop() { UpdateChecker.shared.stop() }
}

struct CreditsView: View {
    @State private var hovering = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Form {
            Section {
                VStack(spacing: 14) {
                    pizza
                    VStack(spacing: 2) {
                        Text("Made by").font(.callout).foregroundStyle(.secondary)
                        Text("barnav.pizza").font(.title.weight(.semibold))
                    }
                    HStack {
                        Link("Website", destination: URL(string: "https://barnav.pizza")!)
                        Link("GitHub", destination: URL(string: "https://github.com/JosTheDude")!)
                        Link("Twitter", destination: URL(string: "https://x.com/barnav")!)
                    }
                    .buttonStyle(.bordered)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 20)
            }
            Section("With help from") {
                row("LRCLIB", "Finds the synced lyrics in the music player.", "https://lrclib.net")
            }
            Section {
                row("Source code", "Navring is open source, under the MIT license.", "https://github.com/JosTheDude/navring")
                LabeledContent("Version", value: UpdateChecker.appVersion ?? "Development")
            }
        }
        .formStyle(.grouped)
    }

    private var pizza: some View {
        ZStack {
            PizzaSlice(parts: [.cheese]).fill(Color(red: 1, green: 0.8, blue: 0.36).gradient)
            PizzaSlice(parts: [.crust]).fill(Color(red: 0.82, green: 0.52, blue: 0.24).gradient)
            PizzaSlice(parts: [.pepperoni]).fill(Color(red: 0.84, green: 0.27, blue: 0.2).gradient)
        }
        .frame(width: 60, height: 66)
        .rotationEffect(.degrees(hovering && !reduceMotion ? -10 : 12))
        .scaleEffect(hovering && !reduceMotion ? 1.1 : 1)
        .animation(.spring(response: 0.35, dampingFraction: 0.4), value: hovering)
        .onHover { hovering = $0 }
        .accessibilityHidden(true)
    }

    private func row(_ name: String, _ detail: String, _ url: String) -> some View {
        LabeledContent {
            Link(destination: URL(string: url)!) { Image(systemName: "arrow.up.right") }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
                .accessibilityLabel("Open the \(name) website")
        } label: {
            Text(name)
            Text(detail).foregroundStyle(.secondary)
        }
    }
}

struct UpdateSettingsSection: View {
    @ObservedObject var updates = UpdateChecker.shared

    var body: some View {
        Section("Updates") {
            Toggle("Check for updates daily", isOn: $updates.checksDaily)
            Toggle(isOn: $updates.includesBetas) {
                Text("Get beta updates")
                Text("Get beta channel updates. These are experimental with more features but potential bugs.")
            }
            .disabled(updates.status == .checking)
            HStack {
                Text(message).foregroundStyle(.secondary)
                Spacer()
                if let version = updates.available {
                    Button(updates.installed == version ? "Restart Navring" : "Update now", action: updates.update).disabled(updates.isInstalling)
                } else {
                    Button("Check now") { Task { await updates.check() } }.disabled(updates.status == .checking)
                }
            }
        }
    }

    private var message: String {
        if let version = updates.available {
            return updates.isInstalling ? "Updating to Navring \(version)…" : "Navring \(version) is \(updates.installed == version ? "ready" : "available")."
        }
        switch updates.status {
        case .idle: return "Version \(UpdateChecker.appVersion ?? "unknown")"
        case .checking: return "Checking…"
        case .upToDate: return "Navring is up to date."
        case .failed: return "Couldn't reach GitHub. Try again later."
        }
    }
}
