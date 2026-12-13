import Foundation
import Testing
@testable import UnderlayCore

private let nyc = Calendar.nyc
private let geometry = WeekGeometry(calendar: .nyc)

private func calendarEntry(_ id: String, color: String? = nil, role: String = "owner") -> CalendarListEntry {
    CalendarListEntry(id: id, summary: id.uppercased(), backgroundColor: color, accessRole: role)
}

private func event(_ id: String, _ calendarID: String, _ start: Date, _ end: Date,
                   summary: String? = nil, status: String? = nil,
                   recurringEventId: String? = nil) -> CalendarEvent {
    CalendarEvent(id: id, status: status, summary: summary,
                  start: .timed(start, timeZone: nyc.timeZone), end: .timed(end, timeZone: nyc.timeZone),
                  recurringEventId: recurringEventId, calendarID: calendarID)
}

/// A weekly series master on calendar "a".
private func series(_ id: String, _ start: Date, _ end: Date, summary: String? = nil) -> CalendarEvent {
    var master = event(id, "a", start, end, summary: summary)
    master.recurrence = ["RRULE:FREQ=WEEKLY"]
    return master
}

/// Wednesday Dec 9 2026; its week runs Sun Dec 6 to Sun Dec 13.
@MainActor
private func makeStore(_ fake: FakeCalendarService, poll: Duration = .seconds(60)) -> CalendarStore {
    CalendarStore(service: fake, geometry: geometry, now: { nycDate(2026, 12, 9, 12, 0) }, pollInterval: poll)
}

@MainActor
private func waitUntil(_ condition: @MainActor () async -> Bool) async -> Bool {
    for _ in 0..<2000 {
        if await condition() { return true }
        try? await Task.sleep(for: .milliseconds(1))
    }
    return await condition()
}

@MainActor
@Suite struct CalendarStoreTests {
    @Test func refreshSwapsInAllCalendarsAtOnce() async {
        let fake = FakeCalendarService(
            calendars: [calendarEntry("a"), calendarEntry("b")],
            events: [event("e1", "a", nycDate(2026, 12, 7, 9, 0), nycDate(2026, 12, 7, 10, 0)),
                     event("e2", "b", nycDate(2026, 12, 8, 9, 0), nycDate(2026, 12, 8, 10, 0))])
        await fake.update { $0.colors = ["5": ColorDefinition(background: "#fbd75b", foreground: "#1d1d1d")] }
        let store = makeStore(fake)

        await fake.hold(.events)
        let refresh = Task { await store.refresh() }
        await fake.waitUntilWaiting(.events)
        // One calendar's events are back, the other's are held: nothing is swapped in yet.
        #expect(store.events.isEmpty)
        #expect(store.calendars.isEmpty)
        #expect(store.isLoading)

        await fake.release(.events)
        await refresh.value
        #expect(Set(store.events.map(\.id)) == ["e1", "e2"])
        #expect(store.calendars.map(\.id) == ["a", "b"])
        #expect(store.eventColors["5"]?.background == "#fbd75b")
        #expect(!store.isLoading)
    }

    @Test func hiddenCalendarsAndCancelledEventsAreNotVisible() async {
        let fake = FakeCalendarService(
            calendars: [calendarEntry("a"), calendarEntry("b")],
            events: [event("e1", "a", nycDate(2026, 12, 7, 9, 0), nycDate(2026, 12, 7, 10, 0)),
                     event("e2", "b", nycDate(2026, 12, 7, 9, 0), nycDate(2026, 12, 7, 10, 0)),
                     event("e3", "a", nycDate(2026, 12, 8, 9, 0), nycDate(2026, 12, 8, 10, 0),
                           status: "cancelled")])
        let store = makeStore(fake)
        await store.refresh()
        store.hiddenCalendarIDs = ["b"]
        #expect(store.visibleEvents.map(\.id) == ["e1"])
        store.hiddenCalendarIDs = []
        #expect(Set(store.visibleEvents.map(\.id)) == ["e1", "e2"])
    }

