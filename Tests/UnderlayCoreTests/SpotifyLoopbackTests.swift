import Foundation
import Testing
@testable import UnderlayCore

@Suite struct SpotifyLoopbackTests {
    /// Spotify compares the path with the registered address, and only lets the port differ.
    @Test func answersOnTheGivenPathOnly() async throws {
        let server = try await LoopbackServer.start(path: "/callback")
        let address = server.redirectURI
        #expect(address.hasPrefix("http://127.0.0.1:") && address.hasSuffix("/callback"))
        let waiter = Task { try await server.waitForCode(expectedState: "s") }

        let root = address.replacingOccurrences(of: "/callback", with: "/?code=A&state=s")
        let (_, refused) = try await URLSession.shared.data(from: URL(string: root)!)
        #expect((refused as? HTTPURLResponse)?.statusCode == 404)
        _ = try await URLSession.shared.data(from: URL(string: address + "?code=B&state=s")!)
        #expect(try await waiter.value == "B")
    }
}
