import Foundation

/// Signs in to Spotify with PKCE and hands out access tokens. The refresh token lives in `store`, the
/// access token only in memory. Like `AuthSession`, but Spotify's apps of this kind have no client secret.
public actor SpotifyAuth {
    /// What the user registers for the app. Only the port may differ in a request.
    public static let registeredRedirect = "http://127.0.0.1:8000/callback"

    static let scopes = [
        "user-read-playback-state", "user-modify-playback-state",
        "playlist-read-private", "playlist-read-collaborative", "playlist-modify-private", "playlist-modify-public",
        "user-library-read", "user-library-modify", "user-follow-read", "user-follow-modify",
        // Since 2026-12-14, for Recently Played beside the player; a sign-in from before lacks it.
        "user-read-recently-played",
    ]

    private static let authorizePage = URL(string: "https://accounts.spotify.com/authorize")!
    private static let tokenAddress = URL(string: "https://accounts.spotify.com/api/token")!

    private let clientID: String
    private let store: any RefreshTokenStore
    private let transport: any HTTPTransport
    private let now: @Sendable () -> Date

    private var cached: (token: String, expiry: Date)?
    private var refreshTask: Task<String, any Error>?
    /// Bumped on sign-in and sign-out, so that a refresh from before drops its result.
    private var generation = 0

    public init(clientID: String, store: any RefreshTokenStore, transport: any HTTPTransport,
                now: @escaping @Sendable () -> Date = Date.init) {
        self.clientID = clientID
        self.store = store
        self.transport = transport
        self.now = now
    }

    public var isSignedIn: Bool { (try? store.load()) != nil }

    /// Opens Spotify's page with `openURL` and waits until the user has agreed there.
    public func signIn(openURL: @Sendable (URL) async -> Void) async throws {
        let server = try await LoopbackServer.start(path: "/callback")
        let (verifier, state) = (PKCE.makeVerifier(), PKCE.makeState())
        var page = URLComponents(url: Self.authorizePage, resolvingAgainstBaseURL: false)!
        page.queryItems = [
            URLQueryItem(name: "client_id", value: clientID),
            URLQueryItem(name: "response_type", value: "code"),
            URLQueryItem(name: "redirect_uri", value: server.redirectURI),
            URLQueryItem(name: "state", value: state),
            URLQueryItem(name: "scope", value: Self.scopes.joined(separator: " ")),
            URLQueryItem(name: "code_challenge_method", value: "S256"),
            URLQueryItem(name: "code_challenge", value: PKCE.challenge(for: verifier)),
        ]
        await openURL(page.url!)
        let code = try await server.waitForCode(expectedState: state)
        let answer = try await requestToken([
            ("grant_type", "authorization_code"), ("code", code), ("redirect_uri", server.redirectURI),
            ("client_id", clientID), ("code_verifier", verifier),
        ])
        try Task.checkCancellation()
        guard let refreshToken = answer.refreshToken else { throw SpotifyError.signedOut }
        try store.save(refreshToken)
        generation += 1
        refreshTask = nil
        cache(answer)
    }

    public func accessToken(forceRefresh: Bool = false) async throws -> String {
        if !forceRefresh, let cached, cached.expiry.timeIntervalSince(now()) > AuthSession.refreshMargin { return cached.token }
        if let refreshTask { return try await refreshTask.value }
        let task = Task { try await refresh() }
        refreshTask = task
        defer { if refreshTask == task { refreshTask = nil } }
        return try await task.value
    }

    public func signOut() throws {
        generation += 1
        cached = nil
        refreshTask = nil
        try store.delete()
    }

    private func refresh() async throws -> String {
        guard let refreshToken = try store.load() else { throw SpotifyError.signedOut }
        let started = generation
        let answer: TokenAnswer
        do {
            answer = try await requestToken([
                ("grant_type", "refresh_token"), ("refresh_token", refreshToken), ("client_id", clientID),
            ])
        } catch SpotifyError.signedOut where started == generation {
            // It ended after 180 days, or the user took the permission back.
            try? signOut()
            throw SpotifyError.signedOut
        }
        guard started == generation else { return try await accessToken() }
        if let replaced = answer.refreshToken { try store.save(replaced) }
        cache(answer)
        return answer.accessToken
    }

    private func cache(_ answer: TokenAnswer) {
        cached = (answer.accessToken, now().addingTimeInterval(answer.expiresIn))
    }

    private func requestToken(_ fields: [(String, String)]) async throws -> TokenAnswer {
        let (data, response) = try await transport.send(OAuthURLs.formRequest(url: Self.tokenAddress, fields: fields))
        guard (200..<300).contains(response.statusCode) else {
            let failure = try? JSONDecoder().decode(TokenRefusal.self, from: data)
            switch failure?.error {
            case "invalid_grant": throw SpotifyError.signedOut
            case "invalid_client": throw SpotifyError.unknownClient
            default:
                throw SpotifyError.http(status: response.statusCode, message: failure?.description
                    ?? failure?.error ?? String(decoding: data.prefix(200), as: UTF8.self))
            }
        }
        return try JSONDecoder().decode(TokenAnswer.self, from: data)
    }

    private struct TokenAnswer: Decodable {
        let accessToken: String
        let expiresIn: TimeInterval
        let refreshToken: String?

        enum CodingKeys: String, CodingKey {
            case accessToken = "access_token", expiresIn = "expires_in", refreshToken = "refresh_token"
        }
    }

    private struct TokenRefusal: Decodable {
        let error: String?
        let description: String?

        enum CodingKeys: String, CodingKey {
            case error, description = "error_description"
        }
    }
}