    @Test func colorAndEditabilityComeFromEventAndCalendar() async {
        var colored = event("c", "a", nycDate(2026, 12, 7, 9, 0), nycDate(2026, 12, 7, 10, 0))
        colored.colorId = "11"
        let plain = event("p", "a", nycDate(2026, 12, 7, 11, 0), nycDate(2026, 12, 7, 12, 0))
        let readOnly = event("r", "ro", nycDate(2026, 12, 7, 13, 0), nycDate(2026, 12, 7, 14, 0))
        let unknown = event("u", "missing", nycDate(2026, 12, 7, 15, 0), nycDate(2026, 12, 7, 16, 0))
        let fake = FakeCalendarService(
            calendars: [calendarEntry("a", color: "#33b679"), calendarEntry("ro", role: "reader")],
            events: [colored, plain, readOnly])
        await fake.update { $0.colors = ["11": ColorDefinition(background: "#dc2127", foreground: "#fff")] }
        let store = makeStore(fake)
        await store.refresh()

        #expect(store.colorHex(for: colored) == "#dc2127")
        #expect(store.colorHex(for: plain) == "#33b679")
        #expect(store.colorHex(for: unknown) == "#4285f4")
        #expect(store.calendar(for: plain)?.id == "a")
        #expect(store.canEdit(plain))
        #expect(!store.canEdit(readOnly))
        #expect(!store.canEdit(unknown))
    }

    @Test func staleWeekResultIsDiscarded() async {
        let fake = FakeCalendarService(
            calendars: [calendarEntry("a")],
            events: [event("weekA", "a", nycDate(2026, 12, 9, 9, 0), nycDate(2026, 12, 9, 10, 0)),
                     event("weekB", "a", nycDate(2026, 12, 15, 9, 0), nycDate(2026, 12, 15, 10, 0))])
        let store = makeStore(fake)

        await fake.hold(.events)
        let weekA = Task { await store.refresh() }
        await fake.waitUntilWaiting(.events)
        store.showNextWeek()
        #expect(store.weekStart == nycDate(2026, 12, 13, 0, 0))
        #expect(await waitUntil { store.events.map(\.id) == ["weekB"] })

        await fake.release(.events)
        await weekA.value
        #expect(store.events.map(\.id) == ["weekB"])
        #expect(!store.isLoading)
    }

    @Test func weekNavigationMovesWeekStartAndRefreshes() async {
        let fake = FakeCalendarService(calendars: [calendarEntry("a")])
        let store = makeStore(fake)
        #expect(store.weekStart == nycDate(2026, 12, 6, 0, 0))
        store.showPreviousWeek()
        #expect(store.weekStart == nycDate(2026, 11, 29, 0, 0))
        store.showNextWeek()
        store.showNextWeek()
        #expect(store.weekStart == nycDate(2026, 12, 13, 0, 0))
        store.showToday()
        #expect(store.weekStart == nycDate(2026, 12, 6, 0, 0))
        #expect(await waitUntil { await fake.count(.calendars) == 4 })
    }

    @Test func createIsOptimisticThenReplaced() async {
        let fake = FakeCalendarService(calendars: [calendarEntry("a")])
        let store = makeStore(fake)
        var draft = EventDraft.new(start: nycDate(2026, 12, 8, 14, 0), calendarID: "a")
        draft.title = "Lunch"

        await fake.hold(.insert)
        let create = Task { await store.create(draft, sendUpdates: .none) }
        await fake.waitUntilWaiting(.insert)
        let placeholder = store.visibleEvents.first { $0.id.hasPrefix("local-") }
        #expect(placeholder?.summary == "Lunch")
        #expect(placeholder?.calendarID == "a")
        #expect(placeholder?.start.dateTime == nycDate(2026, 12, 8, 14, 0))

        await fake.release(.insert)
        await create.value
        #expect(store.events.map(\.id) == ["server-1"])
        #expect(store.events.first?.summary == "Lunch")
        #expect(store.banner == nil)
    }

    @Test func failedCreateRemovesPlaceholderAndShowsBanner() async {
        let fake = FakeCalendarService(calendars: [calendarEntry("a")])
        await fake.update { $0.failNext = .http(status: 403, message: "Forbidden") }
        let store = makeStore(fake)
        await store.create(EventDraft.new(start: nycDate(2026, 12, 8, 14, 0), calendarID: "a"), sendUpdates: .none)
        #expect(!store.events.contains { $0.id.hasPrefix("local-") })
        #expect(store.banner == "Couldn't save to Google: Forbidden. Showing what Google has.")
        store.dismissBanner()
        #expect(store.banner == nil)
    }

