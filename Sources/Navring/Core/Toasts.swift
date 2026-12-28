import SwiftUI

@MainActor final class Toast: ObservableObject, Identifiable {
    enum State { case working, done, failed }
    let id = UUID()
    @Published var title: String
    @Published var detail: String?
    @Published var progress: Double?
    @Published var state = State.working
    @Published var urls: [URL] = []
    var undo: (@Sendable () throws -> Void)?
    var cancel: (() -> Void)?

    init(_ title: String) { self.title = title }

    func finish(_ result: JobResult) {
        title = result.message; detail = result.detail; urls = result.urls; undo = result.undo
        state = .done
        expire(after: undo == nil ? 6 : 12)
    }

    func fail(_ message: String) {
        title = "That didn't work"; detail = message; state = .failed
        expire(after: 12)
    }

    func performUndo() {
        guard let undo else { return }
        self.undo = nil
        do { try undo(); title = "Undone"; detail = nil; urls = []; expire(after: 3) }
        catch { fail(error.localizedDescription) }
    }

    private func expire(after seconds: Double) {
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(seconds))
            if let self { ToastCenter.shared.remove(self) }
        }
    }
}

@MainActor final class ToastCenter: ObservableObject {
    static let shared = ToastCenter()
    @Published private(set) var toasts: [Toast] = []
    private var panel: NSPanel?

    @discardableResult func add(_ title: String) -> Toast {
        let toast = Toast(title)
        toasts.append(toast)
        layout()
        return toast
    }

    func remove(_ toast: Toast) {
        toasts.removeAll { $0.id == toast.id }
        layout()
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

    private func makePanel() -> NSPanel {
        let panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.level = .statusBar
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        panel.contentView = NSHostingView(rootView: ToastStack(center: self))
        return panel
    }
}

struct ToastStack: View {
    @ObservedObject var center: ToastCenter
    var body: some View {
        VStack(spacing: 8) {
            Spacer(minLength: 0)
            ForEach(center.toasts) { ToastCard(toast: $0) }
        }
        .padding(8)
    }
}

struct ToastCard: View {
    @ObservedObject var toast: Toast
    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: toast.state == .failed ? "exclamationmark.triangle.fill" : toast.state == .done ? "checkmark.circle.fill" : "gearshape")
                .foregroundStyle(toast.state == .failed ? .orange : toast.state == .done ? .green : .secondary)
            VStack(alignment: .leading, spacing: 3) {
                Text(toast.title).font(.callout.weight(.semibold)).lineLimit(1)
                if let detail = toast.detail { Text(detail).font(.caption).foregroundStyle(.secondary).lineLimit(2) }
                if toast.state == .working {
                    if let progress = toast.progress { ProgressView(value: progress) } else { ProgressView().progressViewStyle(.linear) }
                }
            }
            Spacer(minLength: 0)
            if toast.undo != nil { Button("Undo") { toast.performUndo() } }
            if toast.state == .done, !toast.urls.isEmpty {
                Button("Show") { NSWorkspace.shared.activateFileViewerSelecting(toast.urls) }.help("Show in Finder")
            }
            if toast.state == .working, toast.cancel != nil {
                Button("Cancel") { toast.cancel?() }
            }
        }
        .controlSize(.small)
        .padding(12)
        .frame(maxWidth: .infinity, minHeight: 60, alignment: .leading)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(.white.opacity(0.12)))
        .accessibilityElement(children: .contain)
    }
}
