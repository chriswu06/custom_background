import Foundation
import os
import Testing
@testable import UnderlayCore

@Suite struct SpotifyAuthTests {
    private let clock = TestClock()

    private func token(_ access: String, refresh: String? = nil) -> SpotifyTransport.Answer {
        (200, [:], Fixtures.tokenJSON(access: access, refresh: refresh, expiresIn: 3600, scope: ""))
    }

    private func auth(_ transport: SpotifyTransport, stored: String? = nil) -> (SpotifyAuth, InMemoryRefreshTokenStore) {
        let store = InMemoryRefreshTokenStore(token: stored)
        let clock = clock
        return (SpotifyAuth(clientID: "client", store: store, transport: transport, now: { clock.now }), store)
    }

    @Test func signInAsksForTheRightThingsAndKeepsOnlyTheRefreshToken() async throws {
        let transport = SpotifyTransport([token("A1", refresh: "R1")])
        let (auth, store) = auth(transport)
        let opened = OSAllocatedUnfairLock<[String: String]>(initialState: [:])

        try await auth.signIn { url in
            #expect(url.absoluteString.hasPrefix("https://accounts.spotify.com/authorize?"))
            let query = queryDict(URLRequest(url: url))
            opened.withLock { $0 = query }
            let back = URL(string: "\(query["redirect_uri"]!)?code=C&state=\(query["state"]!)")!
            Task.detached { _ = try? await URLSession.shared.data(from: back) }
        }

        let asked = opened.withLock { $0 }
        #expect(asked["client_id"] == "client")
        #expect(asked["response_type"] == "code")
        #expect(asked["code_challenge_method"] == "S256")
        #expect(asked["redirect_uri"]!.wholeMatch(of: /http:\/\/127\.0\.0\.1:\d+\/callback/) != nil)
        #expect(asked["scope"]!.split(separator: " ").contains("user-modify-playback-state"))
        let sent = formFields(transport.requests[0])
        #expect(transport.lines == ["POST https://accounts.spotify.com/api/token"])
        #expect(sent["grant_type"] == "authorization_code")
        #expect(sent["code"] == "C")
        #expect(sent["client_id"] == "client")
        #expect(sent["client_secret"] == nil)
        #expect(sent["redirect_uri"] == asked["redirect_uri"])
        #expect(PKCE.challenge(for: sent["code_verifier"]!) == asked["code_challenge"])
        #expect(try store.load() == "R1")
        #expect(try await auth.accessToken() == "A1")
        #expect(transport.requests.count == 1)
    }

    @Test func aForgedAnswerIsRefused() async throws {
        let (auth, store) = auth(SpotifyTransport([token("A1", refresh: "R1")]))
        await #expect(throws: LoopbackError.stateMismatch) {
            try await auth.signIn { url in
                let back = URL(string: "\(queryDict(URLRequest(url: url))["redirect_uri"]!)?code=C&state=forged")!
                Task.detached { _ = try? await URLSession.shared.data(from: back) }
            }
        }
        #expect(try store.load() == nil)
    }

    @Test func refreshesBeforeTheTokenEndsAndKeepsTheNewRefreshToken() async throws {
        let transport = SpotifyTransport([token("A1", refresh: "R2"), token("A2")])
        let (auth, store) = auth(transport, stored: "R1")
        #expect(try await auth.accessToken() == "A1")
        #expect(formFields(transport.requests[0]) == ["grant_type": "refresh_token", "refresh_token": "R1", "client_id": "client"])
        #expect(try store.load() == "R2")
        clock.advance(3500)
        #expect(try await auth.accessToken() == "A1")
        clock.advance(60)
        #expect(try await auth.accessToken() == "A2")
        #expect(try store.load() == "R2")
    }

    @Test func requestsAtTheSameTimeShareOneRefresh() async throws {
        let transport = SpotifyTransport { _, count in
            try await Task.sleep(for: .milliseconds(50))
            return (200, [:], Fixtures.tokenJSON(access: "A\(count)"))
        }
        let (auth, _) = auth(transport, stored: "R1")
        async let first = auth.accessToken()
        async let second = auth.accessToken()
        #expect(try await [first, second] == ["A1", "A1"])
    }

    @Test func anEndedSignInIsForgottenButATroubledServerIsNot() async throws {
        let (ended, endedStore) = auth(SpotifyTransport([(400, [:], #"{"error":"invalid_grant"}"#)]), stored: "R1")
        await #expect(throws: SpotifyError.signedOut) { try await ended.accessToken() }
        #expect(try endedStore.load() == nil)

        let (down, downStore) = auth(SpotifyTransport([(503, [:], "busy")]), stored: "R1")
        await #expect(throws: SpotifyError.http(status: 503, message: "busy")) { try await down.accessToken() }
        #expect(try downStore.load() == "R1")

        let (wrong, wrongStore) = auth(SpotifyTransport([(400, [:], #"{"error":"invalid_client"}"#)]), stored: "R1")
        await #expect(throws: SpotifyError.unknownClient) { try await wrong.accessToken() }
        #expect(try wrongStore.load() == "R1")
    }

    @Test func signingOutDeletesTheTokenAndDropsARunningRefresh() async throws {
        let transport = SpotifyTransport { _, _ in
            try await Task.sleep(for: .milliseconds(100))
            return (200, [:], Fixtures.tokenJSON(access: "A1", refresh: "R2"))
        }
        let (auth, store) = auth(transport, stored: "R1")
        let refresh = Task { try await auth.accessToken() }
        try await Task.sleep(for: .milliseconds(30))
        try await auth.signOut()
        await #expect(throws: SpotifyError.signedOut) { try await refresh.value }
        #expect(try store.load() == nil)
    }
}