    @Test func failedMoveRestoresOnlyThatEvent() async {
        let x = event("X", "a", nycDate(2026, 12, 9, 10, 0), nycDate(2026, 12, 9, 11, 0), summary: "X")
        let y = event("Y", "a", nycDate(2026, 12, 9, 13, 0), nycDate(2026, 12, 9, 14, 0), summary: "Y")
        let fake = FakeCalendarService(calendars: [calendarEntry("a")], events: [x, y])
        let store = makeStore(fake)
        await store.refresh()

        await fake.hold(.patch)
        await fake.update { $0.failNext = .http(status: 500, message: "Backend Error") }
        let move = Task {
            await store.move(x, toStart: nycDate(2026, 12, 9, 15, 0), end: nycDate(2026, 12, 9, 16, 0),
                             scope: .thisEvent, sendUpdates: .none)
        }
        await fake.waitUntilWaiting(.patch)
        #expect(store.events.first { $0.id == "X" }?.start.dateTime == nycDate(2026, 12, 9, 15, 0))

        await fake.update { fake in
            if let i = fake.stored.firstIndex(where: { $0.id == "Y" }) { fake.stored[i].summary = "Y2" }
        }
        await store.refresh()
        #expect(store.events.first { $0.id == "Y" }?.summary == "Y2")

        await fake.release(.patch)
        await move.value
        #expect(store.events.first { $0.id == "X" }?.start.dateTime == nycDate(2026, 12, 9, 10, 0))
        #expect(store.events.first { $0.id == "Y" }?.summary == "Y2")
        #expect(store.banner == "Couldn't save to Google: Backend Error. Showing what Google has.")
    }

    @Test func failedMoveWithoutRefreshRestoresOriginalTime() async {
        let x = event("X", "a", nycDate(2026, 12, 9, 10, 0), nycDate(2026, 12, 9, 11, 0))
        let fake = FakeCalendarService(calendars: [calendarEntry("a")], events: [x])
        let store = makeStore(fake)
        await store.refresh()
        await fake.update { $0.failNext = .http(status: 500, message: "Backend Error") }
        await store.move(x, toStart: nycDate(2026, 12, 9, 15, 0), end: nycDate(2026, 12, 9, 16, 0),
                         scope: .thisEvent, sendUpdates: .none)
        #expect(store.events == [x])
    }

    @Test func moveThisEventSendsTimedOrAllDay() async {
        let timed = event("T", "a", nycDate(2026, 12, 9, 10, 0), nycDate(2026, 12, 9, 11, 0))
        let allDay = CalendarEvent(id: "D", start: EventDateTime(date: "2026-12-09"),
                                   end: EventDateTime(date: "2026-12-10"), calendarID: "a")
        let fake = FakeCalendarService(calendars: [calendarEntry("a")], events: [timed, allDay])
        let store = makeStore(fake)
        await store.refresh()

        await store.move(timed, toStart: nycDate(2026, 12, 10, 9, 0), end: nycDate(2026, 12, 10, 10, 0),
                         scope: .thisEvent, sendUpdates: .all)
        await store.move(allDay, toStart: nycDate(2026, 12, 11, 0, 0), end: nycDate(2026, 12, 12, 0, 0),
                         scope: .thisEvent, sendUpdates: .none)
        let patches = await fake.patches
        #expect(patches.map(\.eventID) == ["T", "D"])
        #expect(patches[0].body.start == .timed(nycDate(2026, 12, 10, 9, 0), timeZone: nyc.timeZone))
        #expect(patches[0].body.end == .timed(nycDate(2026, 12, 10, 10, 0), timeZone: nyc.timeZone))
        #expect(patches[0].sendUpdates == .all)
        #expect(patches[1].body.start == EventDateTime(date: "2026-12-11"))
        #expect(patches[1].body.end == EventDateTime(date: "2026-12-12"))
        #expect(store.events.first { $0.id == "D" }?.start.date == "2026-12-11")
    }

