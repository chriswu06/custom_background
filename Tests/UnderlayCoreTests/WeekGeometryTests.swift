import Testing
import Foundation
@testable import UnderlayCore

@Test func weekStartsOnLocaleFirstWeekday() {
    let sun = WeekGeometry(calendar: .nyc)
    #expect(sun.weekStart(containing: nycDate(2026,12,11,15,0)) == nycDate(2026,12,6,0,0))
    var mon = Calendar.nyc; mon.firstWeekday = 2
    #expect(WeekGeometry(calendar: mon).weekStart(containing: nycDate(2026,12,11,15,0)) == nycDate(2026,12,7,0,0))
}

@Test func dstWeekHasSevenMidnights() {
    let g = WeekGeometry(calendar: .nyc)
    let days = g.days(from: nycDate(2026,11,1,0,0))
    #expect(days.count == 7)
    #expect(days.map { g.minutesFromMidnight($0) } == Array(repeating: 0, count: 7))
    #expect(days[1] == nycDate(2026,11,2,0,0))
}

@Test func intervalSpansWeekToStartOfDayEight() {
    let g = WeekGeometry(calendar: .nyc)
    let ws = nycDate(2026,11,1,0,0)
    let i = g.interval(from: ws)
    #expect(i.start == ws)
    #expect(i.end == nycDate(2026,11,8,0,0))
}

@Test func minutesFromMidnightIsWallClock() {
    let g = WeekGeometry(calendar: .nyc)
    #expect(g.minutesFromMidnight(nycDate(2026,12,11,9,30)) == 570)
}
