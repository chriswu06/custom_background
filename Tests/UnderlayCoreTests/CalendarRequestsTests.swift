import Testing
import Foundation
@testable import UnderlayCore

struct CalendarRequestsTests {
    @Test func listEventsQuery() {
        let r = CalendarRequests().listEvents(calendarID: "primary", in: DateInterval(start: nycDate(2026,12,6,0,0), end: nycDate(2026,12,13,0,0)), pageToken: "p2")
        #expect(r.httpMethod == "GET"); #expect(r.url!.path() == "/calendar/v3/calendars/primary/events")
        #expect(queryDict(r) == ["singleEvents":"true","orderBy":"startTime","maxResults":"250",
            "timeMin":"2026-12-06T05:00:00Z","timeMax":"2026-12-13T05:00:00Z","pageToken":"p2"])
    }

    @Test func listEventsOmitsNilPageToken() {
        let r = CalendarRequests().listEvents(calendarID: "primary", in: anyWeek, pageToken: nil)
        #expect(queryDict(r)["pageToken"] == nil)
    }

    @Test func calendarIDWithHashIsEncoded() {
        let r = CalendarRequests().listEvents(calendarID: "en.usa#holiday@group.v.calendar.google.com", in: anyWeek, pageToken: nil)
        #expect(r.url!.absoluteString.contains("/calendars/en.usa%23holiday@group.v.calendar.google.com/events?"))
    }

    @Test func slashAndPercentInIDAreEncoded() {
        let r = CalendarRequests().getEvent(calendarID: "a/b", eventID: "100%?x")
        #expect(r.url!.absoluteString == "https://www.googleapis.com/calendar/v3/calendars/a%2Fb/events/100%25%3Fx")
        #expect(r.httpMethod == "GET")
    }

    private func sampleBody() -> EventBody {
        EventBody(summary: "Lunch", start: .timed(iso("2026-12-11T17:00:00Z"), timeZone: TimeZone(identifier: "America/New_York")!))
    }

    private func expectBody(_ r: URLRequest) throws {
        let data = try #require(r.httpBody)
        let json = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(json["summary"] as? String == "Lunch")
        let start = try #require(json["start"] as? [String: Any])
        #expect(start["timeZone"] as? String == "America/New_York")
    }

    @Test func plusInQueryValueIsEncoded() {
        let r = CalendarRequests().calendarList(pageToken: "a+b/c=")
        #expect(r.url!.query!.contains("pageToken=a%2Bb"))
        #expect(queryDict(r)["pageToken"] == "a+b/c=")
    }

    @Test func insertHasConferenceVersionAndSendUpdates() throws {
        let body = sampleBody()
        let r = try CalendarRequests().insertEvent(calendarID: "primary", body: body, sendUpdates: .all)
        #expect(r.httpMethod == "POST")
        #expect(r.url!.path() == "/calendar/v3/calendars/primary/events")
        #expect(queryDict(r) == ["conferenceDataVersion": "1", "sendUpdates": "all"])
        #expect(r.value(forHTTPHeaderField: "Content-Type") == "application/json")
        try expectBody(r)
    }

    @Test func patchPathAndQuery() throws {
        let body = sampleBody()
        let r = try CalendarRequests().patchEvent(calendarID: "primary", eventID: "ev1", body: body, sendUpdates: .none)
        #expect(r.httpMethod == "PATCH")
        #expect(r.url!.path() == "/calendar/v3/calendars/primary/events/ev1")
        #expect(queryDict(r) == ["conferenceDataVersion": "1", "sendUpdates": "none"])
        #expect(r.value(forHTTPHeaderField: "Content-Type") == "application/json")
        try expectBody(r)
    }

    @Test func deleteHasSendUpdatesOnly() {
        let r = CalendarRequests().deleteEvent(calendarID: "primary", eventID: "ev1", sendUpdates: .all)
        #expect(r.httpMethod == "DELETE")
        #expect(r.url!.path() == "/calendar/v3/calendars/primary/events/ev1")
        #expect(queryDict(r) == ["sendUpdates": "all"])
        #expect(r.httpBody == nil)
    }

    @Test func calendarListAndColors() {
        let a = CalendarRequests().calendarList(pageToken: "t")
        #expect(a.httpMethod == "GET")
        #expect(a.url!.path() == "/calendar/v3/users/me/calendarList")
        #expect(queryDict(a) == ["pageToken": "t"])
        let b = CalendarRequests().calendarList(pageToken: nil)
        #expect(b.url!.query == nil)
        let c = CalendarRequests().colors()
        #expect(c.httpMethod == "GET")
        #expect(c.url!.path() == "/calendar/v3/colors")
    }
}