    @Test func successfulMoveWinsOverOverlappingRefresh() async {
        let x = event("X", "a", nycDate(2026, 12, 9, 10, 0), nycDate(2026, 12, 9, 11, 0))
        let fake = FakeCalendarService(calendars: [calendarEntry("a")], events: [x])
        let store = makeStore(fake)
        await store.refresh()

        await fake.hold(.events)
        let refresh = Task { await store.refresh() }
        await fake.waitUntilWaiting(.events)  // this refresh has read X at 10:00
        await store.move(x, toStart: nycDate(2026, 12, 9, 15, 0), end: nycDate(2026, 12, 9, 16, 0),
                         scope: .thisEvent, sendUpdates: .none)
        await fake.release(.events)
        await refresh.value
        #expect(store.events.first { $0.id == "X" }?.start.dateTime == nycDate(2026, 12, 9, 15, 0))
        #expect(!store.isLoading)
    }

    @Test func weekChangeRefreshSupersededByWriteIsReissued() async {
        let x = event("X", "a", nycDate(2026, 12, 9, 10, 0), nycDate(2026, 12, 9, 11, 0))
        let weekB = event("weekB", "a", nycDate(2026, 12, 15, 9, 0), nycDate(2026, 12, 15, 10, 0))
        let fake = FakeCalendarService(calendars: [calendarEntry("a")], events: [x, weekB])
        let store = makeStore(fake)
        await store.refresh()

        await fake.hold(.events)
        store.showNextWeek()
        await fake.waitUntilWaiting(.events)
        await store.move(x, toStart: nycDate(2026, 12, 9, 15, 0), end: nycDate(2026, 12, 9, 16, 0),
                         scope: .thisEvent, sendUpdates: .none)
        await fake.release(.events)
        #expect(await waitUntil { store.events.map(\.id) == ["weekB"] && !store.isLoading })
    }

    @Test func firstLoadSupersededByCreateStillLoads() async {
        let fake = FakeCalendarService(calendars: [calendarEntry("a")])
        let store = makeStore(fake)
        await fake.hold(.events)
        let load = Task { await store.refresh() }
        await fake.waitUntilWaiting(.events)
        await store.create(EventDraft.new(start: nycDate(2026, 12, 8, 14, 0), calendarID: "a"), sendUpdates: .none)
        await fake.release(.events)
        await load.value
        #expect(store.calendars.map(\.id) == ["a"])
        #expect(store.events.map(\.id) == ["server-1"])
        #expect(!store.isLoading)
    }

    @Test func seriesDeleteRemovesInstancesFetchedMidDelete() async {
        let i1 = event("s_1", "a", nycDate(2026, 12, 7, 9, 0), nycDate(2026, 12, 7, 10, 0), recurringEventId: "s")
        let i2 = event("s_2", "a", nycDate(2026, 12, 14, 9, 0), nycDate(2026, 12, 14, 10, 0), recurringEventId: "s")
        let other = event("o", "a", nycDate(2026, 12, 15, 12, 0), nycDate(2026, 12, 15, 13, 0))
        let fake = FakeCalendarService(calendars: [calendarEntry("a")], events: [i1, i2, other])
        let store = makeStore(fake)
        await store.refresh()

        await fake.hold(.delete)
        let delete = Task { await store.delete(i1, scope: .allEvents, sendUpdates: .none) }
        await fake.waitUntilWaiting(.delete)
        store.showNextWeek()  // Google still has the series
        #expect(await waitUntil { Set(store.events.map(\.id)) == ["s_2", "o"] })
        await fake.release(.delete)
        await delete.value
        #expect(store.events.map(\.id) == ["o"])
    }

    @Test func successfulDeleteStaysDeletedAfterOverlappingRefresh() async {
        let x = event("X", "a", nycDate(2026, 12, 9, 10, 0), nycDate(2026, 12, 9, 11, 0))
        let fake = FakeCalendarService(calendars: [calendarEntry("a")], events: [x])
        let store = makeStore(fake)
        await store.refresh()

        await fake.hold(.delete)
        let delete = Task { await store.delete(x, scope: .thisEvent, sendUpdates: .none) }
        await fake.waitUntilWaiting(.delete)
        await store.refresh()  // Google still has X
        #expect(store.events.map(\.id) == ["X"])
        await fake.release(.delete)
        await delete.value
        #expect(store.events.isEmpty)
    }

