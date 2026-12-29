import SwiftUI

@MainActor struct AwakeSettingsView: View {
    @ObservedObject var controller: AwakeController

    init(controller: AwakeController) {
        self.controller = controller
    }

    var body: some View {
        Form {
            Section("Keep Awake") {
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    HStack {
                        Text(controller.isActive ? "On" : controller.sleepStillDisabled ? "Off, but the Mac still cannot sleep" : "Off")
                        Spacer()
                        if let remaining = controller.timeRemaining(at: context.date) {
                            Text(Self.format(remaining)).foregroundStyle(.secondary)
                        } else if controller.isActive {
                            Text("Until turned off").foregroundStyle(.secondary)
                        }
                    }
                }
                HStack {
                    ForEach(AwakeDuration.allCases, id: \.rawValue) { duration in
                        Button(duration.title) { controller.select(duration) }
                            .accessibilityLabel(controller.activeDuration == duration ? "Stop \(duration.title)" : "Keep awake for \(duration.title)")
                    }
                }
                if let detail = controller.statusDetail {
                    Text(detail).font(.caption).foregroundStyle(.orange)
                }
            }

            Section("Lid closed") {
                Toggle("Stay awake with the lid closed", isOn: Binding(
                    get: { controller.lidClosedEnabled },
                    set: { _ in controller.toggleLidClosed() }
                ))
                Text("This uses pmset disablesleep. Navring resets it when awake mode stops, when the app quits, after a crash, on low battery and when the Mac is hot.")
                    .font(.caption).foregroundStyle(.secondary)
                HStack {
                    Text("Sudoers rule")
                    Spacer()
                    Text(installationText).foregroundStyle(.secondary)
                }
                HStack {
                    Button("Install") { Task { await controller.installLidMode() } }
                        .disabled(controller.lidModeInstallation.isBusy || controller.lidModeInstallation == .installed)
                    Button("Remove") { Task { await controller.removeLidMode() } }
                        .disabled(controller.lidModeInstallation.isBusy || controller.lidModeInstallation != .installed)
                }
                Text("The rule allows exactly /usr/bin/pmset -a disablesleep 0 and 1. It is checked with visudo before a single administrator prompt installs it.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }

    private var installationText: String {
        switch controller.lidModeInstallation {
        case .notInstalled: "Not installed"
        case .installed: "Installed"
        case .installing: "Installing"
        case .removing: "Removing"
        case .failed: "Failed"
        }
    }

    static func format(_ interval: TimeInterval) -> String {
        let total = Int(interval.rounded(.up))
        let hours = total / 3600
        let minutes = total % 3600 / 60
        let seconds = total % 60
        return hours > 0 ? String(format: "%d:%02d:%02d", hours, minutes, seconds) : String(format: "%d:%02d", minutes, seconds)
    }
}

struct AwakeCountdownSnapshotView: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("Keep Awake", systemImage: "cup.and.saucer")
                .font(.headline)
            Text("2:59:42 remaining")
                .font(.system(.title, design: .rounded).monospacedDigit())
            Text("Lid-closed mode is installed and will be reset automatically.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(18)
        .frame(width: 320, height: 120, alignment: .leading)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .accessibilityElement(children: .contain)
    }
}
