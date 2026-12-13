import Foundation
import Testing
@testable import UnderlayCore

@MainActor @Suite struct DayAgendaTests {
    let geometry = WeekGeometry(calendar: .nyc)
    let zone = Calendar.nyc.timeZone

    func timed(_ id: String, _ start: Date, _ end: Date, calendar: String = "a", status: String? = nil) -> CalendarEvent {
        CalendarEvent(id: id, status: status, start: .timed(start, timeZone: zone), end: .timed(end, timeZone: zone), calendarID: calendar)
    }

    func allDay(_ id: String, _ start: Date, _ end: Date) -> CalendarEvent {
        CalendarEvent(id: id, start: .allDay(start, calendar: .nyc), end: .allDay(end, calendar: .nyc), calendarID: "a")
    }

    func makeStore(_ events: FakeCalendarService, _ tasks: FakeTaskService? = nil) -> CalendarStore {
        let now = { nycDate(2026, 12, 9, 12, 0) }
        return CalendarStore(service: events, geometry: geometry,
                             tasks: tasks.map { TaskStore(service: $0, geometry: geometry, now: now) }, now: now)
    }

    func fake(_ events: [CalendarEvent]) -> FakeCalendarService {
        FakeCalendarService(calendars: [CalendarListEntry(id: "a", summary: "A", accessRole: "owner"),
                                        CalendarListEntry(id: "b", summary: "B", accessRole: "owner")], events: events)
    }

    /// A Tuesday three weeks before the shown week.
    let day = nycDate(2026, 11, 17, 15, 0)

    @Test func holdsWhatTouchesTheDayInOrder() async throws {
        let store = makeStore(fake([
            timed("late", nycDate(2026, 11, 17, 18, 0), nycDate(2026, 11, 17, 19, 0)),
            timed("early", nycDate(2026, 11, 17, 8, 0), nycDate(2026, 11, 17, 9, 0), calendar: "b"),
            timed("overnight", nycDate(2026, 11, 16, 23, 0), nycDate(2026, 11, 17, 1, 0)),
            timed("untilMidnight", nycDate(2026, 11, 16, 22, 0), nycDate(2026, 11, 17, 0, 0)),
            timed("cancelled", nycDate(2026, 11, 17, 10, 0), nycDate(2026, 11, 17, 11, 0), status: "cancelled"),
            allDay("trip", nycDate(2026, 11, 16, 0, 0), nycDate(2026, 11, 18, 0, 0)),
            allDay("dayBefore", nycDate(2026, 11, 16, 0, 0), nycDate(2026, 11, 17, 0, 0)),
        ]))
        let agenda = try await store.agenda(for: day)
        #expect(agenda.allDay.map(\.id) == ["trip"])
        #expect(agenda.timed.map(\.id) == ["overnight", "early", "late"])
        #expect(store.events.isEmpty) // the week on screen stays as it is
    }

    @Test func leavesOutHiddenCalendarsAndLists() async throws {
        let tasks = FakeTaskService(lists: [GoogleTaskList(id: "L1"), GoogleTaskList(id: "L2")],
                                    tasks: [GoogleTask(taskID: "t1", due: "2026-11-17T00:00:00.000Z", listID: "L1"),
                                            GoogleTask(taskID: "t2", due: "2026-11-17T00:00:00.000Z", listID: "L2"),
                                            GoogleTask(taskID: "t3", due: "2026-11-18T00:00:00.000Z", listID: "L1")])
        let store = makeStore(fake([timed("b", nycDate(2026, 11, 17, 8, 0), nycDate(2026, 11, 17, 9, 0), calendar: "b")]), tasks)
        store.hiddenCalendarIDs = ["b"]
        store.tasks?.hiddenListIDs = ["L2"]
        let agenda = try await store.agenda(for: day)
        #expect(agenda.timed.isEmpty)
        #expect(agenda.tasks.map(\.taskID) == ["t1"])
    }

    @Test func aTasksProblemLeavesTheEvents() async throws {
        let tasks = FakeTaskService()
        await tasks.update { $0.readError = TasksUnavailable.needsPermission }
        let store = makeStore(fake([timed("e", nycDate(2026, 11, 17, 8, 0), nycDate(2026, 11, 17, 9, 0))]), tasks)
        let agenda = try await store.agenda(for: day)
        #expect(agenda.timed.map(\.id) == ["e"])
        #expect(agenda.tasks.isEmpty)
    }

    @Test func showingADayGoesToItsWeek() {
        let store = makeStore(fake([]))
        store.show(weekOf: day)
        #expect(store.weekStart == nycDate(2026, 11, 15, 0, 0))
    }
}