    @Test func failedDeleteReinserts() async {
        let x = event("X", "a", nycDate(2026, 12, 9, 10, 0), nycDate(2026, 12, 9, 11, 0))
        let fake = FakeCalendarService(calendars: [calendarEntry("a")], events: [x])
        let store = makeStore(fake)
        await store.refresh()

        await fake.hold(.delete)
        await fake.update { $0.failNext = .http(status: 403, message: "Forbidden") }
        let delete = Task { await store.delete(x, scope: .thisEvent, sendUpdates: .none) }
        await fake.waitUntilWaiting(.delete)
        #expect(store.events.isEmpty)

        await fake.release(.delete)
        await delete.value
        #expect(store.events.map(\.id) == ["X"])
        #expect(store.banner == "Couldn't save to Google: Forbidden. Showing what Google has.")
    }

    @Test func deleteAllEventsRemovesEveryInstanceLocally() async {
        let i1 = event("s_1", "a", nycDate(2026, 12, 7, 9, 0), nycDate(2026, 12, 7, 10, 0), recurringEventId: "s")
        let i2 = event("s_2", "a", nycDate(2026, 12, 8, 9, 0), nycDate(2026, 12, 8, 10, 0), recurringEventId: "s")
        let other = event("o", "a", nycDate(2026, 12, 8, 12, 0), nycDate(2026, 12, 8, 13, 0))
        let fake = FakeCalendarService(calendars: [calendarEntry("a")], events: [i1, i2, other])
        let store = makeStore(fake)
        await store.refresh()

        await fake.hold(.delete)
        let delete = Task { await store.delete(i1, scope: .allEvents, sendUpdates: .all) }
        await fake.waitUntilWaiting(.delete)
        #expect(store.visibleEvents.map(\.id) == ["o"])

        await fake.release(.delete)
        await delete.value
        let deletes = await fake.deletes
        #expect(deletes.map(\.eventID) == ["s"])
        #expect(deletes.map(\.calendarID) == ["a"])
        #expect(store.events.map(\.id) == ["o"])
    }

    @Test func respondPatchesFullAttendeeListWithSelfChanged() async {
        var invite = event("inv", "a", nycDate(2026, 12, 9, 10, 0), nycDate(2026, 12, 9, 11, 0))
        invite.organizer = Organizer(email: "boss@example.com")
        invite.attendees = [
            Attendee(email: "boss@example.com", responseStatus: .accepted, organizer: true),
            Attendee(email: "me@example.com", displayName: "Me", responseStatus: .needsAction, isSelf: true),
            Attendee(email: "pat@example.com", responseStatus: .tentative),
        ]
        let fake = FakeCalendarService(calendars: [calendarEntry("a")], events: [invite])
        let store = makeStore(fake)
        await store.refresh()

        await store.respond(to: invite, with: .accepted)
        var expected = invite.attendees!
        expected[1].responseStatus = .accepted
        let patches = await fake.patches
        #expect(patches.count == 1)
        #expect(patches.first?.eventID == "inv")
        #expect(patches.first?.body.attendees == expected)
        #expect(patches.first?.sendUpdates == .all)
        #expect(store.events.first?.myResponse == .accepted)
    }

    @Test func moveAllEventsShiftsMaster() async {
        let instance = event("s_1207", "a", nycDate(2026, 12, 7, 9, 0), nycDate(2026, 12, 7, 10, 0),
                             recurringEventId: "s")
        let master = series("s", nycDate(2026, 10, 5, 9, 0), nycDate(2026, 10, 5, 10, 0))
        let fake = FakeCalendarService(calendars: [calendarEntry("a")], events: [instance])
        await fake.update { $0.masters = ["s": master] }
        let store = makeStore(fake)
        await store.refresh()

        await store.move(instance, toStart: nycDate(2026, 12, 8, 10, 30), end: nycDate(2026, 12, 8, 11, 30),
                         scope: .allEvents, sendUpdates: .all)
        let patches = await fake.patches
        #expect(patches.count == 1)
        #expect(patches.first?.eventID == "s")
        #expect(patches.first?.body.start == .timed(nycDate(2026, 10, 6, 10, 30), timeZone: nyc.timeZone))
        #expect(patches.first?.body.end == .timed(nycDate(2026, 10, 6, 11, 30), timeZone: nyc.timeZone))
        #expect(await fake.count(.calendars) == 2, "refreshes after the series patch")
        #expect(store.banner == nil)
    }

