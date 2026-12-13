import Foundation

/// Sends requests to the Web API as the signed-in user, and none at all while Spotify wants a pause.
actor SpotifyConnection {
    /// A rate limit this short is waited for; a longer one is the user's to know about.
    private static let longestWait: TimeInterval = 5
    private static let attempts = 3

    private let auth: SpotifyAuth
    private let transport: any HTTPTransport
    private let now: @Sendable () -> Date
    private let sleep: @Sendable (Duration) async throws -> Void
    private var pause: (until: Date, error: SpotifyError)?

    init(auth: SpotifyAuth, transport: any HTTPTransport, now: @escaping @Sendable () -> Date,
         sleep: @escaping @Sendable (Duration) async throws -> Void) {
        self.auth = auth
        self.transport = transport
        self.now = now
        self.sleep = sleep
    }

    func send(_ request: URLRequest) async throws -> Data {
        var attempt = 1
        while true {
            try await waitForPause()
            var (data, response) = try await perform(request, token: try await auth.accessToken())
            if response.statusCode == 401 {
                (data, response) = try await perform(request, token: try await auth.accessToken(forceRefresh: true))
                if response.statusCode == 401 { throw SpotifyError.signedOut }
            }
            if (200..<300).contains(response.statusCode) { return data }
            guard response.statusCode == 429 else {
                let isCommand = request.httpMethod != "GET" && request.url?.path.hasPrefix("/v1/me/player") == true
                throw SpotifyFailure.error(status: response.statusCode, body: data, isPlayerCommand: isCommand)
            }
            let error = stopFor(response, data)
            // It was refused, so sending it again can't do anything twice.
            guard case .rateLimited = error, attempt < Self.attempts else { throw error }
            attempt += 1
        }
    }

    private func waitForPause() async throws {
        while let pause, pause.until > now() {
            let rest = pause.until.timeIntervalSince(now())
            guard case .rateLimited = pause.error, rest <= Self.longestWait else { throw pause.error }
            try await sleep(.seconds(rest))
        }
        pause = nil
    }

    private func stopFor(_ response: HTTPURLResponse, _ data: Data) -> SpotifyError {
        let isQuota = (try? JSONDecoder().decode(SpotifyFailure.self, from: data))?.error.reason == "QUOTA_EXCEEDED"
        let seconds = retryAfter(response) ?? (isQuota ? 3600 : 1)
        let until = now().addingTimeInterval(seconds)
        let error = isQuota ? SpotifyError.quota(until: until) : .rateLimited(until: until)
        if pause.map({ $0.until < until }) ?? true { pause = (until, error) }
        return error
    }

    private func perform(_ request: URLRequest, token: String) async throws -> (Data, HTTPURLResponse) {
        var request = request
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        return try await transport.send(request)
    }
}

/// The seconds a server asks to wait, if it says so in a way that makes sense.
func retryAfter(_ response: HTTPURLResponse) -> TimeInterval? {
    response.value(forHTTPHeaderField: "Retry-After").flatMap(Double.init).flatMap { $0.isFinite && $0 >= 0 ? $0 : nil }
}
