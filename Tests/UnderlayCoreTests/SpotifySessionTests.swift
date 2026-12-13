import Foundation
import os
import Testing
@testable import UnderlayCore

private let clientID = "0123456789abcdef0123456789abcdef"

@MainActor @Suite struct SpotifySessionTests {
    private let defaults = freshSuite()
    private let tokens = InMemoryRefreshTokenStore()
    private let answers = SpotifyTransport { request, _ in
        request.url!.host() == "api.spotify.com" ? (200, [:], #"{"id":"me","display_name":"Me"}"#)
            : (200, [:], Fixtures.tokenJSON(access: "A", refresh: "R"))
    }

    private func session(browser: @escaping @Sendable (URL) async -> Void = { _ in }) -> SpotifySession {
        let (tokens, answers) = (tokens, answers)
        return SpotifySession(defaults: defaults) { .live(clientID: $0, tokens: tokens, transport: answers, openURL: browser) }
    }

    private static let agree: @Sendable (URL) async -> Void = { url in
        let query = queryDict(URLRequest(url: url))
        let back = URL(string: "\(query["redirect_uri"]!)?code=C&state=\(query["state"]!)")!
        Task.detached { _ = try? await URLSession.shared.data(from: back) }
    }

    @Test func needsAClientIDFirst() async {
        let session = session()
        await session.start()
        #expect(session.phase == .noClient)
        session.clientID = "  \(clientID)\n"
        #expect(session.clientID == clientID)
        #expect(session.phase == .signedOut)
        #expect(defaults.string(forKey: "spotify.clientID") == clientID)
        session.clientID = "not one"
        #expect(session.phase == .noClient)
    }

    @Test func signsInAndOut() async throws {
        let session = session(browser: Self.agree)
        session.clientID = clientID
        await session.signIn()
        #expect(session.phase == .signedIn)
        #expect(session.message == nil)
        #expect(session.service != nil)
        #expect(try tokens.load() == "R")
        await eventually { session.profile == SpotifyProfile(id: "me", name: "Me") }

        await session.signOut()
        #expect(session.phase == .signedOut && session.service == nil && session.profile == nil)
        #expect(try tokens.load() == nil)
    }

    @Test func isStillSignedInAfterARestart() async throws {
        defaults.set(clientID, forKey: "spotify.clientID")
        try tokens.save("R")
        let session = session()
        await session.start()
        #expect(session.phase == .signedIn)
    }

    @Test func aCancelledSignInSaysNothing() async {
        let session = session()
        session.clientID = clientID
        let attempt = Task { await session.signIn() }
        await eventually { session.phase == .waitingForBrowser }
        session.cancelSignIn()
        await attempt.value
        #expect(session.phase == .signedOut && session.message == nil)
    }

    @Test func aRefusedSignInSaysWhy() async {
        let session = session { url in
            let query = queryDict(URLRequest(url: url))
            let back = URL(string: "\(query["redirect_uri"]!)?error=access_denied&state=\(query["state"]!)")!
            Task.detached { _ = try? await URLSession.shared.data(from: back) }
        }
        session.clientID = clientID
        await session.signIn()
        #expect(session.phase == .signedOut)
        #expect(session.message?.contains("didn't allow it") == true)
    }

    @Test func anEndedSignInLeadsBackToTheStart() async throws {
        defaults.set(clientID, forKey: "spotify.clientID")
        try tokens.save("R")
        let session = session()
        await session.start()
        session.handle(SpotifyError.noDevice)
        #expect(session.phase == .signedIn)
        session.handle(SpotifyError.signedOut)
        #expect(session.phase == .signedOut && session.service == nil)
        #expect(session.message != nil)
    }

    @Test func lyricsAreOnUntilTurnedOff() {
        #expect(session().showsLyrics)
        session().showsLyrics = false
        #expect(!session().showsLyrics)
    }
}