    @Test func updateAllEventsTargetsSeries() async {
        let instance = event("s_1207", "a", nycDate(2026, 12, 7, 9, 0), nycDate(2026, 12, 7, 10, 0),
                             summary: "Standup", recurringEventId: "s")
        let master = series("s", nycDate(2026, 10, 5, 9, 0), nycDate(2026, 10, 5, 10, 0), summary: "Standup")
        let fake = FakeCalendarService(calendars: [calendarEntry("a")], events: [instance])
        await fake.update { $0.masters = ["s": master] }
        let store = makeStore(fake)
        await store.refresh()

        var draft = EventDraft(event: instance, calendar: nyc)
        draft.title = "Daily sync"
        draft.start = nycDate(2026, 12, 7, 11, 0)
        draft.end = nycDate(2026, 12, 7, 12, 0)
        await store.update(instance, with: draft, scope: .allEvents, sendUpdates: .all)

        let patches = await fake.patches
        #expect(patches.count == 1)
        #expect(patches.first?.eventID == "s")
        #expect(patches.first?.calendarID == "a")
        #expect(patches.first?.body.summary == "Daily sync")
        #expect(patches.first?.body.start == .timed(nycDate(2026, 10, 5, 11, 0), timeZone: nyc.timeZone))
        #expect(patches.first?.body.end == .timed(nycDate(2026, 10, 5, 12, 0), timeZone: nyc.timeZone))
        #expect(patches.first?.body.recurrence == nil)
        #expect(await fake.count(.calendars) == 2, "refreshes after the series patch")
    }

    @Test func updateAllEventsWithoutTimeChangeOmitsStartAndEnd() async {
        let instance = event("s_1207", "a", nycDate(2026, 12, 7, 9, 0), nycDate(2026, 12, 7, 10, 0),
                             summary: "Standup", recurringEventId: "s")
        let master = series("s", nycDate(2026, 10, 5, 9, 0), nycDate(2026, 10, 5, 10, 0), summary: "Standup")
        let fake = FakeCalendarService(calendars: [calendarEntry("a")], events: [instance])
        await fake.update { $0.masters = ["s": master] }
        let store = makeStore(fake)
        await store.refresh()

        var draft = EventDraft(event: instance, calendar: nyc)
        draft.title = "Daily sync"
        await store.update(instance, with: draft, scope: .allEvents, sendUpdates: .none)
        let patches = await fake.patches
        #expect(patches.first?.eventID == "s")
        #expect(patches.first?.body.summary == "Daily sync")
        #expect(patches.first?.body.start == nil)
        #expect(patches.first?.body.end == nil)
    }

    @Test func updateThisEventPatchesTheInstance() async {
        let instance = event("s_1207", "a", nycDate(2026, 12, 7, 9, 0), nycDate(2026, 12, 7, 10, 0),
                             summary: "Standup", recurringEventId: "s")
        let fake = FakeCalendarService(calendars: [calendarEntry("a")], events: [instance])
        let store = makeStore(fake)
        await store.refresh()

        var draft = EventDraft(event: instance, calendar: nyc)
        draft.title = "Standup (moved)"
        draft.start = nycDate(2026, 12, 7, 11, 0)
        draft.end = nycDate(2026, 12, 7, 11, 15)
        await store.update(instance, with: draft, scope: .thisEvent, sendUpdates: .none)

        let patches = await fake.patches
        #expect(patches.map(\.eventID) == ["s_1207"])
        #expect(patches.first?.body.start == .timed(nycDate(2026, 12, 7, 11, 0), timeZone: nyc.timeZone))
        #expect(patches.first?.body.recurrence == nil)
        #expect(await fake.count(.event) == 0)
        #expect(store.events.first?.summary == "Standup (moved)")
    }

