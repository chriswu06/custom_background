import Foundation
import Testing
@testable import UnderlayCore

@Suite struct CalendarRemindersTests {
    static let calendar24: Calendar = {
        var calendar = Calendar.nyc
        calendar.locale = Locale(identifier: "en_GB")
        return calendar
    }()

    let geometry = WeekGeometry(calendar: calendar24)
    let start = nycDate(2026, 12, 11, 14, 0)
    let lead: TimeInterval = 600

    func event(_ id: String = "e1", at start: Date, title: String? = "Design sync", minutes: Double = 60, place: String? = nil,
               status: String? = nil, response: ResponseStatus? = nil, calendar: String = "a") -> CalendarEvent {
        CalendarEvent(id: id, status: status, summary: title, location: place, start: EventDateTime(dateTime: start),
                      end: EventDateTime(dateTime: start.addingTimeInterval(minutes * 60)),
                      attendees: response.map { [Attendee(email: "me@example.com", responseStatus: $0, isSelf: true)] }, calendarID: calendar)
    }

    func reminders(startedAt: Date? = nil) -> CalendarReminders {
        CalendarReminders(startedAt: startedAt ?? start.addingTimeInterval(-7200))
    }

    func task(_ title: String, done: Bool = false) -> GoogleTask {
        GoogleTask(taskID: title, title: title, status: done ? .completed : .needsAction, due: "2026-12-11T00:00:00.000Z", listID: "L1")
    }

    @Test func comesAtItsTimeAndOnce() throws {
        var reminders = reminders()
        let events = [event(at: start, place: "Room 4\nSecond floor")]
        #expect(reminders.due(events, lead: lead, now: start.addingTimeInterval(-601), geometry: geometry).isEmpty)
        let notice = try #require(reminders.due(events, lead: lead, now: start.addingTimeInterval(-600), geometry: geometry).first)
        #expect(notice.title == "Design sync" && notice.kind == .calendar)
        #expect(notice.body.contains("14:00") && notice.body.contains("15:00") && notice.body.hasSuffix(" · Room 4"))
        #expect(notice.target == .day(start))
        #expect(reminders.due(events, lead: lead, now: start.addingTimeInterval(-540), geometry: geometry).isEmpty)
    }

    @Test func aMovedEventIsAnnouncedAgain() {
        var reminders = reminders()
        let now = start.addingTimeInterval(-600)
        #expect(reminders.due([event(at: start)], lead: lead, now: now, geometry: geometry).count == 1)
        let later = start.addingTimeInterval(3600)
        #expect(reminders.due([event(at: later)], lead: lead, now: now, geometry: geometry).isEmpty)
        #expect(reminders.due([event(at: later)], lead: lead, now: later.addingTimeInterval(-600), geometry: geometry).count == 1)
    }

    @Test func leavesOutWhatNeedsNoReminder() {
        var reminders = reminders()
        let events = [event("declined", at: start, response: .declined), event("cancelled", at: start, status: "cancelled"),
                      event("local-1", at: start), allDayEvent("day", "2026-12-11", "2026-12-12")]
        #expect(reminders.due(events, lead: lead, now: start.addingTimeInterval(-60), geometry: geometry).isEmpty)
        #expect(reminders.next(events, lead: lead, now: start.addingTimeInterval(-7000), geometry: geometry) == nil)
        #expect(reminders.due([event(at: start, response: .tentative)], lead: lead, now: start, geometry: geometry).count == 1)
    }

    @Test func aReminderTheMacSleptThroughStillCounts() {
        var awake = reminders()
        #expect(awake.due([event(at: start)], lead: lead, now: start.addingTimeInterval(240), geometry: geometry).count == 1)
        var late = reminders()
        #expect(late.due([event(at: start)], lead: lead, now: start.addingTimeInterval(360), geometry: geometry).isEmpty)
        // It began before Underlay was started.
        var fresh = reminders(startedAt: start.addingTimeInterval(60))
        #expect(fresh.due([event(at: start)], lead: lead, now: start.addingTimeInterval(120), geometry: geometry).isEmpty)
    }

    @Test func oneEventInTwoCalendarsIsOneReminder() {
        var reminders = reminders()
        let events = [event(at: start), event(at: start, calendar: "b"), event("e2", at: start)]
        #expect(reminders.due(events, lead: lead, now: start, geometry: geometry).map(\.id) == ["event/e1", "event/e2"])
    }

    @Test func theNextReminder() {
        var reminders = reminders()
        let events = [event("later", at: start.addingTimeInterval(3600)), event(at: start)]
        let now = start.addingTimeInterval(-3600)
        #expect(reminders.next(events, lead: lead, now: now, geometry: geometry) == start.addingTimeInterval(-600))
        _ = reminders.due(events, lead: lead, now: start.addingTimeInterval(-600), geometry: geometry)
        #expect(reminders.next(events, lead: lead, now: start.addingTimeInterval(-600), geometry: geometry) == start.addingTimeInterval(3000))
    }

    @Test func tasksOfTheDayAreOneNotice() throws {
        let now = nycDate(2026, 12, 11, 9, 0)
        #expect(CalendarReminders.tasks([], now: now, geometry: geometry) == nil)
        #expect(CalendarReminders.tasks([task("Done", done: true)], now: now, geometry: geometry) == nil)
        let one = try #require(CalendarReminders.tasks([task("Pay rent"), task("Done", done: true)], now: now, geometry: geometry))
        #expect(one.title == "Pay rent" && one.body == "Task due today" && one.target == .day(now))
        let five = try #require(CalendarReminders.tasks(["A", "B", "C", "D", "E"].map { task($0) }, now: now, geometry: geometry))
        #expect(five.title == "5 tasks due today" && five.body == "A, B, C and 2 more")
        let three = try #require(CalendarReminders.tasks(["A", "B", "C"].map { task($0) }, now: now, geometry: geometry))
        #expect(three.body == "A, B and C")
    }
}
