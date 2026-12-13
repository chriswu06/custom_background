import Foundation
import Network
import os

public enum LoopbackError: Error, Equatable {
    case stateMismatch
    case denied(String)
    case timedOut
}

/// A one-shot HTTP server on 127.0.0.1 that receives the OAuth redirect.
///
/// Connections are accepted from the moment `start()` returns. A callback that arrives before
/// `waitForCode` is called is held, unanswered, until it is. After the first callback (or a
/// timeout or cancellation) the listener stops.
public final class LoopbackServer: Sendable {
    private struct Callback {
        let code: String?
        let state: String?
        let error: String?
    }

    private enum Phase {
        case idle
        case waiting(expectedState: String, continuation: CheckedContinuation<String, Error>)
        /// Carries the error when the server failed or was cancelled before anyone waited.
        case finished(Error?)
    }

    private struct State {
        var port: UInt16 = 0
        var startContinuation: CheckedContinuation<Void, Error>?
        var phase: Phase = .idle
        /// Callbacks received before `waitForCode` was called.
        var heldCallbacks: [(NWConnection, Callback)] = []
        var connections: [ObjectIdentifier: NWConnection] = [:]
    }

    private static let maxRequestBytes = 16 * 1024

    private let listener: NWListener
    /// The only path that is answered.
    private let path: String
    private let queue = DispatchQueue(label: "local.underlay.loopback-server")
    private let state = OSAllocatedUnfairLock(initialState: State())

    private init(listener: NWListener, path: String) {
        self.listener = listener
        self.path = path
    }

    deinit {
        listener.cancel()
        let open = state.withLockUnchecked { Array($0.connections.values) }
        open.forEach { $0.cancel() }
    }

