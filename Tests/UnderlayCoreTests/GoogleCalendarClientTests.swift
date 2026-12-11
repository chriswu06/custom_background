import Foundation
import Testing
@testable import UnderlayCore

private func makeClient(
    transport: FakeTransport, storedToken: String? = "R1"
) throws -> GoogleCalendarClient {
    let config = try OAuthClientConfig.parse(Fixtures.desktopClientJSON)
    let auth = AuthSession(
        config: config, store: InMemoryRefreshTokenStore(token: storedToken), transport: transport,
        seededAccessToken: "A1", expiresAt: Date().addingTimeInterval(3600))
    return GoogleCalendarClient(auth: auth, transport: transport)
}

private let range = DateInterval(start: iso("2026-12-06T00:00:00Z"), end: iso("2026-12-13T00:00:00Z"))

private func eventJSON(_ id: String) -> String {
    #"{"id":"\#(id)","summary":"S","start":{"dateTime":"2026-12-07T10:00:00-05:00"},"end":{"dateTime":"2026-12-07T11:00:00-05:00"}}"#
}

@Test func addsBearerHeader() async throws {
    let transport = FakeTransport()
    transport.enqueue(#"{"items":[\#(eventJSON("e1"))]}"#)
    let client = try makeClient(transport: transport)
    let events = try await client.events(calendarID: "primary", in: range)
    #expect(events.map(\.id) == ["e1"])
    #expect(transport.requests[0].value(forHTTPHeaderField: "Authorization") == "Bearer A1")
}

@Test func retriesOnceAfter401WithForcedRefresh() async throws {
    let transport = FakeTransport()
    transport.enqueue(status: 401, #"{"error":{"code":401,"message":"Invalid Credentials"}}"#)
    transport.enqueue(Fixtures.tokenJSON(access: "A2"))
    transport.enqueue(#"{"items":[\#(eventJSON("e1"))]}"#)
    let client = try makeClient(transport: transport)
    let events = try await client.events(calendarID: "primary", in: range)
    #expect(events.count == 1)
    #expect(transport.requests.count == 3)
    #expect(transport.requests.last?.value(forHTTPHeaderField: "Authorization") == "Bearer A2")
}

@Test func secondConsecutive401Throws() async throws {
    let transport = FakeTransport()
    transport.enqueue(status: 401, #"{"error":{"code":401,"message":"Invalid Credentials"}}"#)
    transport.enqueue(Fixtures.tokenJSON(access: "A2"))
    transport.enqueue(status: 401, #"{"error":{"code":401,"message":"Invalid Credentials"}}"#)
    let client = try makeClient(transport: transport)
    await #expect(throws: GoogleAPIError.http(status: 401, message: "Invalid Credentials")) {
        _ = try await client.events(calendarID: "primary", in: range)
    }
    #expect(transport.requests.count == 3)
}

@Test func followsPagination() async throws {
    let transport = FakeTransport()
    transport.enqueue(#"{"items":[\#(eventJSON("e1")),\#(eventJSON("e2"))],"nextPageToken":"p2"}"#)
    transport.enqueue(#"{"items":[\#(eventJSON("e3"))]}"#)
    let client = try makeClient(transport: transport)
    let events = try await client.events(calendarID: "primary", in: range)
    #expect(events.map(\.id) == ["e1", "e2", "e3"])
    #expect(events.allSatisfy { $0.calendarID == "primary" })
    #expect(queryDict(transport.requests[0])["pageToken"] == nil)
    #expect(queryDict(transport.requests[1])["pageToken"] == "p2")
}

@Test func surfacesGoogleErrorMessage() async throws {
    let transport = FakeTransport()
    let message = "You need to have writer access to this calendar."
    transport.enqueue(status: 403, #"{"error":{"code":403,"message":"\#(message)"}}"#)
    let client = try makeClient(transport: transport)
    await #expect(throws: GoogleAPIError.http(status: 403, message: message)) {
        _ = try await client.event(calendarID: "primary", eventID: "e1")
    }
}

@Test func fallsBackToStatusTextWhenBodyIsNotGoogleError() async throws {
    let transport = FakeTransport()
    transport.enqueue(status: 500, "<html>oops</html>")
    let client = try makeClient(transport: transport)
    await #expect(throws: GoogleAPIError.http(status: 500, message: HTTPURLResponse.localizedString(forStatusCode: 500))) {
        _ = try await client.event(calendarID: "primary", eventID: "e1")
    }
}

@Test func deleteTreats410AsSuccess() async throws {
    let transport = FakeTransport()
    transport.enqueue(status: 204, "")
    transport.enqueue(status: 410, #"{"error":{"code":410,"message":"Resource has been deleted"}}"#)
    transport.enqueue(status: 403, #"{"error":{"code":403,"message":"nope"}}"#)
    let client = try makeClient(transport: transport)
    try await client.delete(eventID: "e1", calendarID: "primary", sendUpdates: .none)
    try await client.delete(eventID: "e1", calendarID: "primary", sendUpdates: .none)
    #expect(transport.requests[0].httpMethod == "DELETE")
    await #expect(throws: GoogleAPIError.http(status: 403, message: "nope")) {
        try await client.delete(eventID: "e1", calendarID: "primary", sendUpdates: .none)
    }
}

@Test func invalidGrantPropagatesAsAuthError() async throws {
    let transport = FakeTransport()
    transport.enqueue(status: 401, #"{"error":{"code":401,"message":"Invalid Credentials"}}"#)
    transport.enqueue(status: 400, #"{"error":"invalid_grant"}"#)
    let client = try makeClient(transport: transport)
    await #expect(throws: AuthError.invalidGrant) {
        _ = try await client.events(calendarID: "primary", in: range)
    }
}

@Test func calendarsFollowPaginationAndColorsDecode() async throws {
    let transport = FakeTransport()
    transport.enqueue(#"{"items":[{"id":"a","summary":"A","accessRole":"owner"}],"nextPageToken":"n"}"#)
    transport.enqueue(#"{"items":[{"id":"b","summary":"B","accessRole":"reader"}]}"#)
    transport.enqueue(##"{"event":{"1":{"background":"#a4bdfc","foreground":"#1d1d1d"}},"calendar":{}}"##)
    let client = try makeClient(transport: transport)
    #expect(try await client.calendars().map(\.id) == ["a", "b"])
    #expect(try await client.eventColors()["1"] == ColorDefinition(background: "#a4bdfc", foreground: "#1d1d1d"))
}

@Test func insertAndPatchStampCalendarID() async throws {
    let transport = FakeTransport()
    transport.enqueue(eventJSON("n1"))
    transport.enqueue(eventJSON("n1"))
    let client = try makeClient(transport: transport)
    let body = EventBody(summary: "Hi")
    let inserted = try await client.insert(body, calendarID: "work", sendUpdates: .all)
    let patched = try await client.patch(eventID: "n1", calendarID: "work", body: body, sendUpdates: .none)
    #expect(inserted.calendarID == "work")
    #expect(patched.calendarID == "work")
    #expect(transport.requests[0].httpMethod == "POST")
    #expect(transport.requests[1].httpMethod == "PATCH")
}
