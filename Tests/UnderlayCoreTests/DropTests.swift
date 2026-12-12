import Testing
import CoreGraphics
import Foundation
@testable import UnderlayCore

/// Where a drag lands: `DragMath`'s raw times kept inside the visible week (Sun Dec 6 – Sat Dec 12 2026).
@Suite struct DropTests {
    let geo = WeekGeometry(calendar: .nyc)
    let weekStart = nycDate(2026, 12, 6, 0, 0)

    func drop(_ s: Date, _ e: Date, dx: CGFloat = 0, dy: CGFloat = 0) -> (start: Date, end: Date) {
        DragMath.droppedTimed(start: s, end: e, translation: CGSize(width: dx, height: dy),
                              columnWidth: 100, hourHeight: 48, weekStart: weekStart, geometry: geo)
    }

    @Test func ordinaryDropMatchesMovedTimed() {
        let r = drop(nycDate(2026, 12, 8, 10, 0), nycDate(2026, 12, 8, 11, 0), dx: 100, dy: 24)
        #expect(r.start == nycDate(2026, 12, 9, 10, 30))
        #expect(r.end == nycDate(2026, 12, 9, 11, 30))
    }

    @Test func horizontalDropKeepsAnOffGridTime() {
        let r = drop(nycDate(2026, 12, 8, 10, 10), nycDate(2026, 12, 8, 10, 40), dx: 100, dy: 3)
        #expect(r.start == nycDate(2026, 12, 9, 10, 10))
        #expect(r.end == nycDate(2026, 12, 9, 10, 40))
    }

    @Test func dropPastEitherEdgeClampsToTheFirstOrLastDay() {
        let s = nycDate(2026, 12, 8, 10, 0), e = nycDate(2026, 12, 8, 11, 0)
        #expect(drop(s, e, dx: -900).start == nycDate(2026, 12, 6, 10, 0))
        #expect(drop(s, e, dx: 900).start == nycDate(2026, 12, 12, 10, 0))
    }

    @Test func dropAboveMidnightOfTheFirstDayStopsAtMidnight() {
        let r = drop(nycDate(2026, 12, 6, 0, 30), nycDate(2026, 12, 6, 1, 30), dy: -96)
        #expect(r.start == nycDate(2026, 12, 6, 0, 0))
        #expect(r.end == nycDate(2026, 12, 6, 1, 0))
    }

    @Test func dropBelowMidnightOfTheLastDayStopsAtTheLastSlot() {
        let r = drop(nycDate(2026, 12, 12, 22, 0), nycDate(2026, 12, 12, 23, 0), dy: 480)
        #expect(r.start == nycDate(2026, 12, 12, 23, 45))
    }

    @Test func eventThatBeganLastWeekCanStayOrMoveRightButNotFurtherLeft() {
        let s = nycDate(2026, 12, 5, 22, 0), e = nycDate(2026, 12, 6, 1, 0)
        #expect(drop(s, e, dx: -300).start == s)
        #expect(drop(s, e, dx: 100).start == nycDate(2026, 12, 6, 22, 0))
    }

    @Test func resizeStopsAtMidnightAndKeepsAnUntouchedEnd() {
        func resized(_ s: Date, _ e: Date, _ dy: CGFloat) -> Date {
            DragMath.droppedEnd(start: s, end: e, dy: dy, hourHeight: 48, geometry: geo)
        }
        let s = nycDate(2026, 12, 8, 22, 0)
        #expect(resized(s, nycDate(2026, 12, 8, 23, 0), 480) == nycDate(2026, 12, 9, 0, 0))
        // An end exactly at midnight belongs to the day before it.
        #expect(resized(s, nycDate(2026, 12, 9, 0, 0), 48) == nycDate(2026, 12, 9, 0, 0))
        #expect(resized(s, nycDate(2026, 12, 8, 23, 10), 2) == nycDate(2026, 12, 8, 23, 10))
        #expect(resized(s, nycDate(2026, 12, 8, 23, 0), 24) == nycDate(2026, 12, 8, 23, 30))
    }

    @Test func allDayDropClampsItsFirstDay() {
        func dropped(_ s: Date, _ e: Date, _ dx: CGFloat) -> (start: Date, endExclusive: Date) {
            DragMath.droppedAllDay(start: s, endExclusive: e, dx: dx, columnWidth: 100,
                                   weekStart: weekStart, geometry: geo)
        }
        let s = nycDate(2026, 12, 9, 0, 0), e = nycDate(2026, 12, 12, 0, 0)
        #expect(dropped(s, e, 110).start == nycDate(2026, 12, 10, 0, 0))
        #expect(dropped(s, e, -900).start == nycDate(2026, 12, 6, 0, 0))
        #expect(dropped(s, e, 900).start == nycDate(2026, 12, 12, 0, 0))
        #expect(dropped(s, e, 900).endExclusive == nycDate(2026, 12, 15, 0, 0))
    }
}
