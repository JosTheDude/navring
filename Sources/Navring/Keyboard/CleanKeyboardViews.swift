import SwiftUI

struct KeyboardDrawing: View {
    let dimmed: Bool

    private let rows = [
        ["esc", "1", "2", "3", "4", "5", "6", "7", "8", "9", "0", "delete"],
        ["tab", "Q", "W", "E", "R", "T", "Y", "U", "I", "O", "P", "return"],
        ["caps", "A", "S", "D", "F", "G", "H", "J", "K", "L"],
        ["shift", "Z", "X", "C", "V", "B", "N", "M", "shift"],
    ]

    var body: some View {
        VStack(spacing: 6) {
            ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                HStack(spacing: 5) {
                    ForEach(Array(row.enumerated()), id: \.offset) { _, key in
                        Keycap(label: key, width: keyWidth(key), dimmed: dimmed)
                    }
                }
            }
            HStack(spacing: 5) {
                Keycap(label: "control", width: 56, dimmed: dimmed)
                Keycap(label: "option", width: 50, dimmed: dimmed)
                Keycap(label: "command", width: 64, highlighted: true)
                Keycap(label: "space", width: 148, dimmed: dimmed)
                Keycap(label: "command", width: 64, highlighted: true)
                Keycap(label: "option", width: 50, dimmed: dimmed)
            }
        }
        .padding(12)
        .background(.black.opacity(0.16), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .accessibilityLabel("Locked keyboard")
    }

    private func keyWidth(_ key: String) -> CGFloat {
        switch key {
        case "delete", "return", "shift": 48
        case "tab", "caps": 48
        case "esc": 38
        default: 32
        }
    }
}

private struct Keycap: View {
    let label: String
    let width: CGFloat
    var highlighted = false
    var dimmed = false

    var body: some View {
        Text(label)
            .font(label.count == 1 ? .caption.weight(.semibold) : .caption2.weight(.medium))
            .foregroundStyle(highlighted ? Color.accentColor : Color.primary.opacity(0.82))
            .frame(width: width, height: 29)
            .background(.white.opacity(highlighted ? 0.16 : 0.08), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .strokeBorder(highlighted ? Color.accentColor.opacity(0.6) : Color.white.opacity(0.11))
            )
            .opacity(dimmed ? 0.43 : 1)
    }
}

struct CleanKeyboardOverlayView: View {
    let remaining: TimeInterval
    let lockPointer: Bool
    let secureInputWarning: Bool
    let unlock: () -> Void

    var body: some View {
        VStack(spacing: 16) {
            HStack {
                Image(systemName: "lock.keyboard")
                    .font(.title2)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Keyboard locked")
                        .font(.headline)
                    Text(lockPointer ? "Keys, media keys, mouse and trackpad are paused" : "Keys and media keys are paused")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Text(timeString(remaining))
                    .font(.title3.monospacedDigit().weight(.semibold))
                    .accessibilityLabel("Time remaining \(timeString(remaining))")
            }
            KeyboardDrawing(dimmed: true)
            VStack(spacing: 5) {
                Text("Hold both Command keys for one second to unlock")
                    .font(.callout.weight(.medium))
                Text("The lock always ends by itself and never survives the app")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            if secureInputWarning {
                Label("Secure input is active, so another app can bypass part of this lock", systemImage: "exclamationmark.triangle.fill")
                    .font(.caption)
                    .foregroundStyle(.orange)
                    .multilineTextAlignment(.center)
            }
            if !lockPointer {
                Button("Unlock now", action: unlock)
                    .controlSize(.small)
            }
        }
        .padding(20)
        .frame(width: 520)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).strokeBorder(.white.opacity(0.14)))
    }

    private func timeString(_ value: TimeInterval) -> String {
        let total = max(0, Int(ceil(value)))
        return String(format: "%d:%02d", total / 60, total % 60)
    }
}

struct KeyboardPermissionView: View {
    let openSettings: () -> Void
    @Environment(\.closeTool) private var closeTool

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 12) {
                Image(systemName: "hand.raised.fill")
                    .font(.largeTitle)
                    .foregroundStyle(.orange)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Accessibility permission is needed")
                        .font(.title3.weight(.semibold))
                    Text("Clean keyboard uses an event tap to pause keys while you clean.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
            }
            Text("Open Accessibility settings, turn on Navring, then try Clean keyboard again. Your keyboard is not locked right now.")
                .font(.callout)
            HStack {
                Spacer()
                Button("Cancel") { closeTool() }
                Button("Open Accessibility settings") {
                    openSettings()
                    closeTool()
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(24)
        .frame(width: 420, height: 232)
    }
}

struct KeyboardSettingsView: View {
    @AppStorage("keyboard.duration") private var duration = CleanKeyboardConfiguration.default.duration
    @AppStorage("keyboard.pointerDuration") private var pointerDuration = 60.0
    @AppStorage("keyboard.lockPointer") private var lockPointer = true

    var body: some View {
        Form {
            Section("Clean keyboard") {
                Picker("Lock keyboard for", selection: $duration) {
                    Text("1 minute").tag(60.0)
                    Text("5 minutes").tag(300.0)
                    Text("10 minutes").tag(600.0)
                    Text("15 minutes").tag(900.0)
                }
                Toggle("Also pause mouse and trackpad", isOn: $lockPointer)
                Picker("Pause them for", selection: $pointerDuration) {
                    Text("30 seconds").tag(30.0)
                    Text("1 minute").tag(60.0)
                    Text("2 minutes").tag(120.0)
                }
                .disabled(!lockPointer)
                Text("Hold both Command keys for one second to unlock. The lock ends after the chosen time and never later than 15 minutes.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Section("Permission") {
                LabeledContent("Accessibility") {
                    Text(CleanKeyboardController.shared.accessibilityTrusted ? "Allowed" : "Not allowed")
                        .foregroundStyle(CleanKeyboardController.shared.accessibilityTrusted ? .green : .orange)
                }
                Button("Open Accessibility settings") {
                    CleanKeyboardController.openAccessibilitySettings()
                }
                Text("The event tap only exists while the lock is running. It is destroyed with the process, so a crash cannot leave input locked.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .padding()
    }
}
