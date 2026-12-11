import Foundation

public final class GoogleCalendarClient: CalendarService {
    private let auth: AuthSession
    private let transport: HTTPTransport
    private let requests: CalendarRequests

    public init(auth: AuthSession, transport: HTTPTransport, requests: CalendarRequests = .init()) {
        self.auth = auth
        self.transport = transport
        self.requests = requests
    }

    public func calendars() async throws -> [CalendarListEntry] {
        try await pages { try await self.send(self.requests.calendarList(pageToken: $0)) }
    }

    public func eventColors() async throws -> [String: ColorDefinition] {
        let data = try await send(requests.colors())
        return try JSONDecoder.google.decode(ColorsResponse.self, from: data).event
    }

    public func events(calendarID: String, in range: DateInterval) async throws -> [CalendarEvent] {
        let events: [CalendarEvent] = try await pages {
            try await self.send(self.requests.listEvents(calendarID: calendarID, in: range, pageToken: $0))
        }
        return events.map { stamped($0, calendarID) }
    }

    public func event(calendarID: String, eventID: String) async throws -> CalendarEvent {
        let data = try await send(requests.getEvent(calendarID: calendarID, eventID: eventID))
        return stamped(try JSONDecoder.google.decode(CalendarEvent.self, from: data), calendarID)
    }

    public func insert(_ body: EventBody, calendarID: String, sendUpdates: SendUpdates) async throws -> CalendarEvent {
        let request = try requests.insertEvent(calendarID: calendarID, body: body, sendUpdates: sendUpdates)
        let data = try await send(request)
        return stamped(try JSONDecoder.google.decode(CalendarEvent.self, from: data), calendarID)
    }

    public func patch(eventID: String, calendarID: String, body: EventBody,
                      sendUpdates: SendUpdates) async throws -> CalendarEvent {
        let request = try requests.patchEvent(calendarID: calendarID, eventID: eventID, body: body,
                                              sendUpdates: sendUpdates)
        let data = try await send(request)
        return stamped(try JSONDecoder.google.decode(CalendarEvent.self, from: data), calendarID)
    }

    public func delete(eventID: String, calendarID: String, sendUpdates: SendUpdates) async throws {
        let request = requests.deleteEvent(calendarID: calendarID, eventID: eventID, sendUpdates: sendUpdates)
        do {
            _ = try await send(request)
        } catch GoogleAPIError.http(status: 410, _) {
            // Already gone.
        }
    }

    // MARK: - Helpers

    private struct Page<Item: Decodable>: Decodable {
        var items: [Item]?
        var nextPageToken: String?
    }

    private func pages<Item: Decodable>(_ fetch: (String?) async throws -> Data) async throws -> [Item] {
        var all: [Item] = []
        var token: String?
        repeat {
            let page = try JSONDecoder.google.decode(Page<Item>.self, from: try await fetch(token))
            all += page.items ?? []
            token = page.nextPageToken
        } while token != nil
        return all
    }

    private func stamped(_ event: CalendarEvent, _ calendarID: String) -> CalendarEvent {
        var event = event
        event.calendarID = calendarID
        return event
    }

    /// Sends with a bearer token; on a 401 retries exactly once with a force-refreshed token.
    private func send(_ request: URLRequest) async throws -> Data {
        var (data, response) = try await perform(request, token: try await auth.accessToken())
        if response.statusCode == 401 {
            (data, response) = try await perform(request, token: try await auth.accessToken(forceRefresh: true))
        }
        guard (200..<300).contains(response.statusCode) else {
            throw GoogleAPIError.http(status: response.statusCode, message: Self.message(data, response.statusCode))
        }
        return data
    }

    private func perform(_ request: URLRequest, token: String) async throws -> (Data, HTTPURLResponse) {
        var request = request
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        return try await transport.send(request)
    }

    private struct ErrorEnvelope: Decodable {
        struct Detail: Decodable { let message: String? }
        let error: Detail
    }

    private static func message(_ data: Data, _ status: Int) -> String {
        if let message = (try? JSONDecoder().decode(ErrorEnvelope.self, from: data))?.error.message {
            return message
        }
        return HTTPURLResponse.localizedString(forStatusCode: status)
    }
}
