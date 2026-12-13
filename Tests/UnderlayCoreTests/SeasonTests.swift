import Foundation
import Testing
@testable import UnderlayCore

@Suite struct SeasonTests {
    private static let calendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "America/New_York")!
        return c
    }()

    private func day(_ month: Int, _ day: Int, _ hour: Int = 12) -> Date {
        Self.calendar.date(from: DateComponents(year: 2026, month: month, day: day, hour: hour))!
    }

    @Test(arguments: [(12, Season.winter), (1, .winter), (2, .winter), (3, .spring), (4, .spring), (5, .spring),
                      (6, .summer), (7, .summer), (8, .summer), (9, .fall), (10, .fall), (11, .fall)])
    func followsWholeMonths(month: Int, season: Season) {
        #expect(Season.on(day(month, 1, 0), calendar: Self.calendar, isSouthern: false) == season)
        #expect(Season.on(day(month, 28, 23), calendar: Self.calendar, isSouthern: false) == season)
    }

    @Test func isSwappedInTheSouth() {
        let seasons = [1, 4, 7, 10].map { Season.on(day($0, 15), calendar: Self.calendar, isSouthern: true) }
        #expect(seasons == [.summer, .fall, .winter, .spring])
    }

    @Test func knowsTheSouth() {
        for region in ["AU", "NZ", "ZA", "AR", "BR", "CL"] { #expect(Season.isSouthern(region: region)) }
        for region in ["US", "DE", "JP", "IN", "MX", nil] { #expect(!Season.isSouthern(region: region)) }
    }

    /// The months of another calendar don't line up with ours.
    @Test func worksWithAnotherCalendar() {
        var islamic = Calendar(identifier: .islamicUmmAlQura)
        islamic.timeZone = Self.calendar.timeZone
        #expect(Season.on(day(7, 15), calendar: islamic, isSouthern: false) == .summer)
    }

    @Test func aChosenSeasonIgnoresTheDate() {
        func season(_ choice: Decorations) -> Season? { choice.season(on: day(7, 4), calendar: Self.calendar, isSouthern: false) }
        #expect(season(.date) == .summer)
        #expect(season(.winter) == .winter)
        #expect(season(.spring) == .spring)
        #expect(season(.summer) == .summer)
        #expect(season(.fall) == .fall)
        #expect(season(.off) == nil)
    }

    @Test func theChoiceIsSaved() {
        let suite = freshSuite()
        #expect(AppSettings(defaults: suite).decorations == .date)
        AppSettings(defaults: suite).decorations = .off
        #expect(AppSettings(defaults: suite).decorations == .off)
        suite.set("monsoon", forKey: "decorations")
        #expect(AppSettings(defaults: suite).decorations == .date)
    }

    @Test func eveningIsFromSixToSix() {
        let hours = (0..<24).filter { Season.isEvening(day(7, 4, $0), calendar: Self.calendar) }
        #expect(hours == [0, 1, 2, 3, 4, 5, 18, 19, 20, 21, 22, 23])
    }
}
