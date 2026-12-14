import Foundation

public struct CommandResult: Equatable, Sendable {
    public let status: Int32
    public let output: Data
    public let errors: String

    public init(status: Int32, output: Data = Data(), errors: String = "") {
        self.status = status
        self.output = output
        self.errors = errors
    }
}

public struct CommandTimeout: LocalizedError, Sendable {
    public var errorDescription: String? { "It took too long to answer." }
}

/// Runs a command line tool to its end. The arguments go to it as they are, never through a shell. `environment` is added to
/// Underlay's own. The tool is ended if the task is canceled or `limit` has passed.
public func runCommand(_ tool: URL, _ arguments: [String], environment: [String: String] = [:],
                       limit: Duration = .seconds(30)) async throws -> CommandResult {
    let job = CommandJob(tool, arguments, environment)
    return try await withTaskCancellationHandler {
        try await withCheckedThrowingContinuation { job.run(limit: limit, $0) }
    } onCancel: {
        job.end()
    }
}

private final class CommandJob: @unchecked Sendable {
    private let process = Process()
    private let output = Pipe(), errors = Pipe()
    /// Guards what follows.
    private let lock = NSLock()
    private var continuation: CheckedContinuation<CommandResult, any Error>?
    private var isStarted = false, isEnded = false
    private var read = (output: Data(), errors: Data())

    init(_ tool: URL, _ arguments: [String], _ environment: [String: String]) {
        process.executableURL = tool
        process.arguments = arguments
        process.environment = ProcessInfo.processInfo.environment.merging(environment) { $1 }
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = output
        process.standardError = errors
    }

    func run(limit: Duration, _ continuation: CheckedContinuation<CommandResult, any Error>) {
        let isCanceled = lock.withLock {
            self.continuation = continuation
            return isEnded
        }
        guard !isCanceled else { return finish(.failure(CancellationError())) }
        do { try process.run() } catch { return finish(.failure(error)) }
        lock.withLock { isStarted = true }
        // Canceled while it was starting.
        if lock.withLock({ isEnded }) { process.terminate() }

        // Both are read at once: a tool waits while nobody takes what it writes.
        let queue = DispatchQueue.global(), readers = DispatchGroup()
        queue.async(group: readers) { [self] in
            let data = output.fileHandleForReading.readDataToEndOfFile()
            lock.withLock { read.output = data }
        }
        queue.async(group: readers) { [self] in
            let data = errors.fileHandleForReading.readDataToEndOfFile()
            lock.withLock { read.errors = data }
        }
        readers.notify(queue: queue) { [self] in
            process.waitUntilExit()
            let read = lock.withLock { self.read }
            finish(.success(CommandResult(status: process.terminationStatus, output: read.output, errors: String(decoding: read.errors, as: UTF8.self))))
        }
        let seconds = Double(limit.components.seconds) + Double(limit.components.attoseconds) / 1e18
        queue.asyncAfter(deadline: .now() + seconds) { [weak self] in
            guard let self, lock.withLock({ self.continuation != nil }) else { return }
            finish(.failure(CommandTimeout()))
            end()
        }
    }

    func end() {
        let isStarted = lock.withLock {
            isEnded = true
            return self.isStarted
        }
        if isStarted, process.isRunning { process.terminate() }
    }

    /// Only the first result counts.
    private func finish(_ result: Result<CommandResult, any Error>) {
        let continuation = lock.withLock {
            defer { self.continuation = nil }
            return self.continuation
        }
        continuation?.resume(with: result)
    }
}
