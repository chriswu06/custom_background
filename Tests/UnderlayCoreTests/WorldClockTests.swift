import Foundation
import Testing
@testable import UnderlayCore

@MainActor
struct WorldClockTests {
    private let newYork = TimeZone(identifier: "America/New_York")!
    /// Monday, December 14, 2026, 23:42:37 in New York.
    private let lateMonday = Date(timeIntervalSince1970: 1_797_309_757)

    private func style(_ clock: ClockStyle) -> Date.FormatStyle {
        var base = Calendar(identifier: .gregorian)
        base.locale = Locale(identifier: "en_US")
        let calendar = displayCalendar(base: base, clock: clock, weekStart: .system)
        return Date.FormatStyle(locale: calendar.locale!, calendar: calendar)
    }

    @Test func aTwelveHourClockHasItsPeriodApart() {
        let reading = ClockReading(lateMonday, style: style(.twelveHour), zone: newYork)
        #expect(reading.time == "11:42")
        #expect(reading.period == "PM")
        #expect(reading.seconds == "37")
        #expect(reading.parts == ("11", "42"))
    }

    @Test func theTimeSplitsWhereverItsSeparatorIs() {
        #expect(ClockReading(lateMonday, style: style(.twentyFourHour), zone: newYork).parts == ("23", "42"))
        var finnish = Calendar(identifier: .gregorian)
        finnish.locale = Locale(identifier: "fi_FI")
        let reading = ClockReading(lateMonday, style: Date.FormatStyle(locale: finnish.locale!, calendar: finnish), zone: newYork)
        #expect(reading.parts == ("23", "42"))
    }

    @Test func aTwentyFourHourClockHasNoPeriod() {
        let reading = ClockReading(lateMonday, style: style(.twentyFourHour), zone: newYork)
        #expect(reading.time == "23:42")
        #expect(reading.period == nil)
    }

    @Test func otherPlacesShowTheirOwnTime() {
        let tokyo = ClockReading(lateMonday, style: style(.twentyFourHour), zone: TimeZone(identifier: "Asia/Tokyo")!)
        #expect(tokyo.time == "13:42")
    }

    @Test func placesAreNamedAfterTheirCity() {
        #expect(WorldClock.name(of: "America/New_York") == "New York")
        #expect(WorldClock.name(of: "America/Argentina/Buenos_Aires") == "Buenos Aires")
        #expect(WorldClock.name(of: "UTC") == "UTC")
    }

    @Test func theDifferenceIsInHoursAndMinutes() {
        #expect(WorldClock.difference(TimeZone(identifier: "Europe/London")!, from: newYork, at: lateMonday) == "+5 h")
        #expect(WorldClock.difference(TimeZone(identifier: "America/Los_Angeles")!, from: newYork, at: lateMonday) == "−3 h")
        #expect(WorldClock.difference(TimeZone(identifier: "Asia/Kolkata")!, from: newYork, at: lateMonday) == "+10 h 30 min")
        #expect(WorldClock.difference(TimeZone(identifier: "America/Toronto")!, from: newYork, at: lateMonday) == "Same time")
    }

    @Test func anotherDateIsSaid() {
        let calendar = Calendar(identifier: .gregorian)
        #expect(WorldClock.dayWord(TimeZone(identifier: "Asia/Tokyo")!, from: newYork, at: lateMonday, calendar: calendar) == "Tomorrow")
        #expect(WorldClock.dayWord(TimeZone(identifier: "America/Los_Angeles")!, from: newYork, at: lateMonday, calendar: calendar) == nil)
        #expect(WorldClock.dayWord(newYork, from: TimeZone(identifier: "Asia/Tokyo")!, at: lateMonday, calendar: calendar) == "Yesterday")
    }

    @Test func dayIsFromSixToSix() {
        #expect(!WorldClock.isDaytime(newYork, at: lateMonday))
        #expect(WorldClock.isDaytime(TimeZone(identifier: "Asia/Tokyo")!, at: lateMonday))
    }

    @Test func searchPutsNamesThatStartWithTheTextFirst() {
        let ids = ["America/Paramaribo", "Europe/Paris", "Asia/Tokyo", "Etc/GMT+5", "UTC", "America/Port-au-Prince"]
        #expect(WorldClock.search("par", in: ids) == ["America/Paramaribo", "Europe/Paris"])
        #expect(WorldClock.search("europe", in: ids) == ["Europe/Paris"])
        #expect(WorldClock.search("  ", in: ids).isEmpty)
        #expect(WorldClock.search("gmt", in: ids).isEmpty)
        #expect(WorldClock.search("new york").first == "America/New_York")
    }

    @Test func citiesAreKeptInOrderOnceEach() {
        let suite = UserDefaults(suiteName: "WorldClockTests-\(UUID())")!
        let model = ClockModel(defaults: suite)
        #expect(model.cities.isEmpty)
        model.add("Asia/Tokyo")
        model.add("Europe/London")
        model.add("Asia/Tokyo")
        model.add("Mars/Olympus_Mons")
        #expect(model.cities == ["Asia/Tokyo", "Europe/London"])
        #expect(ClockModel(defaults: suite).cities == ["Asia/Tokyo", "Europe/London"])
        model.remove("Asia/Tokyo")
        #expect(AppSettings(defaults: suite).clockCities == ["Europe/London"])
    }

    @Test func theDemoHasPlacesAndSavesNothing() {
        let model = ClockModel(defaults: nil)
        #expect(model.cities.count == 3)
        model.add("Europe/Paris")
        #expect(ClockModel(defaults: nil).cities.count == 3)
    }

    @Test func theClockStaysInTranslucent() {
        let list = PanelList(order: [], disabled: [], built: Set(PanelID.allCases))
        #expect(list.background(after: .clock, shows: .lastTab) == .clock)
    }
}
