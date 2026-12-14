import Foundation

/// An in-memory `CalendarService` for `Underlay --demo`: three calendars and a week of fixtures
/// around `now` covering every layout case. Writes mutate its list and return the result.
public actor DemoCalendarService: CalendarService {
    private let geometry: WeekGeometry
    private let calendarList: [CalendarListEntry]
    private var stored: [CalendarEvent]
    /// Recurring series masters, keyed by id. Their instances live in `stored`.
    private var masters: [String: CalendarEvent]
    private var nextID = 1

    public init(now: Date, geometry: WeekGeometry) {
        self.geometry = geometry
        let fixtures = DemoFixtures(weekStart: geometry.weekStart(containing: now), geometry: geometry)
        calendarList = fixtures.calendars
        stored = fixtures.events
        masters = [fixtures.standupMaster.id: fixtures.standupMaster]
    }

    public func calendars() async throws -> [CalendarListEntry] { calendarList }

    public func eventColors() async throws -> [String: ColorDefinition] { DemoFixtures.eventColors }

    public func events(calendarID: String, in range: DateInterval) async throws -> [CalendarEvent] {
        let calendar = geometry.calendar
        return stored.filter {
            $0.calendarID == calendarID
                && $0.start.resolvedDate(in: calendar) < range.end
                && $0.end.resolvedDate(in: calendar) > range.start
        }
    }

    public func event(calendarID: String, eventID: String) async throws -> CalendarEvent {
        if let master = masters[eventID] { return master }
        if let event = stored.first(where: { $0.id == eventID }) { return event }
        throw Self.notFound
    }

    public func insert(_ body: EventBody, calendarID: String, sendUpdates: SendUpdates) async throws -> CalendarEvent {
        let created = Self.withDemoMeet(CalendarEvent(id: "demo-new-\(nextID)", body: body, calendarID: calendarID))
        nextID += 1
        stored.append(created)
        return created
    }

    public func patch(eventID: String, calendarID: String, body: EventBody,
                      sendUpdates: SendUpdates) async throws -> CalendarEvent {
        if let master = masters[eventID] {
            let patched = Self.withDemoMeet(master.applying(body))
            masters[eventID] = patched
            shiftInstances(of: master, to: patched, body: body)
            return patched
        }
        guard let index = stored.firstIndex(where: { $0.id == eventID }) else { throw Self.notFound }
        stored[index] = Self.withDemoMeet(stored[index].applying(body))
        return stored[index]
    }

    public func delete(eventID: String, calendarID: String, sendUpdates: SendUpdates) async throws {
        guard masters.removeValue(forKey: eventID) != nil || stored.contains(where: { $0.id == eventID }) else {
            throw Self.notFound
        }
        stored.removeAll { $0.id == eventID || $0.recurringEventId == eventID }
    }

    // MARK: Helpers

    private static let notFound = GoogleAPIError.http(status: 404, message: "Not Found")

    /// Carries a series patch onto its instances, moving them by as much as the master moved.
    private func shiftInstances(of old: CalendarEvent, to new: CalendarEvent, body: EventBody) {
        let calendar = geometry.calendar
        let startShift = SeriesShift.between(old: old.start.resolvedDate(in: calendar),
                                             new: new.start.resolvedDate(in: calendar), geometry: geometry)
        let endShift = SeriesShift.between(old: old.end.resolvedDate(in: calendar),
                                           new: new.end.resolvedDate(in: calendar), geometry: geometry)
        for index in stored.indices where stored[index].recurringEventId == old.id {
            var instanceBody = body
            instanceBody.recurrence = nil
            if body.start != nil || body.end != nil {
                let instance = stored[index]
                instanceBody.start = dateTime(startShift.apply(to: instance.start.resolvedDate(in: calendar),
                                                               geometry: geometry), allDay: new.isAllDay)
                instanceBody.end = dateTime(endShift.apply(to: instance.end.resolvedDate(in: calendar),
                                                           geometry: geometry), allDay: new.isAllDay)
            }
            stored[index] = Self.withDemoMeet(stored[index].applying(instanceBody))
        }
    }

    private func dateTime(_ date: Date, allDay: Bool) -> EventDateTime {
        allDay ? .allDay(date, calendar: geometry.calendar) : .timed(date, timeZone: geometry.calendar.timeZone)
    }

    /// Answers a Meet create request the way Google would, with a (fake) video link.
    private static func withDemoMeet(_ event: CalendarEvent) -> CalendarEvent {
        guard event.conferenceData?.createRequest != nil else { return event }
        var event = event
        event.conferenceData = DemoFixtures.meet
        event.hangoutLink = DemoFixtures.meetLink
        return event
    }
}

