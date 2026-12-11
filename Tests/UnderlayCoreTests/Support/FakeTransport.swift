import Foundation
import os
@testable import UnderlayCore

/// Records every request and answers from a FIFO of canned responses, or from a handler.
final class FakeTransport: HTTPTransport {
    private struct State {
        var responses: [(status: Int, body: Data)]
        var requests: [URLRequest] = []
    }

    private let state: OSAllocatedUnfairLock<State>
    private let handler: (@Sendable (URLRequest) -> (Int, Data))?
    private let latency: Duration

    init(responses: [(status: Int, body: Data)] = [], latency: Duration = .zero) {
        state = OSAllocatedUnfairLock(initialState: State(responses: responses))
        handler = nil
        self.latency = latency
    }

    init(handler: @escaping @Sendable (URLRequest) -> (Int, Data)) {
        state = OSAllocatedUnfairLock(initialState: State(responses: []))
        self.handler = handler
        latency = .zero
    }

    var requests: [URLRequest] { state.withLock { $0.requests } }

    func enqueue(status: Int = 200, _ json: String) {
        state.withLock { $0.responses.append((status, Data(json.utf8))) }
    }

    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let handler = handler
        let (status, body) = try state.withLock { s -> (Int, Data) in
            s.requests.append(request)
            if let handler { return handler(request) }
            guard !s.responses.isEmpty else { throw URLError(.resourceUnavailable) }
            return s.responses.removeFirst()
        }
        if latency > .zero { try await Task.sleep(for: latency) }
        let response = HTTPURLResponse(
            url: request.url!, statusCode: status, httpVersion: "HTTP/1.1",
            headerFields: ["Content-Type": "application/json"]
        )!
        return (body, response)
    }
}
