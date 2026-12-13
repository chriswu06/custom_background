import Foundation

/// Pure builders for Google Calendar v3 requests. No auth header is set; the client adds it.
public struct CalendarRequests: Sendable {
    public var baseURL: URL

    public init(baseURL: URL = URL(string: "https://www.googleapis.com/calendar/v3")!) {
        self.baseURL = baseURL
    }

    public func calendarList(pageToken: String?) -> URLRequest {
        request("GET", ["users", "me", "calendarList"], query: optional("pageToken", pageToken))
    }

    public func colors() -> URLRequest {
        request("GET", ["colors"])
    }

    public func listEvents(calendarID: String, in interval: DateInterval, pageToken: String?) -> URLRequest {
        let query = [
            URLQueryItem(name: "singleEvents", value: "true"),
            URLQueryItem(name: "orderBy", value: "startTime"),
            URLQueryItem(name: "maxResults", value: "250"),
            URLQueryItem(name: "timeMin", value: Self.utc(interval.start)),
            URLQueryItem(name: "timeMax", value: Self.utc(interval.end)),
        ] + optional("pageToken", pageToken)
        return request("GET", ["calendars", calendarID, "events"], query: query)
    }

    public func getEvent(calendarID: String, eventID: String) -> URLRequest {
        request("GET", ["calendars", calendarID, "events", eventID])
    }

    public func insertEvent(calendarID: String, body: EventBody, sendUpdates: SendUpdates) throws -> URLRequest {
        try withJSONBody(request("POST", ["calendars", calendarID, "events"],
                                 query: writeQuery(sendUpdates)), body)
    }

    public func patchEvent(calendarID: String, eventID: String, body: EventBody,
                           sendUpdates: SendUpdates) throws -> URLRequest {
        try withJSONBody(request("PATCH", ["calendars", calendarID, "events", eventID],
                                 query: writeQuery(sendUpdates)), body)
    }

    public func deleteEvent(calendarID: String, eventID: String, sendUpdates: SendUpdates) -> URLRequest {
        request("DELETE", ["calendars", calendarID, "events", eventID],
                query: [URLQueryItem(name: "sendUpdates", value: sendUpdates.rawValue)])
    }

    // MARK: - Helpers

    private func writeQuery(_ sendUpdates: SendUpdates) -> [URLQueryItem] {
        [URLQueryItem(name: "conferenceDataVersion", value: "1"),
         URLQueryItem(name: "sendUpdates", value: sendUpdates.rawValue)]
    }

    private func optional(_ name: String, _ value: String?) -> [URLQueryItem] {
        GoogleRequests.optional(name, value)
    }

    private static func utc(_ date: Date) -> String {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        f.timeZone = TimeZone(identifier: "UTC")!
        return f.string(from: date)
    }

    private func request(_ method: String, _ segments: [String], query: [URLQueryItem] = []) -> URLRequest {
        GoogleRequests(baseURL: baseURL).request(method, segments, query: query)
    }

    private func withJSONBody(_ request: URLRequest, _ body: EventBody) throws -> URLRequest {
        try GoogleRequests(baseURL: baseURL).withJSONBody(request, body)
    }
}