    @Test(arguments: [AuthError.invalidGrant, .signedOut])
    func invalidGrantDuringRefreshCallsOnSignedOut(_ error: AuthError) async {
        let fake = FakeCalendarService(calendars: [calendarEntry("a")])
        await fake.update { $0.readError = error }
        let store = makeStore(fake)
        var signedOut = 0
        store.onSignedOut = { signedOut += 1 }
        await store.refresh()
        #expect(signedOut == 1)
        #expect(store.banner == nil)
        #expect(!store.isLoading)
    }

    @Test func refreshErrorKeepsEventsAndSetsBanner() async {
        let x = event("X", "a", nycDate(2026, 12, 9, 10, 0), nycDate(2026, 12, 9, 11, 0))
        let fake = FakeCalendarService(calendars: [calendarEntry("a")], events: [x])
        let store = makeStore(fake)
        await store.refresh()
        await fake.update { $0.readError = GoogleAPIError.http(status: 503, message: "Service Unavailable") }
        await store.refresh()
        #expect(store.events.map(\.id) == ["X"])
        #expect(store.banner?.contains("Service Unavailable") == true)
    }

    @Test func refreshClearsLoadBannerButKeepsSaveBanner() async {
        let fake = FakeCalendarService(calendars: [calendarEntry("a")])
        let store = makeStore(fake)
        await fake.update { $0.readError = GoogleAPIError.http(status: 503, message: "Service Unavailable") }
        await store.refresh()
        #expect(store.banner == "Couldn't load from Google: Service Unavailable.")
        await fake.update { $0.readError = nil }
        await store.refresh()
        #expect(store.banner == nil)

        await fake.update { $0.failNext = .http(status: 403, message: "Forbidden") }
        await store.create(EventDraft.new(start: nycDate(2026, 12, 8, 14, 0), calendarID: "a"), sendUpdates: .none)
        await store.refresh()
        #expect(store.banner == "Couldn't save to Google: Forbidden. Showing what Google has.")
    }

    @Test func pollingRefreshesOnIntervalAndStops() async {
        let fake = FakeCalendarService(calendars: [calendarEntry("a")])
        let store = makeStore(fake, poll: .milliseconds(50))

        await fake.hold(.calendars)
        store.startPolling()
        store.startPolling()
        await fake.waitUntilWaiting(.calendars)
        try? await Task.sleep(for: .milliseconds(100))
        #expect(await fake.count(.calendars) == 1, "a second start must not add a second loop")

        await fake.release(.calendars)
        #expect(await waitUntil { await fake.count(.calendars) >= 3 })

        store.stopPolling()
        // A refresh already in flight may still reach the service; let it land before counting.
        #expect(await waitUntil { !store.isLoading })
        let afterStop = await fake.count(.calendars)
        try? await Task.sleep(for: .milliseconds(250))
        #expect(await fake.count(.calendars) == afterStop)
    }

    @Test func theCurrentWeekRollsOverWhilePolling() async {
        let clock = TestClock(nycDate(2026, 12, 12, 23, 59)) // Saturday night
        let store = CalendarStore(service: FakeCalendarService(calendars: [calendarEntry("a")]), geometry: geometry,
                                  now: { clock.now }, pollInterval: .milliseconds(10))
        store.startPolling()
        defer { store.stopPolling() }
        #expect(store.weekStart == nycDate(2026, 12, 6, 0, 0))
        clock.advance(120)
        #expect(await waitUntil { store.weekStart == nycDate(2026, 12, 13, 0, 0) })
    }

    @Test func anotherWeekOnScreenDoesNotRollOver() async {
        let clock = TestClock(nycDate(2026, 12, 12, 23, 59))
        let fake = FakeCalendarService(calendars: [calendarEntry("a")])
        let store = CalendarStore(service: fake, geometry: geometry, now: { clock.now }, pollInterval: .milliseconds(10))
        store.showPreviousWeek()
        clock.advance(120)
        store.startPolling()
        defer { store.stopPolling() }
        #expect(await waitUntil { await fake.count(.calendars) >= 4 })
        #expect(store.weekStart == nycDate(2026, 11, 29, 0, 0))
    }

