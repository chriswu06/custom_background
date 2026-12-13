import Darwin
import Foundation
import os

public enum ChatOutput: Equatable, Sendable {
    case line(Data)
    /// The process is gone: its exit code, nil for a signal, and what it wrote as errors.
    case ended(Int32?, String)
}

/// A running `claude` that chats.
public protocol ChatConnection: AnyObject, Sendable {
    /// For one reader. `ended` is the last one.
    var output: AsyncStream<ChatOutput> { get }
    func send(_ line: Data)
    /// Lets it finish by itself, and makes sure it does. Returns at once.
    func end()
    /// For when Underlay quits: there is no time to wait.
    func endNow()
}

/// A `claude` process with its input and output connected to this program.
public final class ChatProcess: ChatConnection {
    public let output: AsyncStream<ChatOutput>

    private let continuation: AsyncStream<ChatOutput>.Continuation
    private let process = Process()
    private let input: FileHandle
    private let writing = DispatchQueue(label: "Underlay.ChatProcess.input")
    private let state = OSAllocatedUnfairLock(initialState: State())

    private struct State {
        var errors = Data()
        var hasReported = false
        var isInputClosed = false
    }

    /// Starts it.
    public init(executable: URL, arguments: [String], environment: [String: String], folder: URL) throws {
        (output, continuation) = AsyncStream.makeStream()
        let (inputPipe, outputPipe, errorPipe) = (Pipe(), Pipe(), Pipe())
        input = inputPipe.fileHandleForWriting
        // Writing to a process that is gone must be an error, not the end of Underlay.
        _ = fcntl(input.fileDescriptor, F_SETNOSIGPIPE, 1)
        process.executableURL = executable
        process.arguments = arguments
        process.environment = environment
        process.currentDirectoryURL = folder
        process.standardInput = inputPipe
        process.standardOutput = outputPipe
        process.standardError = errorPipe

        // All three have to happen before the end is reported, so that no output comes after it.
        let finished = DispatchGroup()
        (0..<3).forEach { _ in finished.enter() }
        process.terminationHandler = { [weak self] _ in
            finished.leave()
            // Something it started may hold its output open.
            DispatchQueue.global().asyncAfter(deadline: .now() + 2) { [weak self] in self?.report() }
        }
        do { try process.run() } catch {
            (0..<3).forEach { _ in finished.leave() }
            continuation.finish()
            throw error
        }
        finished.notify(queue: .global()) { [weak self] in self?.report() }
        let reader = outputPipe.fileHandleForReading, errors = errorPipe.fileHandleForReading
        DispatchQueue.global(qos: .userInitiated).async { [continuation] in
            var rest = Data()
            while let data = reader.nextData(upTo: 65_536) {
                rest.append(data)
                while let end = rest.firstIndex(of: 10) {
                    continuation.yield(.line(Data(rest[rest.startIndex..<end])))
                    rest = Data(rest[rest.index(after: end)...])
                }
            }
            if !rest.isEmpty { continuation.yield(.line(rest)) }
            finished.leave()
        }
        DispatchQueue.global().async { [weak self] in
            while let data = errors.nextData(upTo: 4096) {
                // Only the last of it is of interest.
                self?.state.withLock { $0.errors = ($0.errors + data).suffix(4096) }
            }
            finished.leave()
        }
    }

    deinit { endNow() }

    public func send(_ line: Data) {
        // A long text doesn't fit into the pipe until the process reads, which must not hold up the app.
        writing.async { [self] in
            guard !state.withLock({ $0.isInputClosed }) else { return }
            try? input.write(contentsOf: line)
        }
    }

    public func end() {
        closeInput()
        for (delay, signal) in [(1.0, SIGTERM), (3.0, SIGKILL)] {
            DispatchQueue.global().asyncAfter(deadline: .now() + delay) { [self] in
                if process.isRunning { kill(process.processIdentifier, signal) }
            }
        }
    }

    public func endNow() {
        closeInput()
        if process.isRunning { process.terminate() }
    }

    private func closeInput() {
        let wasClosed = state.withLock { state in
            defer { state.isInputClosed = true }
            return state.isInputClosed
        }
        if !wasClosed { writing.async { [input] in try? input.close() } }
    }

    private func report() {
        let errors: Data? = state.withLock { state in
            guard !state.hasReported else { return nil }
            state.hasReported = true
            return state.errors
        }
        guard let errors else { return }
        let code = !process.isRunning && process.terminationReason == .exit ? process.terminationStatus : nil
        continuation.yield(.ended(code, String(decoding: errors, as: UTF8.self)))
        continuation.finish()
    }
}

private extension FileHandle {
    /// What is there, as soon as there is something. Nil at the end. `read(upToCount:)` would wait until it has
    /// that many bytes.
    func nextData(upTo count: Int) -> Data? {
        var buffer = [UInt8](repeating: 0, count: count)
        while true {
            let length = Darwin.read(fileDescriptor, &buffer, count)
            if length > 0 { return Data(buffer[..<length]) }
            if length == 0 || errno != EINTR { return nil }
        }
    }
}
