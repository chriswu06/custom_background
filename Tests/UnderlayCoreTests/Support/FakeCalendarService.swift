import Foundation
@testable import UnderlayCore

/// An in-memory `CalendarService` with scripted data, recorded calls, one-shot write failures
/// and per-method gates that hold a call open until the test releases it.
actor FakeCalendarService: CalendarService {
    enum Method: Hashable, Sendable {
        case calendars, eventColors, events, event, insert, patch, delete
    }

    struct PatchCall: Sendable {
        var eventID: String
        var calendarID: String
        var body: EventBody
        var sendUpdates: SendUpdates
    }

    var calendarList: [CalendarListEntry]
    var colors: [String: ColorDefinition] = [:]
    /// Server-side events; `events(calendarID:in:)` filters them by calendar and range.
    var stored: [CalendarEvent]
    /// Series masters returned by `event(calendarID:eventID:)`, keyed by id.
    var masters: [String: CalendarEvent] = [:]
    /// Makes the next insert, patch or delete throw (checked after its gate opens).
    var failNext: GoogleAPIError?
    /// Makes every `calendars()` call throw while set (checked after its gate opens).
    var readError: (any Error)?

    private(set) var calls: [Method: Int] = [:]
    private(set) var patches: [PatchCall] = []
    private(set) var inserts: [EventBody] = []
    private(set) var deletes: [(eventID: String, calendarID: String)] = []

    private var holds: Set<Method> = []
    private var waiting: [Method: CheckedContinuation<Void, Never>] = [:]
    private var nextServerID = 1

    init(calendars: [CalendarListEntry] = [], events: [CalendarEvent] = []) {
        calendarList = calendars
        stored = events
    }

    func update(_ change: @Sendable (isolated FakeCalendarService) -> Void) {
        change(self)
    }

    func count(_ method: Method) -> Int { calls[method, default: 0] }

    // MARK: Gates

    /// The next call to `method` waits until `release(method)`.
    func hold(_ method: Method) { holds.insert(method) }

    func release(_ method: Method) {
        holds.remove(method)
        waiting.removeValue(forKey: method)?.resume()
    }

    /// Returns once a held call to `method` is waiting (or after a generous timeout).
    func waitUntilWaiting(_ method: Method) async {
        for _ in 0..<2000 where waiting[method] == nil {
            try? await Task.sleep(for: .milliseconds(1))
        }
    }

    private func enter(_ method: Method) async {
        calls[method, default: 0] += 1
        guard holds.remove(method) != nil else { return }
        await withCheckedContinuation { waiting[method] = $0 }
    }

    private func consumeFailure() throws {
        if let failure = failNext {
            failNext = nil
            throw failure
        }
    }

    // MARK: CalendarService

    func calendars() async throws -> [CalendarListEntry] {
        await enter(.calendars)
        if let readError { throw readError }
        return calendarList
    }

    func eventColors() async throws -> [String: ColorDefinition] {
        await enter(.eventColors)
        return colors
    }

    /// Reads the server state when the call arrives, so a held call returns what Google had
    /// before any write that lands while it is held.
    func events(calendarID: String, in range: DateInterval) async throws -> [CalendarEvent] {
        let cal = Calendar.nyc
        let snapshot = stored.filter {
            $0.calendarID == calendarID
                && $0.start.resolvedDate(in: cal) < range.end
                && $0.end.resolvedDate(in: cal) > range.start
        }
        await enter(.events)
        return snapshot
    }

    func event(calendarID: String, eventID: String) async throws -> CalendarEvent {
        await enter(.event)
        if let master = masters[eventID] { return master }
        if let event = stored.first(where: { $0.id == eventID }) { return event }
        throw GoogleAPIError.http(status: 404, message: "Not Found")
    }

    func insert(_ body: EventBody, calendarID: String, sendUpdates: SendUpdates) async throws -> CalendarEvent {
        await enter(.insert)
        inserts.append(body)
        try consumeFailure()
        let created = CalendarEvent(id: "server-\(nextServerID)", body: body, calendarID: calendarID)
        nextServerID += 1
        stored.append(created)
        return created
    }

    func patch(eventID: String, calendarID: String, body: EventBody,
               sendUpdates: SendUpdates) async throws -> CalendarEvent {
        await enter(.patch)
        patches.append(PatchCall(eventID: eventID, calendarID: calendarID, body: body, sendUpdates: sendUpdates))
        try consumeFailure()
        if let master = masters[eventID] {
            let patched = master.applying(body)
            masters[eventID] = patched
            return patched
        }
        guard let index = stored.firstIndex(where: { $0.id == eventID }) else {
            throw GoogleAPIError.http(status: 404, message: "Not Found")
        }
        stored[index] = stored[index].applying(body)
        return stored[index]
    }

    func delete(eventID: String, calendarID: String, sendUpdates: SendUpdates) async throws {
        await enter(.delete)
        deletes.append((eventID, calendarID))
        try consumeFailure()
        stored.removeAll { $0.id == eventID || $0.recurringEventId == eventID }
    }
}
