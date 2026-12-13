import Foundation

public final class GoogleCalendarClient: CalendarService {
    private let connection: GoogleConnection
    private let requests: CalendarRequests

    public init(auth: AuthSession, transport: HTTPTransport, requests: CalendarRequests = .init()) {
        connection = GoogleConnection(auth: auth, transport: transport)
        self.requests = requests
    }

    public func calendars() async throws -> [CalendarListEntry] {
        try await connection.pages { requests.calendarList(pageToken: $0) }
    }

    public func eventColors() async throws -> [String: ColorDefinition] {
        let data = try await connection.send(requests.colors())
        return try JSONDecoder.google.decode(ColorsResponse.self, from: data).event
    }

    public func events(calendarID: String, in range: DateInterval) async throws -> [CalendarEvent] {
        let events: [CalendarEvent] = try await connection.pages {
            requests.listEvents(calendarID: calendarID, in: range, pageToken: $0)
        }
        return events.map { stamped($0, calendarID) }
    }

    public func event(calendarID: String, eventID: String) async throws -> CalendarEvent {
        let data = try await connection.send(requests.getEvent(calendarID: calendarID, eventID: eventID))
        return stamped(try JSONDecoder.google.decode(CalendarEvent.self, from: data), calendarID)
    }

    public func insert(_ body: EventBody, calendarID: String, sendUpdates: SendUpdates) async throws -> CalendarEvent {
        let request = try requests.insertEvent(calendarID: calendarID, body: body, sendUpdates: sendUpdates)
        let data = try await connection.send(request)
        return stamped(try JSONDecoder.google.decode(CalendarEvent.self, from: data), calendarID)
    }

    public func patch(eventID: String, calendarID: String, body: EventBody,
                      sendUpdates: SendUpdates) async throws -> CalendarEvent {
        let request = try requests.patchEvent(calendarID: calendarID, eventID: eventID, body: body,
                                              sendUpdates: sendUpdates)
        let data = try await connection.send(request)
        return stamped(try JSONDecoder.google.decode(CalendarEvent.self, from: data), calendarID)
    }

    public func delete(eventID: String, calendarID: String, sendUpdates: SendUpdates) async throws {
        let request = requests.deleteEvent(calendarID: calendarID, eventID: eventID, sendUpdates: sendUpdates)
        do {
            _ = try await connection.send(request)
        } catch GoogleAPIError.http(status: 410, _) {
            // Already gone.
        }
    }

    // MARK: - Helpers

    private func stamped(_ event: CalendarEvent, _ calendarID: String) -> CalendarEvent {
        var event = event
        event.calendarID = calendarID
        return event
    }
}
