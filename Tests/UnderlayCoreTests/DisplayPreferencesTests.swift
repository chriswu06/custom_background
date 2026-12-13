import Foundation
import Testing
@testable import UnderlayCore

@Suite struct DisplayPreferencesTests {
    static func base(_ locale: String) -> Calendar {
        var calendar = Calendar.nyc
        calendar.locale = Locale(identifier: locale)
        return calendar
    }
    let afternoon = nycDate(2026, 12, 9, 15, 5)

    func time(_ calendar: Calendar) -> String {
        afternoon.formatted(WeekGeometry(calendar: calendar).dateStyle.hour().minute())
            .replacingOccurrences(of: "\u{202F}", with: " ")
    }

    @Test func theClockFollowsTheMacUnlessChosen() {
        let us = Self.base("en_US"), uk = Self.base("en_GB")
        #expect(time(displayCalendar(base: us, clock: .system, weekStart: .system)) == "3:05 PM")
        #expect(time(displayCalendar(base: us, clock: .twentyFourHour, weekStart: .system)) == "15:05")
        #expect(time(displayCalendar(base: uk, clock: .system, weekStart: .system)) == "15:05")
        #expect(time(displayCalendar(base: uk, clock: .twelveHour, weekStart: .system)).lowercased() == "3:05 pm")
    }

    @Test func theChosenClockReachesEventLabels() {
        let event = timedEvent("e", afternoon, nycDate(2026, 12, 9, 16, 0))
        let calendar = displayCalendar(base: Self.base("en_US"), clock: .twentyFourHour, weekStart: .system)
        let label = event.timeLabel(geometry: WeekGeometry(calendar: calendar))
        #expect(label.contains("15:05") && !label.contains("PM"))
    }

    @Test func theWeekStartsOnTheChosenDay() {
        func start(_ choice: WeekStart) -> Date {
            WeekGeometry(calendar: displayCalendar(base: Self.base("en_US"), clock: .system, weekStart: choice))
                .weekStart(containing: afternoon)
        }
        #expect(start(.system) == nycDate(2026, 12, 6, 0, 0))
        #expect(start(.sunday) == nycDate(2026, 12, 6, 0, 0))
        #expect(start(.monday) == nycDate(2026, 12, 7, 0, 0))
        #expect(start(.saturday) == nycDate(2026, 12, 5, 0, 0))
    }

    @Test func choicesAreSaved() {
        let suite = freshSuite()
        let a = AppSettings(defaults: suite)
        #expect(a.theme == .system && a.clock == .system && a.weekStart == .system)
        (a.theme, a.clock, a.weekStart) = (.dark, .twentyFourHour, .monday)
        let b = AppSettings(defaults: suite)
        #expect(b.theme == .dark && b.clock == .twentyFourHour && b.weekStart == .monday)
    }
}

@MainActor @Suite struct WeekStartChangeTests {
    func store(today: Date) -> CalendarStore {
        CalendarStore(service: FakeCalendarService(), geometry: WeekGeometry(calendar: .nyc), now: { today })
    }
    var monday: WeekGeometry {
        WeekGeometry(calendar: displayCalendar(base: .nyc, clock: .system, weekStart: .monday))
    }

    /// On a Sunday, a Monday start puts today in the week before.
    @Test func todayStaysOnScreen() {
        let store = store(today: nycDate(2026, 12, 6, 12, 0))
        #expect(store.weekStart == nycDate(2026, 12, 6, 0, 0))
        store.use(monday)
        #expect(store.weekStart == nycDate(2026, 11, 30, 0, 0))
    }

    @Test func anotherWeekStaysOnScreen() {
        let store = store(today: nycDate(2026, 12, 6, 12, 0))
        store.showPreviousWeek()
        store.use(monday)
        #expect(store.weekStart == nycDate(2026, 11, 30, 0, 0))
        store.showPreviousWeek()
        store.use(WeekGeometry(calendar: .nyc))
        #expect(store.weekStart == nycDate(2026, 11, 22, 0, 0))
    }
}
