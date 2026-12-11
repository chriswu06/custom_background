import Testing
import Foundation
@testable import UnderlayCore

private let g = WeekGeometry(calendar: .nyc)
private let week = nycDate(2026,12,6,0,0)

private func timed(_ events: [CalendarEvent]) -> [TimedSegment] {
    layoutTimed(events, weekStart: week, geometry: g)
}
private func seg(_ segs: [TimedSegment], _ id: String) -> TimedSegment { segs.first { $0.eventID == id }! }

@Test func overlappingEventsShareColumns() {
    let s = timed([
        timedEvent("A", nycDate(2026,12,11,9,0), nycDate(2026,12,11,10,0)),
        timedEvent("B", nycDate(2026,12,11,9,30), nycDate(2026,12,11,11,0)),
        timedEvent("C", nycDate(2026,12,11,10,0), nycDate(2026,12,11,10,30)),
    ])
    #expect(seg(s, "A").column == 0)
    #expect(seg(s, "B").column == 1)
    #expect(seg(s, "C").column == 0)
    #expect(s.allSatisfy { $0.columnCount == 2 && $0.dayIndex == 5 })
}

@Test func backToBackEventsDoNotOverlap() {
    let s = timed([
        timedEvent("A", nycDate(2026,12,11,9,0), nycDate(2026,12,11,10,0)),
        timedEvent("B", nycDate(2026,12,11,10,0), nycDate(2026,12,11,11,0)),
    ])
    #expect(s.allSatisfy { $0.column == 0 && $0.columnCount == 1 })
}

@Test func separateClustersHaveIndependentColumnCounts() {
    let s = timed([
        timedEvent("A", nycDate(2026,12,11,9,0), nycDate(2026,12,11,10,0)),
        timedEvent("B", nycDate(2026,12,11,9,0), nycDate(2026,12,11,10,0)),
        timedEvent("C", nycDate(2026,12,11,14,0), nycDate(2026,12,11,15,0)),
    ])
    #expect(seg(s, "A").columnCount == 2)
    #expect(seg(s, "B").columnCount == 2)
    #expect(seg(s, "C").columnCount == 1)
}

@Test func eventCrossingMidnightSplitsAcrossDays() {
    let s = timed([timedEvent("N", nycDate(2026,12,11,22,0), nycDate(2026,12,12,2,0))])
    #expect(s.count == 2)
    let d5 = s.first { $0.dayIndex == 5 }!
    let d6 = s.first { $0.dayIndex == 6 }!
    #expect(d5.start == nycDate(2026,12,11,22,0) && d5.end == nycDate(2026,12,12,0,0))
    #expect(d5.continuesAfter && !d5.continuesBefore)
    #expect(d6.start == nycDate(2026,12,12,0,0) && d6.end == nycDate(2026,12,12,2,0))
    #expect(d6.continuesBefore && !d6.continuesAfter)
}

@Test func eventsOutsideWeekAreDropped() {
    let s = timed([
        timedEvent("before", nycDate(2026,12,5,9,0), nycDate(2026,12,5,10,0)),
        timedEvent("after", nycDate(2026,12,13,9,0), nycDate(2026,12,13,10,0)),
    ])
    #expect(s.isEmpty)
}

@Test func cancelledAndAllDayAndZeroLengthAreSkippedInTimed() {
    let s = timed([
        timedEvent("x", nycDate(2026,12,11,9,0), nycDate(2026,12,11,10,0), status: "cancelled"),
        timedEvent("z", nycDate(2026,12,11,9,0), nycDate(2026,12,11,9,0)),
        allDayEvent("d", "2026-12-11", "2026-12-12"),
    ])
    #expect(s.isEmpty)
}

@Test func longerEventGetsEarlierColumnWhenStartsMatch() {
    let s = timed([
        timedEvent("short", nycDate(2026,12,11,9,0), nycDate(2026,12,11,9,30)),
        timedEvent("long", nycDate(2026,12,11,9,0), nycDate(2026,12,11,11,0)),
    ])
    #expect(seg(s, "long").column == 0)
    #expect(seg(s, "short").column == 1)
}

@Test func oneDayAllDayEventOccupiesOneColumn() {
    let s = layoutAllDay([allDayEvent("a", "2026-12-11", "2026-12-12")], weekStart: week, geometry: g)
    #expect(s == [AllDaySegment(eventID: "a", firstDay: 5, lastDay: 5, row: 0)])
}

@Test func multiDayAllDayEventsStackInRows() {
    let s = layoutAllDay([
        allDayEvent("Z", "2026-12-11", "2026-12-12"),
        allDayEvent("Y", "2026-12-09", "2026-12-12"),
        allDayEvent("X", "2026-12-07", "2026-12-10"),
    ], weekStart: week, geometry: g)
    func get(_ id: String) -> AllDaySegment { s.first { $0.eventID == id }! }
    #expect(get("X") == AllDaySegment(eventID: "X", firstDay: 1, lastDay: 3, row: 0))
    #expect(get("Y") == AllDaySegment(eventID: "Y", firstDay: 3, lastDay: 5, row: 1))
    #expect(get("Z") == AllDaySegment(eventID: "Z", firstDay: 5, lastDay: 5, row: 0))
}

@Test func allDayEventClippedToWeek() {
    let s = layoutAllDay([allDayEvent("a", "2026-12-03", "2026-12-09")], weekStart: week, geometry: g)
    #expect(s.first?.firstDay == 0 && s.first?.lastDay == 2)
}

@Test func allDayOutsideWeekCancelledAndTimedAreDropped() {
    var cancelled = allDayEvent("c", "2026-12-08", "2026-12-09"); cancelled.status = "cancelled"
    let s = layoutAllDay([
        allDayEvent("out", "2026-12-13", "2026-12-14"),
        cancelled,
        timedEvent("t", nycDate(2026,12,8,9,0), nycDate(2026,12,8,10,0)),
    ], weekStart: week, geometry: g)
    #expect(s.isEmpty)
}
