import SwiftUI

/// Slides out of a tool window that is closed with edits in it. Return and Escape both go back to the edits.
struct DiscardPrompt: View {
    static let settingKey = "tools.asksBeforeDiscarding"
    static var isOn: Bool { UserDefaults.standard.object(forKey: settingKey) as? Bool ?? true }

    let keep: () -> Void
    let discard: () -> Void
    @State private var stopsAsking = false

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 5) {
                Text("Discard your changes?").font(.title3.weight(.semibold))
                Text("They haven't been saved yet.").hint()
            }
            Toggle("Don't ask again", isOn: $stopsAsking).toggleStyle(.checkbox)
            HStack(spacing: 8) {
                Spacer(minLength: 0)
                Button("Discard") {
                    if stopsAsking { UserDefaults.standard.set(false, forKey: Self.settingKey) }
                    discard()
                }
                .keyboardShortcut("d", modifiers: .command)
                .help("Command-D")
                Button("Keep editing", action: keep)
                    .buttonStyle(.toolPrimary)
                    .keyboardShortcut(.defaultAction)
            }
        }
        .buttonStyle(.tool)
        .tint(Look.shared.accent)
        .padding(20)
        .frame(width: 340)
    }
}

private struct MarkEditedKey: EnvironmentKey { static let defaultValue: @MainActor (Bool) -> Void = { _ in } }
private struct CheckEditsKey: EnvironmentKey { static let defaultValue: @MainActor (@escaping @MainActor () -> Bool) -> Void = { _ in } }
extension EnvironmentValues {
    var markEdited: @MainActor (Bool) -> Void {
        get { self[MarkEditedKey.self] }
        set { self[MarkEditedKey.self] = newValue }
    }
    /// For edits that can't be watched. The check runs when the window is about to close.
    var checkEdits: @MainActor (@escaping @MainActor () -> Bool) -> Void {
        get { self[CheckEditsKey.self] }
        set { self[CheckEditsKey.self] = newValue }
    }
}

private struct AsksBeforeDiscarding: ViewModifier {
    let edited: Bool
    @Environment(\.markEdited) private var markEdited

    func body(content: Content) -> some View { content.onChange(of: edited, initial: true) { markEdited(edited) } }
}

extension View {
    /// The window asks before it closes while `edited` is true. `closeTool` never asks, for use after saving.
    func asksBeforeDiscarding(_ edited: Bool) -> some View { modifier(AsksBeforeDiscarding(edited: edited)) }
}
