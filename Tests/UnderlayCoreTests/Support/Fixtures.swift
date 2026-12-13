import Foundation
import os
@testable import UnderlayCore

extension Calendar {
    static let nyc: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "America/New_York")!
        c.firstWeekday = 1
        return c
    }()
}

func iso(_ s: String) -> Date {
    let f = ISO8601DateFormatter()
    f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    if let d = f.date(from: s) { return d }
    f.formatOptions = [.withInternetDateTime]
    return f.date(from: s)!
}

func nycDate(_ y: Int, _ m: Int, _ d: Int, _ h: Int, _ min: Int) -> Date {
    Calendar.nyc.date(from: DateComponents(year: y, month: m, day: d, hour: h, minute: min))!
}

enum Fixtures {
    static let timedMeetEvent = Data("""
    {
      "kind": "calendar#event",
      "id": "evt_timed_1",
      "status": "confirmed",
      "htmlLink": "https://www.google.com/calendar/event?eid=abc",
      "summary": "Design sync",
      "description": "Weekly design sync",
      "location": "Room 4",
      "colorId": "5",
      "creator": { "email": "boss@example.com" },
      "organizer": { "email": "boss@example.com" },
      "start": { "dateTime": "2026-12-11T10:00:00-05:00", "timeZone": "America/New_York" },
      "end": { "dateTime": "2026-12-11T11:00:00-05:00", "timeZone": "America/New_York" },
      "attendees": [
        { "email": "boss@example.com", "organizer": true, "responseStatus": "accepted" },
        { "email": "me@example.com", "self": true, "responseStatus": "needsAction", "displayName": "Me" }
      ],
      "hangoutLink": "https://meet.google.com/abc-defg-hij",
      "conferenceData": {
        "entryPoints": [
          { "entryPointType": "video", "uri": "https://meet.google.com/abc-defg-hij" },
          { "entryPointType": "phone", "uri": "tel:+1-555-0100" }
        ]
      }
    }
    """.utf8)

    static let allDayEvent = Data("""
    {
      "kind": "calendar#event",
      "id": "evt_allday_1",
      "status": "confirmed",
      "summary": "Company holiday",
      "organizer": { "email": "me@example.com", "self": true },
      "start": { "date": "2026-12-11" },
      "end": { "date": "2026-12-12" }
    }
    """.utf8)

    static let recurringInstance = Data("""
    {
      "id": "series123_20261211T150000Z",
      "status": "confirmed",
      "summary": "Standup",
      "recurringEventId": "series123",
      "organizer": { "email": "me@example.com", "self": true },
      "start": { "dateTime": "2026-12-11T10:00:00-05:00", "timeZone": "America/New_York" },
      "end": { "dateTime": "2026-12-11T10:15:00-05:00", "timeZone": "America/New_York" },
      "originalStartTime": { "dateTime": "2026-12-11T10:00:00-05:00", "timeZone": "America/New_York" }
    }
    """.utf8)

    static let cancelledInstance = Data("""
    {
      "id": "series123_20261212T150000Z",
      "status": "cancelled",
      "recurringEventId": "series123",
      "originalStartTime": { "dateTime": "2026-12-12T10:00:00-05:00", "timeZone": "America/New_York" }
    }
    """.utf8)

    static let fractionalSecondsEvent = Data("""
    {
      "id": "evt_frac",
      "status": "confirmed",
      "start": { "dateTime": "2026-12-11T15:00:00.000Z" },
      "end": { "dateTime": "2026-12-11T16:00:00.000Z" }
    }
    """.utf8)
}

func timedEvent(_ id: String, _ start: Date, _ end: Date, status: String? = nil) -> CalendarEvent {
    CalendarEvent(id: id, status: status, start: EventDateTime(dateTime: start), end: EventDateTime(dateTime: end))
}

func allDayEvent(_ id: String, _ startDate: String, _ endDate: String) -> CalendarEvent {
    CalendarEvent(id: id, start: EventDateTime(date: startDate), end: EventDateTime(date: endDate))
}

extension Fixtures {
    static let desktopClientJSON = Data("""
    {"installed":{"client_id":"1234-abc.apps.googleusercontent.com","project_id":"underlay-test","auth_uri":"https://accounts.google.com/o/oauth2/auth","token_uri":"https://oauth2.googleapis.com/token","auth_provider_x509_cert_url":"https://www.googleapis.com/oauth2/v1/certs","client_secret":"GOCSPX-secret","redirect_uris":["http://localhost"]}}
    """.utf8)

    static let webClientJSON = Data("""
    {"web":{"client_id":"1234-web.apps.googleusercontent.com","project_id":"underlay-test","auth_uri":"https://accounts.google.com/o/oauth2/auth","token_uri":"https://oauth2.googleapis.com/token","client_secret":"GOCSPX-web","redirect_uris":["http://localhost"]}}
    """.utf8)

    /// A token-endpoint success body; `refresh` is omitted from the JSON when nil.
    static func tokenJSON(access: String, refresh: String? = nil, expiresIn: Int = 3599,
                          scope: String = "https://www.googleapis.com/auth/calendar") -> String {
        let refreshField = refresh.map { #","refresh_token":"\#($0)""# } ?? ""
        return #"{"access_token":"\#(access)","expires_in":\#(expiresIn)\#(refreshField),"scope":"\#(scope)","token_type":"Bearer"}"#
    }
}

/// Decodes an `application/x-www-form-urlencoded` request body into a dictionary.
func formFields(_ request: URLRequest) -> [String: String] {
    var out: [String: String] = [:]
    for pair in String(decoding: request.httpBody ?? Data(), as: UTF8.self).split(separator: "&") {
        let kv = pair.split(separator: "=", maxSplits: 1).map(String.init)
        out[kv[0]] = kv.count > 1 ? kv[1].removingPercentEncoding : ""
    }
    return out
}

/// A settable clock for code that takes a `now: () -> Date` closure.
final class TestClock: Sendable {
    private let current: OSAllocatedUnfairLock<Date>

    init(_ start: Date = iso("2026-12-11T15:00:00Z")) {
        current = OSAllocatedUnfairLock(initialState: start)
    }

    var now: Date { current.withLock { $0 } }

    func advance(_ seconds: TimeInterval) {
        current.withLock { $0 += seconds }
    }
}

let anyWeek = DateInterval(start: nycDate(2026, 12, 6, 0, 0), end: nycDate(2026, 12, 13, 0, 0))

func queryDict(_ r: URLRequest) -> [String: String] {
    let items = URLComponents(url: r.url!, resolvingAgainstBaseURL: false)?.queryItems ?? []
    return Dictionary(uniqueKeysWithValues: items.map { ($0.name, $0.value ?? "") })
}

/// Settings of their own, so that tests never touch `.standard` or each other. Their file is in the temporary folder:
/// with a plain name it would stay in the user's Preferences folder, even after its content is removed.
func freshSuite() -> UserDefaults {
    UserDefaults(suiteName: URL.temporaryDirectory.appending(path: "underlay-settings-\(UUID().uuidString)").path)!
}
