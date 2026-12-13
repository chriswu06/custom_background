import Foundation

public enum AuthError: Error, Equatable {
    case signedOut
    case invalidGrant
    /// The user left the Calendar permission unticked on Google's page.
    case calendarNotAllowed
    case http(Int, String)
}

/// Owns the OAuth tokens: the refresh token lives in `store`, the access token only in memory.
public actor AuthSession {
    /// A cached access token is refreshed once it has this little time left.
    static let refreshMargin: TimeInterval = 60

    private let config: OAuthClientConfig
    private let store: RefreshTokenStore
    private let transport: HTTPTransport
    private let now: @Sendable () -> Date

    private var cached: (token: String, expiry: Date)?
    private var refreshTask: Task<String, Error>?
    /// Bumped on sign-in and sign-out so a refresh that started before either discards its result.
    private var generation = 0

    public init(
        config: OAuthClientConfig,
        store: RefreshTokenStore,
        transport: HTTPTransport,
        now: @Sendable @escaping () -> Date = Date.init
    ) {
        self.config = config
        self.store = store
        self.transport = transport
        self.now = now
    }

    /// Test hook: starts with an access token already cached.
    init(
        config: OAuthClientConfig,
        store: RefreshTokenStore,
        transport: HTTPTransport,
        now: @Sendable @escaping () -> Date = Date.init,
        seededAccessToken: String,
        expiresAt: Date
    ) {
        self.config = config
        self.store = store
        self.transport = transport
        self.now = now
        cached = (seededAccessToken, expiresAt)
    }

    public var isSignedIn: Bool {
        (try? store.load()) != nil
    }

    public func completeSignIn(code: String, redirectURI: String, verifier: String) async throws {
        let request = OAuthURLs.codeExchangeRequest(config: config, code: code, redirectURI: redirectURI, verifier: verifier)
        let response = try await requestToken(request)
        // Checked before anything is saved, so a working sign-in survives.
        if let scope = response.scope, !scope.split(separator: " ").contains(Substring(OAuthURLs.calendarScope)) {
            throw AuthError.calendarNotAllowed
        }
        if let refreshToken = response.refreshToken {
            try store.save(refreshToken)
        }
        generation += 1
        refreshTask = nil
        cache(response)
    }

    public func accessToken(forceRefresh: Bool = false) async throws -> String {
        if !forceRefresh, let cached, cached.expiry.timeIntervalSince(now()) > Self.refreshMargin {
            return cached.token
        }
        if let refreshTask {
            return try await refreshTask.value
        }
        let task = Task { try await self.refresh() }
        refreshTask = task
        defer {
            if refreshTask == task { refreshTask = nil }
        }
        return try await task.value
    }

    public func signOut() throws {
        generation += 1
        cached = nil
        refreshTask = nil
        try store.delete()
    }

    private func refresh() async throws -> String {
        guard let refreshToken = try store.load() else { throw AuthError.signedOut }
        let startedGeneration = generation
        let response: TokenResponse
        do {
            response = try await requestToken(OAuthURLs.refreshRequest(config: config, refreshToken: refreshToken))
        } catch AuthError.invalidGrant where startedGeneration == generation {
            cached = nil
            try? store.delete()
            throw AuthError.invalidGrant
        } catch AuthError.invalidGrant {
            return try await accessToken()
        }
        guard startedGeneration == generation else { return try await accessToken() }
        if let rotated = response.refreshToken {
            try store.save(rotated)
        }
        cache(response)
        return response.accessToken
    }

    private func cache(_ response: TokenResponse) {
        cached = (response.accessToken, now().addingTimeInterval(response.expiresIn))
    }

    private func requestToken(_ request: URLRequest) async throws -> TokenResponse {
        let (data, response) = try await transport.send(request)
        guard (200..<300).contains(response.statusCode) else {
            let failure = try? JSONDecoder().decode(TokenErrorResponse.self, from: data)
            if failure?.error == "invalid_grant" { throw AuthError.invalidGrant }
            let message = failure?.errorDescription ?? failure?.error ?? String(decoding: data, as: UTF8.self)
            throw AuthError.http(response.statusCode, message)
        }
        return try JSONDecoder().decode(TokenResponse.self, from: data)
    }
}

private struct TokenResponse: Decodable {
    let accessToken: String
    let expiresIn: TimeInterval
    let refreshToken: String?
    /// What the user allowed, separated by spaces.
    let scope: String?

    enum CodingKeys: String, CodingKey {
        case accessToken = "access_token"
        case expiresIn = "expires_in"
        case refreshToken = "refresh_token"
        case scope
    }
}

private struct TokenErrorResponse: Decodable {
    let error: String?
    let errorDescription: String?

    enum CodingKeys: String, CodingKey {
        case error
        case errorDescription = "error_description"
    }
}
