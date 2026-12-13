import Foundation
import os
import Testing
@testable import UnderlayCore

extension SpotifyItem {
    static func song(_ id: String, seconds: Double = 180, artists: [String] = ["Artist"], album: String = "Album") -> SpotifyItem {
        SpotifyItem(kind: .track, id: id, uri: "spotify:track:\(id)", name: "Song \(id)", artists: artists, collection: album, duration: seconds)
    }
}

/// Answers from a handler that can also set headers, and records the requests.
final class SpotifyTransport: HTTPTransport {
    typealias Answer = (status: Int, headers: [String: String], body: String)

    private let recorded = OSAllocatedUnfairLock<[URLRequest]>(initialState: [])
    private let handler: @Sendable (URLRequest, _ count: Int) async throws -> Answer

    init(_ handler: @escaping @Sendable (URLRequest, _ count: Int) async throws -> Answer) { self.handler = handler }

    /// The same answers one after the other; the last one repeats.
    convenience init(_ answers: [Answer]) {
        self.init { _, count in answers[min(count, answers.count) - 1] }
    }

    var requests: [URLRequest] { recorded.withLock { $0 } }
    var lines: [String] { requests.map { "\($0.httpMethod ?? "") \($0.url!.absoluteString)" } }

    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let count = recorded.withLock { $0.append(request); return $0.count }
        let answer = try await handler(request, count)
        return (Data(answer.body.utf8),
                HTTPURLResponse(url: request.url!, statusCode: answer.status, httpVersion: nil, headerFields: answer.headers)!)
    }
}

/// Waits until `condition` holds; fails the test if it doesn't within two seconds.
@MainActor
func eventually(_ what: Comment = "condition", _ condition: () -> Bool, sourceLocation: SourceLocation = #_sourceLocation) async {
    for _ in 0..<200 {
        if condition() { return }
        try? await Task.sleep(for: .milliseconds(10))
    }
    Issue.record("never happened: \(what)", sourceLocation: sourceLocation)
}