    @Test func stoppingPollingMidRefreshShowsNoBanner() async {
        let fake = FakeCalendarService(calendars: [calendarEntry("a")])
        let store = makeStore(fake, poll: .milliseconds(50))
        await fake.hold(.calendars)
        store.startPolling()
        await fake.waitUntilWaiting(.calendars)
        store.stopPolling()
        // What URLSession throws when its task is cancelled; only the store's cancellation check hides it.
        await fake.update { $0.readError = URLError(.cancelled) }
        await fake.release(.calendars)
        #expect(await waitUntil { !store.isLoading })
        #expect(store.banner == nil)
    }

    @Test func demoServiceProducesOverlapsAndAllDay() async throws {
        let now = nycDate(2026, 12, 9, 12, 0)
        let demo = DemoCalendarService(now: now, geometry: geometry)
        let calendars = try await demo.calendars()
        #expect(calendars.compactMap(\.backgroundColor) == ["#7986cb", "#33b679", "#f6bf26"])
        #expect(calendars.filter { !$0.isWritable }.count == 1)

        let weekStart = geometry.weekStart(containing: now)
        let range = geometry.interval(from: weekStart)
        var events: [CalendarEvent] = []
        for calendar in calendars {
            events += try await demo.events(calendarID: calendar.id, in: range)
        }
        #expect(layoutTimed(events, weekStart: weekStart, geometry: geometry).contains { $0.columnCount == 2 })
        #expect(!layoutAllDay(events, weekStart: weekStart, geometry: geometry).isEmpty)
        #expect(events.contains { $0.meetURL != nil && $0.myResponse == .needsAction })
        #expect(events.contains { $0.myResponse == .declined })

        let instance = try #require(events.first { $0.recurringEventId != nil })
        let master = try await demo.event(calendarID: instance.calendarID, eventID: instance.recurringEventId!)
        #expect(master.recurrence == ["RRULE:FREQ=WEEKLY"])
    }

    @Test func demoServiceWritesMutateItsList() async throws {
        let now = nycDate(2026, 12, 9, 12, 0)
        let demo = DemoCalendarService(now: now, geometry: geometry)
        let range = geometry.interval(from: geometry.weekStart(containing: now))
        let calendarID = try await demo.calendars()[0].id
        let draft = EventDraft.new(start: nycDate(2026, 12, 10, 15, 0), calendarID: calendarID)
        let created = try await demo.insert(draft.body(original: nil, calendar: nyc, requestID: { "r" }),
                                            calendarID: calendarID, sendUpdates: .none)
        #expect(try await demo.events(calendarID: calendarID, in: range).contains { $0.id == created.id })

        let renamed = try await demo.patch(eventID: created.id, calendarID: calendarID,
                                           body: EventBody(summary: "Renamed"), sendUpdates: .none)
        #expect(renamed.summary == "Renamed")
        try await demo.delete(eventID: created.id, calendarID: calendarID, sendUpdates: .none)
        #expect(try await !demo.events(calendarID: calendarID, in: range).contains { $0.id == created.id })
    }

    @Test func demoSeriesMoveShiftsItsInstance() async throws {
        let demo = DemoCalendarService(now: nycDate(2026, 12, 9, 12, 0), geometry: geometry)
        let store = CalendarStore(service: demo, geometry: geometry, now: { nycDate(2026, 12, 9, 12, 0) })
        await store.refresh()
        let instance = try #require(store.events.first { $0.id == "demo-standup_1" })
        #expect(instance.start.dateTime == nycDate(2026, 12, 7, 9, 0))

        await store.move(instance, toStart: nycDate(2026, 12, 8, 10, 30), end: nycDate(2026, 12, 8, 10, 45),
                         scope: .allEvents, sendUpdates: .none)
        #expect(store.banner == nil)
        let moved = try #require(store.events.first { $0.id == "demo-standup_1" })
        #expect(moved.start.dateTime == nycDate(2026, 12, 8, 10, 30))
        #expect(moved.end.dateTime == nycDate(2026, 12, 8, 10, 45))
        let master = try await demo.event(calendarID: "demo-work", eventID: "demo-standup")
        #expect(master.start.dateTime == nycDate(2026, 11, 10, 10, 30))
    }
}
