import Foundation

/// The desktop-app OAuth sign-in: loopback redirect plus PKCE.
public struct SignInFlow {
    public static func run(
        session: AuthSession,
        config: OAuthClientConfig,
        openURL: @Sendable (URL) async -> Void
    ) async throws {
        let server = try await LoopbackServer.start()
        let verifier = PKCE.makeVerifier()
        let state = PKCE.makeState()
        let authURL = OAuthURLs.authorizationURL(
            config: config,
            redirectURI: server.redirectURI,
            challenge: PKCE.challenge(for: verifier),
            state: state
        )
        await openURL(authURL)
        let code = try await server.waitForCode(expectedState: state)
        try await session.completeSignIn(code: code, redirectURI: server.redirectURI, verifier: verifier)
    }
}