/// The demo's calendars and events, laid out on fixed days of the week that starts at `weekStart`.
private struct DemoFixtures {
    static let meetLink = "https://meet.google.com/dem-oeve-ntx"
    static let meet = ConferenceData(entryPoints: [.init(entryPointType: "video", uri: meetLink)])
    static let eventColors: [String: ColorDefinition] = [
        "1": "#a4bdfc", "2": "#7ae7bf", "3": "#dbadff", "4": "#ff887c", "5": "#fbd75b", "6": "#ffb878",
        "7": "#46d6db", "8": "#e1e1e1", "9": "#5484ed", "10": "#51b749", "11": "#dc2127",
    ].mapValues { ColorDefinition(background: $0, foreground: "#1d1d1d") }

    let calendars = [
        CalendarListEntry(id: "demo-personal", summary: "Personal", backgroundColor: "#7986cb",
                          foregroundColor: "#000000", accessRole: "owner", primary: true),
        CalendarListEntry(id: "demo-work", summary: "Work", backgroundColor: "#33b679",
                          foregroundColor: "#000000", accessRole: "writer"),
        CalendarListEntry(id: "demo-holidays", summary: "Holidays", backgroundColor: "#f6bf26",
                          foregroundColor: "#000000", accessRole: "reader"),
    ]
    let events: [CalendarEvent]
    let standupMaster: CalendarEvent

    init(weekStart: Date, geometry: WeekGeometry) {
        let calendar = geometry.calendar
        func at(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
            let date = calendar.date(byAdding: .day, value: day, to: weekStart) ?? weekStart
            return calendar.date(bySettingHour: hour, minute: minute, second: 0, of: date) ?? date
        }
        func timed(_ id: String, _ summary: String, _ calendarID: String, _ start: Date, _ end: Date)
            -> CalendarEvent {
            CalendarEvent(id: id, status: "confirmed", summary: summary,
                          start: .timed(start, timeZone: calendar.timeZone),
                          end: .timed(end, timeZone: calendar.timeZone), calendarID: calendarID)
        }
        func allDay(_ id: String, _ summary: String, _ calendarID: String, firstDay: Int, days: Int)
            -> CalendarEvent {
            CalendarEvent(id: id, status: "confirmed", summary: summary,
                          start: .allDay(at(firstDay, 0), calendar: calendar),
                          end: .allDay(at(firstDay + days, 0), calendar: calendar), calendarID: calendarID)
        }
        let me = Attendee(email: "you@example.com", displayName: "You", isSelf: true)
        let alex = Attendee(email: "alex@example.com", displayName: "Alex", responseStatus: .accepted,
                            organizer: true)
        let sam = Attendee(email: "sam@example.com", displayName: "Sam", responseStatus: .tentative)
        let alexOrganizes = Organizer(email: alex.email)

        let overlapA = timed("demo-overlap-a", "Design review", "demo-work", at(1, 10), at(1, 11, 30))
        var overlapB = timed("demo-overlap-b", "Coffee with Sam", "demo-personal", at(1, 10, 30), at(1, 11, 30))
        overlapB.colorId = "5"
        overlapB.location = "Café Pier, 4 Main Street, Harbor Town"
        let lateNight = timed("demo-late-night", "Release night", "demo-work", at(2, 22), at(3, 1))

        var meetEvent = timed("demo-meet", "Planning sync", "demo-work", at(2, 14), at(2, 15))
        var invited = me
        invited.responseStatus = .needsAction
        meetEvent.attendees = [alex, invited, sam]
        meetEvent.organizer = alexOrganizes
        meetEvent.conferenceData = Self.meet
        meetEvent.hangoutLink = Self.meetLink

        var declined = timed("demo-declined", "Budget review", "demo-work", at(4, 15), at(4, 16))
        var declining = me
        declining.responseStatus = .declined
        declined.attendees = [alex, declining]
        declined.organizer = alexOrganizes

        var master = timed("demo-standup", "Team standup", "demo-work", at(-27, 9), at(-27, 9, 15))
        master.recurrence = ["RRULE:FREQ=WEEKLY"]
        var standup = timed("demo-standup_1", "Team standup", "demo-work", at(1, 9), at(1, 9, 15))
        standup.recurringEventId = master.id
        standup.originalStartTime = standup.start
        standupMaster = master

        // Starts before the hour the grid opens at, so its top is out of sight.
        var early = timed("demo-early", "Early shift", "demo-personal", at(5, 6, 30), at(5, 9))
        early.location = "City Library, 12 Garden Road, Harbor Town"

        events = [
            early, overlapA, overlapB, lateNight, meetEvent, declined, standup,
            allDay("demo-offsite", "Team offsite", "demo-work", firstDay: 3, days: 3),
            allDay("demo-holiday", "Founders' Day", "demo-holidays", firstDay: 1, days: 1),
        ]
    }
}
