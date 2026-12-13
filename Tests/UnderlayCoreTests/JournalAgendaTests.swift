import Foundation
import Testing
@testable import UnderlayCore

@MainActor @Suite struct JournalAgendaTests {
    private let service = FakeCalendarService(
        calendars: [CalendarListEntry(id: "a", summary: "A", accessRole: "owner")],
        events: [CalendarEvent(id: "lunch", start: .timed(nycDate(2026, 12, 9, 12, 0), timeZone: Calendar.nyc.timeZone),
                               end: .timed(nycDate(2026, 12, 9, 13, 0), timeZone: Calendar.nyc.timeZone), calendarID: "a"),
                 CalendarEvent(id: "gym", start: .timed(nycDate(2026, 12, 10, 8, 0), timeZone: Calendar.nyc.timeZone),
                               end: .timed(nycDate(2026, 12, 10, 9, 0), timeZone: Calendar.nyc.timeZone), calendarID: "a")])
    private let wednesday = JournalDay(name: "2026-12-09")!
    private let thursday = JournalDay(name: "2026-12-10")!

    private func makeStore() -> CalendarStore {
        CalendarStore(service: service, geometry: WeekGeometry(calendar: .nyc), now: { nycDate(2026, 12, 9, 12, 0) })
    }

    @Test func loadsADay() async {
        let agenda = JournalAgenda(), store = makeStore()
        #expect(agenda.shown == nil && !agenda.didFail)
        await agenda.load(wednesday, from: store)
        #expect(agenda.shown?.timed.map(\.id) == ["lunch"] && !agenda.isLoading && !agenda.didFail)
    }

    @Test func anotherDayStartsEmptyAndTheSameDayDoesNotFlicker() async {
        let agenda = JournalAgenda(), store = makeStore()
        await agenda.load(wednesday, from: store)
        await service.hold(.events)
        let again = Task { await agenda.load(wednesday, from: store) }
        await service.waitUntilWaiting(.events)
        #expect(agenda.shown != nil && agenda.isLoading)
        await service.release(.events)
        await again.value
        await service.hold(.events)
        let other = Task { await agenda.load(thursday, from: store) }
        await service.waitUntilWaiting(.events)
        #expect(agenda.shown == nil && agenda.isLoading)
        await service.release(.events)
        await other.value
        #expect(agenda.shown?.timed.map(\.id) == ["gym"])
    }

    @Test func aLateAnswerForAnotherDayIsDropped() async {
        let agenda = JournalAgenda(), store = makeStore()
        await service.hold(.events)
        let late = Task { await agenda.load(wednesday, from: store) }
        await service.waitUntilWaiting(.events)
        await agenda.load(thursday, from: store)
        await service.release(.events)
        await late.value
        #expect(agenda.shown?.timed.map(\.id) == ["gym"] && !agenda.isLoading)
    }

    @Test func aFailureIsSaidAndKeepsWhatIsThere() async {
        let agenda = JournalAgenda(), store = makeStore()
        await service.update { $0.readError = URLError(.notConnectedToInternet) }
        await agenda.load(wednesday, from: store)
        #expect(agenda.shown == nil && agenda.didFail && !agenda.isLoading)
        await service.update { $0.readError = nil }
        await agenda.load(wednesday, from: store)
        #expect(agenda.shown != nil && !agenda.didFail)
        await service.update { $0.readError = URLError(.notConnectedToInternet) }
        await agenda.load(wednesday, from: store)
        #expect(agenda.shown != nil && agenda.didFail)
    }

    @Test func aCancelledLoadIsNoFailure() async {
        let agenda = JournalAgenda(), store = makeStore()
        await service.update { $0.readError = CancellationError() }
        await agenda.load(wednesday, from: store)
        #expect(!agenda.didFail)
    }

    @Test func signingOutOrInStartsOver() async {
        let agenda = JournalAgenda()
        await agenda.load(wednesday, from: makeStore())
        await agenda.load(wednesday, from: nil)
        #expect(agenda.shown == nil && !agenda.isLoading && !agenda.didFail)
        await service.update { $0.readError = URLError(.notConnectedToInternet) }
        await agenda.load(wednesday, from: makeStore())
        #expect(agenda.shown == nil && agenda.didFail)
    }
}
