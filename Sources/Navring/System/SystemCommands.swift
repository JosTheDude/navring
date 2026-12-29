import Foundation

struct CommandResult: Equatable {
    var status: Int32
    var stdout: String
    var stderr: String
}

/// Small command seam used anywhere system state needs a testable subprocess.
protocol CommandRunning: Sendable {
    func run(_ executable: String, _ arguments: [String]) async throws -> CommandResult
}

private final class ProcessBox: @unchecked Sendable {
    private let process = Process()
    private let output = Pipe()
    private let error = Pipe()
    private let lock = NSLock()
    private var cancelled = false

    func run(_ executable: String, _ arguments: [String]) throws -> CommandResult {
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        process.standardOutput = output
        process.standardError = error
        lock.lock()
        let cancelledBeforeStart = cancelled
        lock.unlock()
        if cancelledBeforeStart { throw CancellationError() }
        try process.run()
        lock.lock()
        let cancelledAfterStart = cancelled
        lock.unlock()
        if cancelledAfterStart { process.terminate() }
        // Drain both pipes before waiting: a command that fills one would otherwise never exit.
        var errorData = Data()
        let errorRead = DispatchGroup()
        DispatchQueue.global(qos: .userInitiated).async(group: errorRead) { [error] in
            errorData = error.fileHandleForReading.readDataToEndOfFile()
        }
        let outputData = output.fileHandleForReading.readDataToEndOfFile()
        errorRead.wait()
        process.waitUntilExit()
        lock.lock()
        let wasCancelled = cancelled
        lock.unlock()
        if wasCancelled { throw CancellationError() }
        return CommandResult(
            status: process.terminationStatus,
            stdout: String(data: outputData, encoding: .utf8) ?? "",
            stderr: String(data: errorData, encoding: .utf8) ?? ""
        )
    }

    func terminate() {
        lock.lock()
        cancelled = true
        lock.unlock()
        if process.isRunning { process.terminate() }
    }
}

struct ProcessCommandRunner: CommandRunning {
    func run(_ executable: String, _ arguments: [String]) async throws -> CommandResult {
        let box = ProcessBox()
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                DispatchQueue.global(qos: .userInitiated).async {
                    do { continuation.resume(returning: try box.run(executable, arguments)) }
                    catch { continuation.resume(throwing: error) }
                }
            }
        } onCancel: {
            box.terminate()
        }
    }
}

enum SystemCommandError {
    static func message(_ result: CommandResult, fallback: String) -> String {
        let text = (result.stderr + "\n" + result.stdout).trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? fallback : text
    }
}

protocol SynchronousCommandRunning: Sendable {
    func runSynchronously(_ executable: String, _ arguments: [String]) throws -> CommandResult
}

extension ProcessCommandRunner: SynchronousCommandRunning {
    /// Synchronous escape hatch used only when applicationWillTerminate cannot await.
    func runSynchronously(_ executable: String, _ arguments: [String]) throws -> CommandResult {
        try ProcessBox().run(executable, arguments)
    }
}
