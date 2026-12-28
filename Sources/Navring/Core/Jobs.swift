import AppKit

struct JobResult {
    var message: String
    var detail: String?
    var urls: [URL] = []
    /// Offered as an Undo button on the card.
    var undo: (@Sendable () throws -> Void)?
}

/// Runs work off the main thread behind a progress card, then shows the result or the error on the same card.
@MainActor enum Jobs {
    static func run(_ title: String,
                    _ work: @escaping @Sendable (_ progress: @escaping @Sendable (Double) -> Void) async throws -> JobResult) {
        let card = ToastCenter.shared.add(title)
        let task = Task.detached(priority: .userInitiated) {
            do {
                let result = try await work { value in Task { @MainActor in card.progress = value } }
                await MainActor.run { card.finish(result) }
            } catch is CancellationError {
                await MainActor.run { ToastCenter.shared.remove(card) }
            } catch {
                await MainActor.run { card.fail(error.localizedDescription) }
            }
        }
        card.cancel = { task.cancel() }
    }

    /// For results that need no work, such as "Path copied".
    static func note(_ message: String, detail: String? = nil, urls: [URL] = [], undo: (@Sendable () throws -> Void)? = nil) {
        ToastCenter.shared.add(message).finish(JobResult(message: message, detail: detail, urls: urls, undo: undo))
    }

    static func fail(_ message: String) { ToastCenter.shared.add(message).fail(message) }
}
