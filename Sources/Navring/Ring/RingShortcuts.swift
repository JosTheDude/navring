import AppKit
import SwiftUI

/// The keys that open each ring. Both are held rather than typed, so they are modifier keys only.
enum RingShortcut: String {
    case drag, starter

    var defaultKeys: ModifierState { self == .drag ? .option : [.option, .command] }
    var defaultsKey: String { "ring.keys.\(rawValue)" }

    /// Why these keys can't be used, or nil when they can.
    func problem(with keys: ModifierState) -> String? {
        switch self {
        case .drag:
            // macOS turns a drag with either held into a move or a link, and the ring only ever takes copies.
            if !keys.isDisjoint(with: [.command, .control]) { return "Command and Control change what a drag does. Use Option, Shift or fn." }
            return keys.isEmpty ? "Use Option, Shift or fn." : nil
        case .starter:
            return keys.count < 2 ? "Use at least two keys, so ordinary shortcuts don't open the ring." : nil
        }
    }
}

/// Listens for new keys after a key cap is clicked. No ring opens meanwhile.
@MainActor final class ShortcutRecorder: ObservableObject {
    static let shared = ShortcutRecorder(settings: .shared)

    @Published private(set) var active: RingShortcut?
    @Published private(set) var held: ModifierState = []
    @Published private(set) var problem: String?
    private let settings: RingSettings
    private var monitor: Any?
    private var resignObserver: NSObjectProtocol?

    init(settings: RingSettings) { self.settings = settings }

    func toggle(_ shortcut: RingShortcut) {
        let wasActive = active == shortcut
        stop()
        guard !wasActive else { return }
        active = shortcut
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.flagsChanged, .keyDown]) { event in
            let modifiers = event.type == .flagsChanged ? ModifierState(event.modifierFlags) : nil
            MainActor.assumeIsolated {
                if let modifiers { self.modifiersChanged(modifiers) } else { self.stop() }
            }
            return modifiers == nil && event.keyCode == 53 ? nil : event
        }
        // Key presses stop arriving once another window or app has the keyboard.
        resignObserver = NotificationCenter.default.addObserver(forName: NSWindow.didResignKeyNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { self.stop() }
        }
    }

    /// Collects every key pressed, and saves them once all are up again.
    func modifiersChanged(_ now: ModifierState) {
        guard let active else { return }
        if !now.isEmpty {
            if held.isEmpty { problem = nil }
            held.formUnion(now)
            return
        }
        guard !held.isEmpty else { return }
        problem = active.problem(with: held)
        if problem == nil {
            settings.setKeys(held, for: active)
            stop()
        }
        held = []
    }

    func stop() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        if let resignObserver { NotificationCenter.default.removeObserver(resignObserver) }
        monitor = nil
        resignObserver = nil
        active = nil
        held = []
        problem = nil
    }
}

/// A key cap that records new keys when clicked.
struct ShortcutButton: View {
    let shortcut: RingShortcut
    @ObservedObject private var settings = RingSettings.shared
    @ObservedObject private var recorder = ShortcutRecorder.shared
    @State private var hovering = false

    private var recording: Bool { recorder.active == shortcut }

    var body: some View {
        Button { recorder.toggle(shortcut) } label: {
            HStack(spacing: 6) {
                Text(!recording ? settings.keys(for: shortcut).title : recorder.held.isEmpty ? "Press keys…" : recorder.held.title)
                Image(systemName: recording ? "record.circle" : "pencil")
                    .font(.system(size: 10, weight: .semibold))
                    .opacity(recording || hovering ? 1 : 0.5)
            }
            .modifier(KeyCapStyle(lit: recording || hovering))
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help("Click to change")
        .accessibilityLabel(recording ? "Recording new keys" : "\(settings.keys(for: shortcut).title). Change keys")
    }
}

/// The normal text beside a `ShortcutButton`, replaced by instructions while it records.
struct ShortcutHint: View {
    let shortcut: RingShortcut
    let text: String
    @ObservedObject private var recorder = ShortcutRecorder.shared

    var body: some View {
        Text(recorder.active != shortcut ? text : recorder.problem ?? "Hold the new keys together, then let go. Escape cancels.")
            .foregroundStyle(recorder.active == shortcut && recorder.problem != nil ? AnyShapeStyle(.orange) : AnyShapeStyle(.secondary))
    }
}

struct KeyCapStyle: ViewModifier {
    var lit = false
    var small = false

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: small ? 5 : 7, style: .continuous)
        content
            .font(.system(size: small ? 10.5 : 12, weight: .semibold))
            .padding(.horizontal, small ? 5 : 9)
            .padding(.vertical, small ? 2 : 4)
            .background(.white.opacity(lit ? 0.20 : 0.10), in: shape)
            .overlay(shape.strokeBorder(.white.opacity(lit ? 0.45 : 0.12), lineWidth: lit ? 1 : 0.5))
            .contentShape(shape)
    }
}
