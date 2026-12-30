import AppKit

struct JobResult {
    var message: String
    var detail: String?
    var urls: [URL] = []
    /// Offered as an Undo button on the card.
    /// What it returns replaces the card, such as "Undone" with a note about new names.
    var undo: (@Sendable () throws -> JobResult)?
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

    /// One failure does not stop the rest, and cancelling keeps what is already finished. Each file may give several results.
    nonisolated static func batchMany(_ urls: [URL],
                                  progress: @escaping @Sendable (Double) -> Void,
                                  message: (Int) -> String,
                                  _ work: (URL, @escaping @Sendable (Double) -> Void) async throws -> [URL]) async throws -> JobResult {
        var finished = 0
        var outputs: [URL] = []
        var notes: [String] = []
        for (index, url) in urls.enumerated() {
            do {
                try Task.checkCancellation()
                outputs += try await work(url) { progress((Double(index) + $0) / Double(urls.count)) }
                finished += 1
            } catch {
                if error is CancellationError || Task.isCancelled {
                    if outputs.isEmpty { throw CancellationError() }
                    notes.append("Stopped early.")
                    break
                }
                notes.append(urls.count == 1 ? error.localizedDescription : "\(url.lastPathComponent): \(error.localizedDescription)")
            }
            progress(Double(index + 1) / Double(urls.count))
        }
        if outputs.isEmpty { throw ToolError(notes.joined(separator: " ")) }
        return JobResult(message: message(finished), detail: notes.isEmpty ? nil : notes.joined(separator: " "), urls: outputs)
    }

    nonisolated static func batch(_ urls: [URL],
                                  progress: @escaping @Sendable (Double) -> Void,
                                  message: (Int) -> String,
                                  _ work: (URL, @escaping @Sendable (Double) -> Void) async throws -> URL) async throws -> JobResult {
        try await batchMany(urls, progress: progress, message: message) { [try await work($0, $1)] }
    }

    /// For results that need no work, such as "Path copied".
    static func note(_ message: String, detail: String? = nil, urls: [URL] = [], undo: (@Sendable () throws -> JobResult)? = nil) {
        ToastCenter.shared.add(message).finish(JobResult(message: message, detail: detail, urls: urls, undo: undo))
    }

    /// Something the person should know about that is not the end of what they asked for.
    static func warn(_ message: String, detail: String? = nil) { ToastCenter.shared.add(message).fail(detail, title: message) }

    static func fail(_ message: String) { ToastCenter.shared.add(message).fail(message) }
}
