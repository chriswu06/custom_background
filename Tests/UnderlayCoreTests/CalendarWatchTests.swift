import Foundation
import Testing
@testable import UnderlayCore

@MainActor @Suite struct CalendarWatchTests {
    let geometry = WeekGeometry(calendar: .nyc)
    /// A Friday, so the next 24 hours are in the shown week.
    let clock = TestClock(nycDate(2026, 12, 11, 13, 0))
    let settings = AppSettings(defaults: freshSuite())
    final class Posts { var all: [Notice] = [] }
    let posts = Posts()

    func event(_ id: String, _ start: Date, calendar: String = "a") -> CalendarEvent {
        CalendarEvent(id: id, summary: id, start: EventDateTime(dateTime: start), end: EventDateTime(dateTime: start + 3600), calendarID: calendar)
    }

    func service(_ events: [CalendarEvent]) -> FakeCalendarService {
        FakeCalendarService(calendars: [CalendarListEntry(id: "a", summary: "A", accessRole: "owner"),
                                        CalendarListEntry(id: "b", summary: "B", accessRole: "owner")], events: events)
    }

    func make(_ service: FakeCalendarService, _ tasks: FakeTaskService? = nil) -> (CalendarStore, CalendarWatch) {
        let store = CalendarStore(service: service, geometry: geometry,
                                  tasks: tasks.map { TaskStore(service: $0, geometry: geometry, now: { [clock] in clock.now }) },
                                  now: { [clock] in clock.now })
        return (store, CalendarWatch(store: store, settings: settings, post: { [posts] in posts.all.append($0) }, now: { [clock] in clock.now }))
    }

    @Test func aFreshWeekOnScreenIsEnough() async throws {
        let service = service([event("e1", clock.now + 900), event("hidden", clock.now + 900, calendar: "b")])
        let (store, _) = make(service)
        store.hiddenCalendarIDs = ["b"]
        await store.refresh()
        let before = await service.count(.events)
        #expect(try await store.upcoming(hours: 24).map(\.id) == ["e1"])
        #expect(await service.count(.events) == before)
        clock.advance(91)
        #expect(try await store.upcoming(hours: 24).map(\.id) == ["e1"])
        #expect(await service.count(.events) == before + 1) // the hidden one isn't asked for
    }

    @Test func anotherWeekOnScreenAsksGoogle() async throws {
        let (store, _) = make(service([event("e1", clock.now + 900), event("tomorrow", clock.now + 30 * 3600)]))
        store.showNextWeek()
        await store.refresh()
        #expect(try await store.upcoming(hours: 24).map(\.id) == ["e1"])
        #expect(store.events.isEmpty) // what is on screen stays
    }

    @Test func remindsAtTheRightMoment() async {
        let (_, watch) = make(service([event("e1", clock.now + 900)]))
        await watch.load()
        #expect(watch.ring() == clock.now + 300 && posts.all.isEmpty)
        clock.advance(300)
        #expect(watch.ring() == nil)
        #expect(posts.all.map(\.id) == ["event/e1"])
    }

    @Test func theUsersOwnLeadCounts() async {
        settings.eventLead = 0
        let (_, watch) = make(service([event("e1", clock.now + 900)]))
        await watch.load()
        #expect(watch.ring() == clock.now + 900)
    }

    /// Signing in again makes a new store for the same calendar.
    @Test func anotherStoreAnnouncesNothingTwice() async {
        let (_, watch) = make(service([event("e1", clock.now + 300)]))
        await watch.load()
        _ = watch.ring()
        watch.use(make(service([event("e1", clock.now + 300), event("e2", clock.now + 360)])).0)
        _ = watch.ring()
        #expect(posts.all.map(\.id) == ["event/e1"]) // the old account's events are gone
        await watch.load()
        _ = watch.ring()
        #expect(posts.all.map(\.id) == ["event/e1", "event/e2"])
    }

    @Test func eventsLoadedBeforeAreAnnouncedOffline() async {
        let service = service([event("e1", clock.now + 900)])
        let (_, watch) = make(service)
        await watch.load()
        await service.update { $0.readError = URLError(.notConnectedToInternet) }
        clock.advance(300)
        await watch.load()
        _ = watch.ring()
        #expect(posts.all.map(\.id) == ["event/e1"] && watch.problem == nil)
    }

    @Test func saysOnceThatRemindersMayBeMissing() async {
        let service = service([])
        let (_, watch) = make(service)
        await watch.load()
        await service.update { $0.readError = URLError(.notConnectedToInternet) }
        for _ in 0..<14 { await watch.load() }
        #expect(watch.problem == nil)
        for _ in 0..<5 { await watch.load() }
        #expect(watch.problem != nil && posts.all.map(\.title) == ["Calendar reminders may be missing"])
        await service.update { $0.readError = nil }
        await watch.load()
        #expect(watch.problem == nil && posts.all.count == 1)
    }

    @Test func anEndedSignInIsPassedOn() async {
        let service = service([])
        let (store, watch) = make(service)
        var ended = 0
        store.onSignedOut = { ended += 1 }
        await service.update { $0.readError = AuthError.invalidGrant }
        await watch.load()
        #expect(ended == 1 && watch.problem == nil)
    }

    @Test func tasksComeOnceADayFromEight() async {
        let tasks = FakeTaskService(tasks: [GoogleTask(taskID: "t1", title: "Pay rent", due: "2026-12-11T00:00:00.000Z", listID: "L1")])
        clock.advance(-5 * 3600 - 60) // 7:59
        let (_, watch) = make(service([]), tasks)
        await watch.load()
        #expect(posts.all.isEmpty)
        clock.advance(60)
        await tasks.update { $0.readError = URLError(.timedOut) }
        await watch.load()
        #expect(posts.all.isEmpty && settings.tasksAnnouncedOn == nil)
        await tasks.update { $0.readError = nil }
        clock.advance(300)
        await watch.load()
        #expect(posts.all.map(\.title) == ["Pay rent"] && settings.tasksAnnouncedOn == "2026-12-11")
        clock.advance(3600)
        await watch.load()
        let (_, restarted) = make(service([]), tasks)
        await restarted.load()
        #expect(posts.all.count == 1)
    }

    @Test func aDayWithoutTasksIsLookedAtAgainNowAndThen() async {
        let tasks = FakeTaskService()
        let (_, watch) = make(service([]), tasks)
        await watch.load()
        let asked = await tasks.count("lists")
        clock.advance(60)
        await watch.load()
        #expect(await tasks.count("lists") == asked)
        await tasks.update { $0.stored = [GoogleTask(taskID: "t1", title: "New", due: "2026-12-11T00:00:00.000Z", listID: "L1")] }
        clock.advance(900)
        await watch.load()
        #expect(posts.all.map(\.title) == ["New"])
    }

    @Test func runsByItselfAndStops() async throws {
        let (_, watch) = make(service([event("e1", clock.now + 60)]))
        watch.start()
        for _ in 0..<500 where posts.all.isEmpty { try await Task.sleep(for: .milliseconds(2)) }
        #expect(posts.all.map(\.id) == ["event/e1"])
        watch.stop()
    }
}
