import Foundation
import Testing
@testable import UnderlayCore

@Suite struct JournalDayTests {
    let nyc = TimeZone(identifier: "America/New_York")!

    @Test func isTheDateInTheUsersTimeZone() {
        let evening = nycDate(2026, 12, 12, 23, 30)
        #expect(JournalDay(evening, in: nyc).name == "2026-12-12")
        #expect(JournalDay(evening, in: TimeZone(identifier: "Europe/Berlin")!).name == "2026-12-13")
    }

    @Test(arguments: ["2026-12-12", "2024-02-29", "0999-01-01"]) func readsItsOwnName(_ name: String) {
        #expect(JournalDay(name: name)?.name == name)
    }

    @Test(arguments: ["2026-02-29", "2026-13-01", "2026-1-1", "2026-12-12 (conflict 1)", "", "12-12-2026", "+026-12-12", "２０２６-12-12"])
    func refusesOtherNames(_ name: String) {
        #expect(JournalDay(name: name) == nil)
    }

    @Test func countsDaysAcrossMonthsAndLeapDays() throws {
        let day = try #require(JournalDay(name: "2024-02-28"))
        #expect(day.adding(days: 1).name == "2024-02-29")
        #expect(day.adding(days: 2).name == "2024-03-01")
        #expect(day.adding(days: -59).name == "2023-12-31")
        #expect(day < day.adding(days: 1))
    }

    @Test(arguments: [Calendar.Identifier.gregorian, .buddhist, .japanese, .hebrew, .islamicUmmAlQura])
    func startsAtMidnightInAnyCalendar(_ identifier: Calendar.Identifier) throws {
        var calendar = Calendar(identifier: identifier)
        calendar.timeZone = nyc
        let day = try #require(JournalDay(name: "2026-03-08")) // clocks change that night
        #expect(day.start(in: calendar) == nycDate(2026, 3, 8, 0, 0))
        #expect(JournalDay(day.start(in: calendar), in: nyc) == day)
    }

    @Test func startsLaterWhereMidnightIsSkipped() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Africa/Cairo")! // 2024-04-26 began at 1:00
        let day = try #require(JournalDay(name: "2024-04-26"))
        #expect(JournalDay(day.start(in: calendar), in: calendar.timeZone) == day)
    }
}

@Suite struct JournalMonthTests {
    private func month(_ name: String, firstWeekday: Int, _ identifier: Calendar.Identifier = .gregorian) -> JournalMonth {
        var calendar = Calendar(identifier: identifier)
        calendar.timeZone = TimeZone(identifier: "America/New_York")!
        calendar.locale = Locale(identifier: "en_US")
        calendar.firstWeekday = firstWeekday
        return JournalMonth(containing: JournalDay(name: name)!, calendar: calendar)
    }

    @Test func weeksStartOnTheChosenDay() {
        let sunday = month("2026-12-12", firstWeekday: 1)
        #expect(sunday.weekdays.first == "S" && sunday.weekdays.count == 7)
        #expect(sunday.weeks.first?.map { $0?.number } == [nil, nil, 1, 2, 3, 4, 5]) // December 1 is a Tuesday
        #expect(sunday.weeks.count == 5 && sunday.weeks.allSatisfy { $0.count == 7 })
        #expect(sunday.weeks.last?.compactMap { $0?.day.name }.last == "2026-12-31")
        let monday = month("2026-12-12", firstWeekday: 2)
        #expect(monday.weekdays.first == "M")
        #expect(monday.weeks.first?.map { $0?.number } == [nil, 1, 2, 3, 4, 5, 6])
    }

    @Test func goesToOtherMonths() {
        let december = month("2026-12-31", firstWeekday: 1)
        #expect(december.adding(months: 1).days.first?.name == "2027-01-01")
        #expect(december.adding(months: -1).days.last?.name == "2026-11-30")
        #expect(december.adding(months: 2).days.count == 28)
    }

    @Test func showsTheMonthOfTheMacsOwnCalendar() {
        let hebrew = month("2026-12-12", firstWeekday: 1, .hebrew) // 2 Tevet 5787
        #expect(hebrew.days.first?.name == "2026-12-11")
        #expect(hebrew.weeks.joined().compactMap { $0 }.first { $0.day.name == "2026-12-12" }?.number == 2)
    }
}

@Suite struct JournalTimeTests {
    private let geometry = WeekGeometry(calendar: {
        var calendar = Calendar.nyc
        calendar.locale = Locale(identifier: "en_US")
        return calendar
    }())
    private let day = nycDate(2026, 12, 9, 0, 0)

    private func label(_ start: Date, _ end: Date, _ geometry: WeekGeometry? = nil) -> String {
        let zone = Calendar.nyc.timeZone
        let event = CalendarEvent(id: "e", start: .timed(start, timeZone: zone), end: .timed(end, timeZone: zone), calendarID: "a")
        return event.timeLabel(on: day, geometry: geometry ?? self.geometry)
            .replacingOccurrences(of: "\u{202F}", with: " ").replacingOccurrences(of: "\u{2009}", with: " ")
    }

    @Test func showsTheTimesOnThatDay() {
        #expect(label(nycDate(2026, 12, 9, 10, 0), nycDate(2026, 12, 9, 11, 30)) == "10:00 – 11:30 AM")
        #expect(label(nycDate(2026, 12, 9, 9, 0), nycDate(2026, 12, 9, 9, 0)) == "9:00 AM")
        #expect(label(nycDate(2026, 12, 9, 22, 0), nycDate(2026, 12, 10, 0, 0)) == "10:00 PM – 12:00 AM")
        #expect(label(nycDate(2026, 12, 9, 22, 0), nycDate(2026, 12, 10, 1, 0)) == "From 10:00 PM")
        #expect(label(nycDate(2026, 12, 8, 22, 0), nycDate(2026, 12, 9, 1, 0)) == "Until 1:00 AM")
        #expect(label(nycDate(2026, 12, 8, 22, 0), nycDate(2026, 12, 11, 1, 0)) == "All day")
        #expect(label(nycDate(2026, 12, 8, 22, 0), nycDate(2026, 12, 10, 0, 0)) == "All day")
    }

    @Test func followsTheClockSetting() {
        let clock = WeekGeometry(calendar: displayCalendar(base: geometry.calendar, clock: .twentyFourHour, weekStart: .system))
        #expect(label(nycDate(2026, 12, 9, 14, 0), nycDate(2026, 12, 9, 15, 0), clock) == "14:00 – 15:00")
    }
}
