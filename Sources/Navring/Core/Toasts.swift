import SwiftUI

@MainActor final class Toast: ObservableObject, Identifiable {
    enum State { case working, done, failed }
    let id = UUID()
    @Published var title: String
    @Published var detail: String?
    @Published var progress: Double?
    @Published var state = State.working
    @Published var urls: [URL] = []
    var undo: (@Sendable () throws -> JobResult)?
    var cancel: (() -> Void)?
    private var expiry: Task<Void, Never>?

    init(_ title: String) { self.title = title }

    func finish(_ result: JobResult) {
        title = result.message; detail = result.detail; urls = result.urls; undo = result.undo
        state = .done
        cancel = nil
        announce()
        expire(after: undo == nil ? 6 : 12)
    }

    func fail(_ message: String?, title: String = "That didn't work") {
        self.title = title; detail = message; state = .failed
        cancel = nil
        announce()
        expire(after: 12)
    }

    /// The card never takes the focus, so VoiceOver would not notice it.
    private func announce() {
        AccessibilityNotification.Announcement([title, detail].compactMap { $0 }.joined(separator: ". ")).post()
    }

    func performUndo() {
        guard let undo else { return }
        self.undo = nil
        expiry?.cancel()
        title = "Undoing"; detail = nil; urls = []; progress = nil; state = .working
        Task {
            // Moving many files back can take a while.
            do { finish(try await Task.detached(priority: .userInitiated) { try undo() }.value) }
            catch { fail(error.localizedDescription) }
        }
    }

    private func expire(after seconds: Double) {
        expiry?.cancel()
        expiry = Task { [weak self] in
            try? await Task.sleep(for: .seconds(seconds))
            if let self, !Task.isCancelled { ToastCenter.shared.remove(self) }
        }
    }
}

@MainActor final class ToastCenter: ObservableObject {
    static let shared = ToastCenter()
    @Published private(set) var toasts: [Toast] = []
    private var panel: KeyPanel?
    fileprivate static let leaving = 0.3

    @discardableResult func add(_ title: String) -> Toast {
        let toast = Toast(title)
        toasts.append(toast)
        layout()
        return toast
    }

    func remove(_ toast: Toast) {
        toasts.removeAll { $0.id == toast.id }
        // The panel keeps its size until the card has slid out of it.
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.leaving) { self.layout() }
    }

    /// Cards never take the keyboard by themselves. The menu bar item asks for it, and Escape gives it back.
    func takeKeyboard() {
        guard !toasts.isEmpty else { return }
        panel?.makeKeyAndOrderFront(nil)
    }

    private func layout() {
        guard !toasts.isEmpty else { panel?.orderOut(nil); return }
        let panel = panel ?? makePanel()
        self.panel = panel
        let screen = NSScreen.main ?? NSScreen.screens.first
        guard let frame = screen?.visibleFrame else { return }
        let height = min(CGFloat(toasts.count) * 84 + 16, frame.height)
        panel.setFrame(NSRect(x: frame.maxX - 356, y: frame.minY + 8, width: 348, height: height), display: true)
        panel.orderFrontRegardless()
    }

    private func makePanel() -> KeyPanel {
        let panel = KeyPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.level = .statusBar
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hidesOnDeactivate = false
        panel.becomesKeyOnlyIfNeeded = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        let host = NSHostingView(rootView: ToastStack(center: self))
        host.sizingOptions = [] // or the panel collapses with its last card, before the card has slid away
        panel.contentView = host
        return panel
    }
}

struct ToastStack: View {
    @ObservedObject var center: ToastCenter
    var body: some View {
        VStack(spacing: 8) {
            Spacer(minLength: 0)
            ForEach(center.toasts) { toast in
                ToastCard(toast: toast)
                    .modifier(ToastArrival())
                    .transition(.asymmetric(insertion: .identity, removal: ToastArrival.away))
            }
        }
        .frame(maxWidth: .infinity)
        .padding(8)
        .animation(.snappy(duration: ToastCenter.leaving), value: center.toasts.count)
    }
}

/// Slides a card in from the screen edge. A transition would miss the first card, which is there before its panel is.
private struct ToastArrival: ViewModifier {
    @MainActor static var away: AnyTransition {
        NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? .opacity : .opacity.combined(with: .move(edge: .trailing))
    }
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var arrived = false

    func body(content: Content) -> some View {
        content
            .offset(x: arrived || reduceMotion ? 0 : 360)
            .opacity(arrived ? 1 : 0)
            .onAppear { withAnimation(.snappy(duration: 0.4)) { arrived = true } }
    }
}

/// The working icon turns into a green badge whose tick draws itself, or into a warning.
private struct ToastIcon: View {
    let state: Toast.State
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            switch state {
            case .working: Image(systemName: "gearshape").foregroundStyle(.secondary).transition(change)
            case .failed: Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange).transition(change)
            case .done:
                Circle().fill(.green)
                    .overlay { TickMark(size: 9, delay: 0.2).foregroundStyle(.black.opacity(0.75)) }
                    .frame(width: 18, height: 18)
                    .transition(change)
            }
        }
        .frame(width: 20)
        .animation(reduceMotion ? .easeOut(duration: 0.15) : .bouncy(duration: 0.4, extraBounce: 0.15), value: state)
        .accessibilityHidden(true)
    }

    private var change: AnyTransition { reduceMotion ? .opacity : .scale(scale: 0.3).combined(with: .opacity) }
}

struct ToastCard: View {
    @ObservedObject var toast: Toast

    /// A card has room for two lines. A list of files that failed can be much longer.
    private static func showDetails(_ title: String, _ detail: String) {
        ToolWindow.show(title, size: CGSize(width: 460, height: 260)) {
            ScrollView {
                Text(detail).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading).padding(20)
            }
        }
    }

    var body: some View {
        HStack(spacing: 10) {
            ToastIcon(state: toast.state)
            VStack(alignment: .leading, spacing: 3) {
                Text(toast.title).font(.callout.weight(.semibold)).lineLimit(1)
                if let detail = toast.detail { Text(detail).font(.caption).foregroundStyle(.secondary).lineLimit(2) }
                if toast.state == .working {
                    if let progress = toast.progress { ProgressView(value: progress) } else { ProgressView().progressViewStyle(.linear) }
                }
            }
            Spacer(minLength: 0)
            // Bytes, because the characters that take more of them are also the wide ones.
            if let detail = toast.detail, toast.state == .failed || toast.state == .done && (detail.utf8.count > 60 || detail.contains(where: \.isNewline)) {
                Button("Details") { Self.showDetails(toast.title, detail) }
            }
            if toast.undo != nil { Button("Undo") { toast.performUndo() } }
            if toast.state == .done, !toast.urls.isEmpty {
                Button("Show") { NSWorkspace.shared.activateFileViewerSelecting(toast.urls) }.help("Show in Finder")
            }
            if toast.state == .working, toast.cancel != nil {
                Button("Cancel") { toast.cancel?() }
            }
        }
        .animation(.snappy(duration: 0.25), value: toast.state)
        .controlSize(.small)
        .padding(12)
        .frame(maxWidth: .infinity, minHeight: 60, alignment: .leading)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(.white.opacity(0.12)))
        .accessibilityElement(children: .contain)
    }
}
