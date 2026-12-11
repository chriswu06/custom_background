import Foundation
import Testing
@testable import UnderlayCore

private func makeSession(
    storedToken: String? = nil,
    transport: FakeTransport,
    clock: TestClock = TestClock()
) throws -> (AuthSession, InMemoryRefreshTokenStore) {
    let store = InMemoryRefreshTokenStore(token: storedToken)
    let config = try OAuthClientConfig.parse(Fixtures.desktopClientJSON)
    let session = AuthSession(config: config, store: store, transport: transport, now: { clock.now })
    return (session, store)
}

@Test func completeSignInStoresRefreshToken() async throws {
    let transport = FakeTransport()
    transport.enqueue(Fixtures.tokenJSON(access: "A1", refresh: "R1"))
    let (session, store) = try makeSession(transport: transport)

    try await session.completeSignIn(code: "C", redirectURI: "http://127.0.0.1:5555", verifier: "V")

    #expect(try store.load() == "R1")
    #expect(await session.isSignedIn)
    #expect(try await session.accessToken() == "A1")
    #expect(transport.requests.count == 1)
    let fields = formFields(transport.requests[0])
    #expect(fields["grant_type"] == "authorization_code")
    #expect(fields["code"] == "C")
    #expect(fields["code_verifier"] == "V")
}

@Test func refreshesWhenExpiringWithin60s() async throws {
    let clock = TestClock()
    let transport = FakeTransport()
    transport.enqueue(Fixtures.tokenJSON(access: "A1", refresh: "R1"))
    transport.enqueue(Fixtures.tokenJSON(access: "A2"))
    let (session, _) = try makeSession(transport: transport, clock: clock)
    try await session.completeSignIn(code: "C", redirectURI: "http://127.0.0.1:5555", verifier: "V")

    clock.advance(3530) // 69 s left: still fresh
    #expect(try await session.accessToken() == "A1")
    #expect(transport.requests.count == 1)

    clock.advance(20) // 49 s left: refresh
    #expect(try await session.accessToken() == "A2")
    #expect(transport.requests.count == 2)
    let fields = formFields(transport.requests[1])
    #expect(transport.requests[1].httpMethod == "POST")
    #expect(fields["grant_type"] == "refresh_token")
    #expect(fields["refresh_token"] == "R1")
}

@Test func forceRefreshIgnoresFreshCachedToken() async throws {
    let transport = FakeTransport()
    transport.enqueue(Fixtures.tokenJSON(access: "A1", refresh: "R1"))
    transport.enqueue(Fixtures.tokenJSON(access: "A2"))
    let (session, _) = try makeSession(transport: transport)
    try await session.completeSignIn(code: "C", redirectURI: "http://127.0.0.1:5555", verifier: "V")

    #expect(try await session.accessToken(forceRefresh: true) == "A2")
    #expect(transport.requests.count == 2)
}

@Test func refreshKeepsOldRefreshTokenWhenNoneReturned() async throws {
    let transport = FakeTransport()
    transport.enqueue(Fixtures.tokenJSON(access: "A2"))
    let (session, store) = try makeSession(storedToken: "R1", transport: transport)

    #expect(try await session.accessToken() == "A2")
    #expect(try store.load() == "R1")
}

@Test func refreshSavesRotatedRefreshToken() async throws {
    let transport = FakeTransport()
    transport.enqueue(Fixtures.tokenJSON(access: "A2", refresh: "R2"))
    let (session, store) = try makeSession(storedToken: "R1", transport: transport)

    #expect(try await session.accessToken() == "A2")
    #expect(try store.load() == "R2")
}

@Test func concurrentCallersShareOneRefresh() async throws {
    let transport = FakeTransport(latency: .milliseconds(50))
    transport.enqueue(Fixtures.tokenJSON(access: "A2"))
    let (session, _) = try makeSession(storedToken: "R1", transport: transport)

    let tokens = try await withThrowingTaskGroup(of: String.self) { group in
        for _ in 0..<5 { group.addTask { try await session.accessToken() } }
        return try await group.reduce(into: []) { $0.append($1) }
    }

    #expect(tokens == Array(repeating: "A2", count: 5))
    #expect(transport.requests.count == 1)
}

@Test func invalidGrantSignsOut() async throws {
    let transport = FakeTransport()
    transport.enqueue(status: 400, #"{"error":"invalid_grant","error_description":"Token has been expired or revoked."}"#)
    let (session, store) = try makeSession(storedToken: "R1", transport: transport)

    await #expect(throws: AuthError.invalidGrant) { try await session.accessToken() }
    #expect(try store.load() == nil)
    #expect(await session.isSignedIn == false)
}

@Test func otherHTTPErrorsCarryStatusAndDescription() async throws {
    let transport = FakeTransport()
    transport.enqueue(status: 401, #"{"error":"invalid_client","error_description":"The OAuth client was not found."}"#)
    transport.enqueue(status: 500, "upstream exploded")
    let (session, store) = try makeSession(storedToken: "R1", transport: transport)

    await #expect(throws: AuthError.http(401, "The OAuth client was not found.")) { try await session.accessToken() }
    await #expect(throws: AuthError.http(500, "upstream exploded")) { try await session.accessToken() }
    #expect(try store.load() == "R1")
}

@Test func noRefreshTokenThrowsSignedOut() async throws {
    let transport = FakeTransport()
    let (session, _) = try makeSession(transport: transport)

    #expect(await session.isSignedIn == false)
    await #expect(throws: AuthError.signedOut) { try await session.accessToken() }
    #expect(transport.requests.isEmpty)
}

@Test func signOutClearsTokens() async throws {
    let transport = FakeTransport()
    transport.enqueue(Fixtures.tokenJSON(access: "A1", refresh: "R1"))
    let (session, store) = try makeSession(transport: transport)
    try await session.completeSignIn(code: "C", redirectURI: "http://127.0.0.1:5555", verifier: "V")

    try await session.signOut()

    #expect(try store.load() == nil)
    #expect(await session.isSignedIn == false)
    await #expect(throws: AuthError.signedOut) { try await session.accessToken() }
}