    public static func start(path: String = "/") async throws -> LoopbackServer {
        let parameters = NWParameters.tcp
        parameters.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: .any)
        parameters.acceptLocalOnly = true
        let server = LoopbackServer(listener: try NWListener(using: parameters), path: path)
        try await server.startListening()
        return server
    }

    public var redirectURI: String {
        "http://127.0.0.1:\(state.withLock { $0.port })\(path == "/" ? "" : path)"
    }

    public func waitForCode(expectedState: String, timeout: Duration = .seconds(300)) async throws -> String {
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<String, Error>) in
                let registration: Result<[(NWConnection, Callback)], Error> = state.withLockUnchecked { s in
                    switch s.phase {
                    case .idle:
                        s.phase = .waiting(expectedState: expectedState, continuation: continuation)
                        defer { s.heldCallbacks = [] }
                        return .success(s.heldCallbacks)
                    case .waiting:
                        preconditionFailure("LoopbackServer.waitForCode called twice")
                    case .finished(let error):
                        return .failure(error ?? CancellationError())
                    }
                }
                guard case .success(let held) = registration else {
                    return continuation.resume(with: registration.map { _ in "" })
                }
                queue.asyncAfter(deadline: .now() + Self.dispatchInterval(timeout)) { [weak self] in
                    self?.fail(LoopbackError.timedOut)
                }
                for (connection, callback) in held {
                    deliver(callback, on: connection)
                }
            }
        } onCancel: {
            fail(CancellationError())
        }
    }

    // MARK: - Listener

    private func startListening() async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            state.withLock { $0.startContinuation = continuation }
            listener.stateUpdateHandler = { [weak self] newState in
                self?.listenerStateChanged(newState)
            }
            listener.newConnectionHandler = { [weak self] connection in
                self?.accept(connection)
            }
            listener.start(queue: queue)
        }
    }

    private func listenerStateChanged(_ newState: NWListener.State) {
        switch newState {
        case .ready:
            let port = listener.port?.rawValue ?? 0
            let continuation = state.withLock { s in
                s.port = port
                defer { s.startContinuation = nil }
                return s.startContinuation
            }
            continuation?.resume()
        case .failed(let error):
            listener.cancel()
            let continuation = state.withLock { s in
                defer { s.startContinuation = nil }
                return s.startContinuation
            }
            if let continuation {
                continuation.resume(throwing: error)
            } else {
                fail(error)
            }
        default:
            break
        }
    }

    private func accept(_ connection: NWConnection) {
        guard Self.isLoopback(connection.endpoint) else {
            connection.cancel()
            return
        }
        let id = ObjectIdentifier(connection)
        state.withLockUnchecked { $0.connections[id] = connection }
        connection.stateUpdateHandler = { [weak self] newState in
            switch newState {
            case .failed, .cancelled:
                self?.state.withLockUnchecked { _ = $0.connections.removeValue(forKey: id) }
            default:
                break
            }
        }
        connection.start(queue: queue)
        receive(on: connection, buffer: Data())
    }

    private static func isLoopback(_ endpoint: NWEndpoint) -> Bool {
        guard case .hostPort(let host, _) = endpoint else { return false }
        switch host {
        case .ipv4(let address): return address.isLoopback
        case .ipv6(let address): return address.isLoopback
        default: return false
        }
    }

    // MARK: - HTTP

    private func receive(on connection: NWConnection, buffer: Data) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: Self.maxRequestBytes) { [weak self] content, _, isComplete, error in
            guard let self else { return connection.cancel() }
            var buffer = buffer
            if let content { buffer.append(content) }
            if buffer.range(of: Data("\r\n\r\n".utf8)) != nil {
                self.handleRequest(buffer, on: connection)
            } else if error != nil || isComplete || buffer.count > Self.maxRequestBytes {
                connection.cancel()
            } else {
                self.receive(on: connection, buffer: buffer)
            }
        }
    }

    private func handleRequest(_ request: Data, on connection: NWConnection) {
        let requestLine = String(decoding: request, as: UTF8.self)
            .split(separator: "\r\n", maxSplits: 1, omittingEmptySubsequences: false).first ?? ""
        let parts = requestLine.split(separator: " ")
        guard parts.count == 3, parts[0] == "GET",
              let components = URLComponents(string: String(parts[1])),
              components.path == path
        else {
            return respond(on: connection, status: "404 Not Found", html: nil)
        }
        let items = components.queryItems ?? []
        func value(_ name: String) -> String? { items.first { $0.name == name }?.value }
        let callback = Callback(code: value("code"), state: value("state"), error: value("error"))
        guard callback.code != nil || callback.error != nil else {
            return respond(on: connection, status: "404 Not Found", html: nil)
        }
        deliver(callback, on: connection)
    }

    /// Settles the wait with `callback`, or holds it if nobody is waiting yet.
    private func deliver(_ callback: Callback, on connection: NWConnection) {
        enum Decision {
            case held
            case close
            case settle(expectedState: String, continuation: CheckedContinuation<String, Error>)
        }
        let decision: Decision = state.withLockUnchecked { s in
            switch s.phase {
            case .idle:
                s.heldCallbacks.append((connection, callback))
                return .held
            case .waiting(let expectedState, let continuation):
                s.phase = .finished(nil)
                return .settle(expectedState: expectedState, continuation: continuation)
            case .finished:
                return .close
            }
        }
        guard case .settle(let expectedState, let continuation) = decision else {
            if case .close = decision { connection.cancel() }
            return
        }
        let result = Self.outcome(of: callback, expectedState: expectedState)
        switch result {
        case .success:
            respond(on: connection, status: "200 OK", html: "Signed in to Underlay. You can close this tab.")
        case .failure(let error):
            respond(on: connection, status: "200 OK", html: "Sign-in failed: \(Self.reason(for: error))")
        }
        continuation.resume(with: result.mapError { $0 as Error })
        stop(keeping: connection)
    }

    private static func outcome(of callback: Callback, expectedState: String) -> Result<String, LoopbackError> {
        guard callback.state == expectedState else { return .failure(.stateMismatch) }
        if let error = callback.error { return .failure(.denied(error)) }
        guard let code = callback.code else { return .failure(.denied("missing code")) }
        return .success(code)
    }

    private static func reason(for error: LoopbackError) -> String {
        switch error {
        case .stateMismatch: "state mismatch"
        case .denied(let reason): reason
        case .timedOut: "timed out"
        }
    }

    private func respond(on connection: NWConnection, status: String, html message: String?) {
        let body = message.map {
            Data("<!doctype html><html><head><meta charset=\"utf-8\"><title>Underlay</title></head><body><p>\(Self.escapeHTML($0))</p></body></html>".utf8)
        } ?? Data()
        var head = "HTTP/1.1 \(status)\r\nContent-Length: \(body.count)\r\nConnection: close\r\n"
        if message != nil { head += "Content-Type: text/html; charset=utf-8\r\n" }
        head += "\r\n"
        connection.send(content: Data(head.utf8) + body, contentContext: .finalMessage, isComplete: true,
                        completion: .contentProcessed { _ in connection.cancel() })
    }

    private static func escapeHTML(_ text: String) -> String {
        text.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
    }

    // MARK: - Teardown

    /// Ends a wait (or a not-yet-started one) with `error`, then stops. A no-op once finished,
    /// so a late timer or cancellation cannot cut off a response still being sent.
    private func fail(_ error: Error) {
        enum Transition { case none, stopped, settle(CheckedContinuation<String, Error>) }
        let transition: Transition = state.withLockUnchecked { s in
            switch s.phase {
            case .idle:
                s.phase = .finished(error)
                return .stopped
            case .waiting(_, let continuation):
                s.phase = .finished(nil)
                return .settle(continuation)
            case .finished:
                return .none
            }
        }
        switch transition {
        case .none:
            return
        case .stopped:
            break
        case .settle(let continuation):
            continuation.resume(throwing: error)
        }
        stop(keeping: nil)
    }

    /// Stops the listener and closes every connection except the one still sending its response.
    private func stop(keeping connection: NWConnection?) {
        listener.cancel()
        let others: [NWConnection] = state.withLockUnchecked { s in
            let others = s.connections.values.filter { $0 !== connection }
            s.heldCallbacks = []
            return Array(others)
        }
        others.forEach { $0.cancel() }
    }

    private static func dispatchInterval(_ duration: Duration) -> DispatchTimeInterval {
        let (seconds, attoseconds) = duration.components
        return .nanoseconds(Int(seconds) * 1_000_000_000 + Int(attoseconds / 1_000_000_000))
    }
}
