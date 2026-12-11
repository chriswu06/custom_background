import Foundation

/// The Calendar operations the store depends on.
public protocol CalendarService: Sendable {
    func calendars() async throws -> [CalendarListEntry]
    func eventColors() async throws -> [String: ColorDefinition]
    /// `calendarID` is stamped on every returned event.
    func events(calendarID: String, in range: DateInterval) async throws -> [CalendarEvent]
    func event(calendarID: String, eventID: String) async throws -> CalendarEvent
    func insert(_ body: EventBody, calendarID: String, sendUpdates: SendUpdates) async throws -> CalendarEvent
    func patch(eventID: String, calendarID: String, body: EventBody, sendUpdates: SendUpdates) async throws -> CalendarEvent
    func delete(eventID: String, calendarID: String, sendUpdates: SendUpdates) async throws
}

public enum GoogleAPIError: Error, Equatable {
    /// `message` comes from Google's `{"error":{"message":…}}` body, else the standard status text.
    case http(status: Int, message: String)
}
