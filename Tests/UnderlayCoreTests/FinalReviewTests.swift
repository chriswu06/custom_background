import Foundation
import Testing
@testable import UnderlayCore

/// Findings from the final review of the calendar plan.
@MainActor @Suite struct FinalReviewTests {
    let work = CalendarListEntry(id: "a", summary: "Work", accessRole: "owner")

    func makeStore(_ fake: FakeCalendarService) -> CalendarStore {
        CalendarStore(service: fake, geometry: WeekGeometry(calendar: .nyc), now: { nycDate(2026, 12, 9, 12, 0) })
    }

    func instance(_ day: Int) -> CalendarEvent {
        CalendarEvent(id: "server-1_\(day)", start: .timed(nycDate(2026, 12, day, 14, 0), timeZone: Calendar.nyc.timeZone),
                      end: .timed(nycDate(2026, 12, day, 15, 0), timeZone: Calendar.nyc.timeZone),
                      recurringEventId: "server-1", calendarID: "a")
    }

    @Test func creatingARepeatingEventLoadsItsInstances() async {
        let fake = FakeCalendarService(calendars: [work])
        let store = makeStore(fake)
        var draft = EventDraft.new(start: nycDate(2026, 12, 10, 14, 0), calendarID: "a")
        draft.repeatRule = .daily
        await fake.hold(.insert)
        let create = Task { await store.create(draft, sendUpdates: .none) }
        await fake.waitUntilWaiting(.insert)
        let expanded = [instance(10), instance(11), instance(12)]
        await fake.update { $0.stored = expanded }
        await fake.release(.insert)
        await create.value
        #expect(store.events.filter { $0.recurringEventId == "server-1" }.count == 3)
    }

    @Test func makingAnEventRepeatLoadsItsInstances() async {
        let single = CalendarEvent(id: "server-1", start: instance(10).start, end: instance(10).end, calendarID: "a")
        let fake = FakeCalendarService(calendars: [work], events: [single])
        let store = makeStore(fake)
        await store.refresh()
        var draft = EventDraft(event: single, calendar: .nyc)
        draft.repeatRule = .daily
        await store.update(single, with: draft, scope: .thisEvent, sendUpdates: .none)
        #expect(await fake.count(.calendars) == 2)
    }

    @Test func aPlainEditDoesNotReload() async {
        let single = CalendarEvent(id: "e", start: instance(10).start, end: instance(10).end, calendarID: "a")
        let fake = FakeCalendarService(calendars: [work], events: [single])
        let store = makeStore(fake)
        await store.refresh()
        var draft = EventDraft(event: single, calendar: .nyc)
        draft.title = "Renamed"
        await store.update(single, with: draft, scope: .thisEvent, sendUpdates: .none)
        #expect(await fake.count(.calendars) == 1)
    }

    @Test func aNewTimeZoneRealignsTheShownWeek() async {
        var losAngeles = Calendar.nyc
        losAngeles.timeZone = TimeZone(identifier: "America/Los_Angeles")!
        let store = makeStore(FakeCalendarService(calendars: [work]))
        store.showNextWeek()
        #expect(store.weekStart == nycDate(2026, 12, 13, 0, 0))
        store.use(WeekGeometry(calendar: losAngeles))
        // The same Sunday, at midnight in the new zone.
        #expect(store.weekStart == losAngeles.date(from: DateComponents(year: 2026, month: 12, day: 13))!)
        #expect(store.geometry.calendar.timeZone == losAngeles.timeZone)
    }

    @Test func googleResponsesAndTokensAreNotCachedOnDisk() {
        let configuration = URLSession.underlay.configuration
        #expect(configuration.urlCache == nil)
        #expect(configuration.httpCookieStorage == nil)
    }
}
