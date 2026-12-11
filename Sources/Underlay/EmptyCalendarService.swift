import Foundation
import UnderlayCore

/// Stand-in until sign-in exists (Task 16): reads are empty, writes fail with a clear message.
struct EmptyCalendarService: CalendarService {
    struct NotSignedIn: LocalizedError {
        var errorDescription: String? { "Not signed in to Google Calendar." }
    }

    func calendars() async throws -> [CalendarListEntry] { [] }
    func eventColors() async throws -> [String: ColorDefinition] { [:] }
    func events(calendarID: String, in range: DateInterval) async throws -> [CalendarEvent] { [] }
    func event(calendarID: String, eventID: String) async throws -> CalendarEvent { throw NotSignedIn() }
    func insert(_ body: EventBody, calendarID: String, sendUpdates: SendUpdates) async throws -> CalendarEvent {
        throw NotSignedIn()
    }
    func patch(eventID: String, calendarID: String, body: EventBody,
               sendUpdates: SendUpdates) async throws -> CalendarEvent { throw NotSignedIn() }
    func delete(eventID: String, calendarID: String, sendUpdates: SendUpdates) async throws { throw NotSignedIn() }
}
