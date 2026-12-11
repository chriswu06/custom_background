import Foundation
import os
import Testing
@testable import UnderlayCore

@Test func endToEndWithFakeBrowser() async throws {
    let config = try OAuthClientConfig.parse(Fixtures.desktopClientJSON)
    let transport = FakeTransport()
    transport.enqueue(Fixtures.tokenJSON(access: "A1", refresh: "R1"))
    let store = InMemoryRefreshTokenStore()
    let session = AuthSession(config: config, store: store, transport: transport)
    let openedURL = OSAllocatedUnfairLock<URL?>(initialState: nil)

    try await SignInFlow.run(session: session, config: config) { url in
        openedURL.withLock { $0 = url }
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        let redirectURI = items.first { $0.name == "redirect_uri" }!.value!
        let state = items.first { $0.name == "state" }!.value!
        var callback = URLComponents(string: redirectURI)!
        callback.queryItems = [URLQueryItem(name: "code", value: "C"), URLQueryItem(name: "state", value: state)]
        let callbackURL = callback.url!
        Task.detached { _ = try? await URLSession.shared.data(from: callbackURL) }
    }

    let authURL = try #require(openedURL.withLock { $0 })
    let authItems = Dictionary(uniqueKeysWithValues: URLComponents(url: authURL, resolvingAgainstBaseURL: false)!
        .queryItems!.map { ($0.name, $0.value!) })
    #expect(authURL.absoluteString.hasPrefix(config.authURI.absoluteString))
    #expect(authItems["redirect_uri"]!.hasPrefix("http://127.0.0.1:"))

    #expect(transport.requests.count == 1)
    let exchange = formFields(transport.requests[0])
    #expect(exchange["grant_type"] == "authorization_code")
    #expect(exchange["code"] == "C")
    #expect(exchange["redirect_uri"] == authItems["redirect_uri"])
    let verifier = try #require(exchange["code_verifier"])
    #expect(PKCE.challenge(for: verifier) == authItems["code_challenge"])

    #expect(try store.load() == "R1")
    #expect(try await session.accessToken() == "A1")
}
