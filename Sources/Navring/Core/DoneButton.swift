import SwiftUI

/// A tick that draws itself.
struct TickMark: View {
    var size: CGFloat = 11
    var delay = 0.0
    @State private var drawn = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private struct Stroke: Shape {
        func path(in rect: CGRect) -> Path {
            Path { path in
                path.move(to: CGPoint(x: rect.minX + rect.width * 0.06, y: rect.minY + rect.height * 0.55))
                path.addLine(to: CGPoint(x: rect.minX + rect.width * 0.36, y: rect.minY + rect.height * 0.85))
                path.addLine(to: CGPoint(x: rect.minX + rect.width * 0.94, y: rect.minY + rect.height * 0.16))
            }
        }
    }

    var body: some View {
        Stroke()
            .trim(from: 0, to: drawn || reduceMotion ? 1 : 0)
            .stroke(style: StrokeStyle(lineWidth: size * 0.18, lineCap: .round, lineJoin: .round))
            .frame(width: size, height: size)
            .onAppear { withAnimation(.easeOut(duration: 0.28).delay(delay)) { drawn = true } }
            .accessibilityHidden(true)
    }
}

/// `ProgressView` ignores the label's colour, so it can't be seen on a white button.
private struct Spinner: View {
    @State private var turning = false

    var body: some View {
        Circle()
            .trim(from: 0, to: 0.7)
            .stroke(style: StrokeStyle(lineWidth: 1.8, lineCap: .round))
            .frame(width: 11, height: 11)
            .rotationEffect(.degrees(turning ? 360 : 0))
            .onAppear { withAnimation(.linear(duration: 0.8).repeatForever(autoreverses: false)) { turning = true } }
            .accessibilityHidden(true)
    }
}

/// A button for work whose result can't be seen, such as copying. Its label turns into a tick when the work is done.
/// Work that throws shows no tick. The reason goes on a card, unless it is a `CancellationError`.
struct DoneButton: View {
    let title: String
    let done: String
    let action: @MainActor () async throws -> Void
    @State private var state = Phase.ready
    @State private var running = false
    @State private var ticks = 0
    @State private var ending: Task<Void, Never>?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private enum Phase { case ready, working, done }

    init(_ title: String, done: String = "Copied", action: @escaping @MainActor () async throws -> Void) {
        self.title = title
        self.done = done
        self.action = action
    }

    var body: some View {
        Button(action: run) {
            // The title keeps its place, so the buttons next to it don't move.
            Text(title)
                .opacity(state == .ready ? 1 : 0)
                .scaleEffect(state == .ready || reduceMotion ? 1 : 0.85)
                .overlay {
                    switch state {
                    case .ready: EmptyView()
                    case .working:
                        Spinner().transition(.opacity)
                    case .done:
                        ViewThatFits(in: .horizontal) {
                            HStack(spacing: 5) { TickMark(); Text(done).fixedSize() }
                            TickMark()
                        }
                        .id(ticks) // pressed again: the tick is drawn again
                        .transition(reduceMotion ? .opacity : .scale(scale: 0.6).combined(with: .opacity))
                    }
                }
        }
        .accessibilityLabel(state == .done ? done : title)
        .onDisappear { ending?.cancel() }
    }

    private func run() {
        guard !running else { return }
        running = true
        ending?.cancel()
        Task {
            // Most work is over before a spinner could be seen, and one that flashes looks like a glitch.
            let spinner = Task {
                try await Task.sleep(for: .milliseconds(120))
                try Task.checkCancellation()
                show(.working)
            }
            defer { running = false }
            do {
                try await action()
                spinner.cancel()
                ticks += 1
                show(.done)
                AccessibilityNotification.Announcement(done).post()
                ending = Task {
                    try? await Task.sleep(for: .seconds(1.6))
                    if !Task.isCancelled { show(.ready) }
                }
            } catch {
                spinner.cancel()
                show(.ready)
                if !(error is CancellationError) { Jobs.fail(error.localizedDescription) }
            }
        }
    }

    private func show(_ next: Phase) { withAnimation(.snappy(duration: 0.25)) { state = next } }
}
