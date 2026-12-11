import Foundation
import Testing
@testable import UnderlayCore

private func get(_ server: LoopbackServer, _ pathAndQuery: String) async throws -> (status: Int, body: String) {
    let (data, response) = try await URLSession.shared.data(from: URL(string: server.redirectURI + pathAndQuery)!)
    return ((response as! HTTPURLResponse).statusCode, String(decoding: data, as: UTF8.self))
}

@Test func redirectURIIsLoopbackWithPort() async throws {
    let server = try await LoopbackServer.start()
    let url = try #require(URL(string: server.redirectURI))
    #expect(url.scheme == "http")
    #expect(url.host == "127.0.0.1")
    #expect((url.port ?? 0) > 0)
    #expect(url.path.isEmpty)
}

@Test func returnsCodeOnMatchingState() async throws {
    let server = try await LoopbackServer.start()
    async let code = server.waitForCode(expectedState: "s1")
    let (data, resp) = try await URLSession.shared.data(from: URL(string: server.redirectURI + "/?code=abc%2F1&state=s1")!)
    #expect((resp as! HTTPURLResponse).statusCode == 200)
    #expect((resp as! HTTPURLResponse).value(forHTTPHeaderField: "Content-Type")?.hasPrefix("text/html") == true)
    #expect(String(decoding: data, as: UTF8.self).contains("Signed in to Underlay. You can close this tab."))
    #expect(try await code == "abc/1")
}

@Test func callbackBeforeWaitIsHeldUntilWaitStarts() async throws {
    let server = try await LoopbackServer.start()
    let browser = Task { try await get(server, "/?code=early&state=s1") }
    try await Task.sleep(for: .milliseconds(100))

    #expect(try await server.waitForCode(expectedState: "s1") == "early")
    #expect(try await browser.value.status == 200)
}

@Test func ignoresFaviconThenAcceptsCode() async throws {
    let server = try await LoopbackServer.start()
    let waiter = Task { try await server.waitForCode(expectedState: "s1") }

    #expect(try await get(server, "/favicon.ico").status == 404)
    #expect(try await get(server, "/").status == 404)
    let callback = try await get(server, "/?code=C&state=s1")

    #expect(callback.status == 200)
    #expect(try await waiter.value == "C")
}

@Test func stateMismatchThrows() async throws {
    let server = try await LoopbackServer.start()
    let waiter = Task { try await server.waitForCode(expectedState: "s1") }

    let page = try await get(server, "/?code=C&state=forged")

    #expect(page.status == 200)
    #expect(page.body.contains("Sign-in failed: state mismatch"))
    await #expect(throws: LoopbackError.stateMismatch) { try await waiter.value }
}

@Test func accessDeniedThrows() async throws {
    let server = try await LoopbackServer.start()
    let waiter = Task { try await server.waitForCode(expectedState: "s1") }

    let page = try await get(server, "/?error=access_denied&state=s1")

    #expect(page.status == 200)
    #expect(page.body.contains("Sign-in failed: access_denied"))
    await #expect(throws: LoopbackError.denied("access_denied")) { try await waiter.value }
}

@Test func timesOut() async throws {
    let server = try await LoopbackServer.start()
    let start = ContinuousClock.now
    await #expect(throws: LoopbackError.timedOut) {
        try await server.waitForCode(expectedState: "s1", timeout: .milliseconds(200))
    }
    #expect(ContinuousClock.now - start < .seconds(2))
}

@Test func stopsListeningAfterCallback() async throws {
    let server = try await LoopbackServer.start()
    let waiter = Task { try await server.waitForCode(expectedState: "s1") }
    _ = try await get(server, "/?code=C&state=s1")
    _ = try await waiter.value

    var request = URLRequest(url: URL(string: server.redirectURI + "/?code=D&state=s1")!)
    request.timeoutInterval = 2
    await #expect(throws: URLError.self) { try await URLSession.shared.data(for: request) }
}

@Test func cancellingWaitThrowsCancellation() async throws {
    let server = try await LoopbackServer.start()
    let waiter = Task { try await server.waitForCode(expectedState: "s1") }
    try await Task.sleep(for: .milliseconds(50))
    waiter.cancel()
    await #expect(throws: CancellationError.self) { try await waiter.value }
}
