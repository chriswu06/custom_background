import Foundation
import os

/// Waits for the one answer of a request, which may come on any thread. A cancelled request may never
/// answer, so cancelling the task answers here.
public final class PhotoAnswer<Value: Sendable>: Sendable {
    private struct State: Sendable {
        var result: Result<Value, PhotoError>?
        var waiting: CheckedContinuation<Result<Value, PhotoError>, Never>?
    }

    private let state = OSAllocatedUnfairLock(initialState: State())

    public init() {}

    /// - Parameter start: Starts the request and returns what ends it early.
    @discardableResult
    public func value(_ start: sending (PhotoAnswer) -> @Sendable () -> Void) async throws(PhotoError) -> Value {
        if Task.isCancelled { throw .failed(nil) }
        let cancel = start(self)
        let result = await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                let result = state.withLock { state in
                    if state.result == nil { state.waiting = continuation }
                    return state.result
                }
                if let result { continuation.resume(returning: result) }
            }
        } onCancel: {
            finish(.failure(.failed(nil)))
        }
        // Nobody wants what may still come, for example after the disk was full.
        if case .failure = result { cancel() }
        return try result.get()
    }

    /// Only the first one counts.
    public func finish(_ result: Result<Value, PhotoError>) {
        let waiting = state.withLock { state in
            guard state.result == nil else { return nil as CheckedContinuation<Result<Value, PhotoError>, Never>? }
            state.result = result
            defer { state.waiting = nil }
            return state.waiting
        }
        waiting?.resume(returning: result)
    }

    /// Passes progress on to the main actor. What arrives there after the answer is left out, or it would
    /// look like a download that never ends.
    public func reporting(_ progress: @escaping PhotoProgress) -> @Sendable (Double) -> Void {
        { value in
            Task { @MainActor in
                if self.state.withLock({ $0.result == nil }) { progress(value) }
            }
        }
    }
}

/// Writes a file piece by piece. The pieces come on another thread than the one that ends it.
public final class PhotoFileWriter: Sendable {
    private let handle: OSAllocatedUnfairLock<FileHandle?>

    public init(_ file: URL) throws {
        try Data().write(to: file)
        handle = OSAllocatedUnfairLock(uncheckedState: try FileHandle(forWritingTo: file))
    }

    public func write(_ data: Data) throws {
        try handle.withLock { handle in
            guard let handle else { throw CancellationError() }
            try handle.write(contentsOf: data)
        }
    }

    public func close() {
        handle.withLock { handle in
            try? handle?.close()
            handle = nil
        }
    }
}
