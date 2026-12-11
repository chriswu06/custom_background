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
        value.map { [URLQueryItem(name: name, value: $0)] } ?? []
    }

    private static let segmentAllowed: CharacterSet = {
        var set = CharacterSet.urlPathAllowed
        set.remove(charactersIn: "/?#%")
        return set
    }()

    private static func utc(_ date: Date) -> String {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        f.timeZone = TimeZone(identifier: "UTC")!
        return f.string(from: date)
    }

    private func request(_ method: String, _ segments: [String],
                         query: [URLQueryItem] = []) -> URLRequest {
        var components = URLComponents(url: baseURL, resolvingAgainstBaseURL: false)!
        let encoded = segments.map {
            $0.addingPercentEncoding(withAllowedCharacters: Self.segmentAllowed) ?? $0
        }
        components.percentEncodedPath = ([components.percentEncodedPath] + encoded)
            .joined(separator: "/")
        components.queryItems = query.isEmpty ? nil : query
        components.percentEncodedQuery = components.percentEncodedQuery?
            .replacingOccurrences(of: "+", with: "%2B")
        var request = URLRequest(url: components.url!)
        request.httpMethod = method
        return request
    }

    private func withJSONBody(_ request: URLRequest, _ body: EventBody) throws -> URLRequest {
        var request = request
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder.google.encode(body)
        return request
    }
}
