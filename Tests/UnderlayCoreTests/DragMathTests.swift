import Testing
import CoreGraphics
import Foundation
@testable import UnderlayCore

@Suite struct DragMathTests {
    let geo = WeekGeometry(calendar: .nyc)
    let hourHeight: CGFloat = 48
    let columnWidth: CGFloat = 100

    func moved(_ s: Date, _ e: Date, dx: CGFloat = 0, dy: CGFloat = 0) -> (start: Date, end: Date) {
        DragMath.movedTimed(start: s, end: e, translation: CGSize(width: dx, height: dy),
                            columnWidth: columnWidth, hourHeight: hourHeight, geometry: geo)
    }

    @Test func smallTranslationIsClick() {
        #expect(DragMath.isClick(CGSize(width: 2, height: 3)))
        #expect(!DragMath.isClick(CGSize(width: 3, height: 3)))
    }

    @Test func verticalMoveSnapsTo15() {
        let r = moved(nycDate(2026, 12, 11, 10, 0), nycDate(2026, 12, 11, 11, 0), dy: 20)
        #expect(r.start == nycDate(2026, 12, 11, 10, 30))
        #expect(r.end == nycDate(2026, 12, 11, 11, 30))
    }

    @Test func offGridStartSnapsToGrid() {
        let r = moved(nycDate(2026, 12, 11, 10, 10), nycDate(2026, 12, 11, 10, 40))
        #expect(r.start == nycDate(2026, 12, 11, 10, 15))
        #expect(r.end == nycDate(2026, 12, 11, 10, 45))
    }

    @Test func horizontalMoveChangesDayKeepsTime() {
        let r = moved(nycDate(2026, 12, 11, 10, 0), nycDate(2026, 12, 11, 11, 0), dx: 210)
        #expect(r.start == nycDate(2026, 12, 13, 10, 0))
        #expect(r.end == nycDate(2026, 12, 13, 11, 0))
        #expect(DragMath.dayOffset(dx: -149, columnWidth: 100) == -1)
    }

    @Test func moveAcrossDSTKeepsWallClock() {
        let r = moved(nycDate(2026, 10, 31, 10, 0), nycDate(2026, 10, 31, 11, 0), dx: 100)
        #expect(r.start == nycDate(2026, 11, 1, 10, 0))
        #expect(r.end == nycDate(2026, 11, 1, 11, 0))
        #expect(r.end.timeIntervalSince(r.start) == 3600)
    }

    @Test func resizeSnapsAndClampsMinimum() {
        let s = nycDate(2026, 12, 11, 10, 0), e = nycDate(2026, 12, 11, 11, 0)
        #expect(DragMath.resizedEnd(start: s, end: e, dy: 30, hourHeight: hourHeight, geometry: geo)
                == nycDate(2026, 12, 11, 11, 45))
        #expect(DragMath.resizedEnd(start: s, end: e, dy: -200, hourHeight: hourHeight, geometry: geo)
                == nycDate(2026, 12, 11, 10, 15))
    }

    // 01:00-02:00 on Nov 1 2026 is ambiguous (01:00 happens twice), so the case starts at 00:00 EDT
    // and ends at the unambiguous 02:00 EST, three real hours later.
    @Test func resizeOnFallBackDayKeepsWallClock() {
        let s = nycDate(2026, 11, 1, 0, 0), e = nycDate(2026, 11, 1, 2, 0)
        let r = DragMath.resizedEnd(start: s, end: e, dy: 48, hourHeight: hourHeight, geometry: geo)
        #expect(r == nycDate(2026, 11, 1, 3, 0))
        let c = Calendar.nyc.dateComponents([.hour, .minute], from: r)
        #expect(c.hour == 3 && c.minute == 0)
    }

    @Test func allDayMoveShiftsBothDates() {
        let r = DragMath.movedAllDay(start: nycDate(2026, 12, 11, 0, 0), endExclusive: nycDate(2026, 12, 12, 0, 0),
                                     dayOffset: 3, geometry: geo)
        #expect(r.start == nycDate(2026, 12, 14, 0, 0))
        #expect(r.endExclusive == nycDate(2026, 12, 15, 0, 0))
    }

    @Test func seriesShiftAcrossDST() {
        let shift = SeriesShift.between(old: nycDate(2026, 11, 2, 9, 0), new: nycDate(2026, 11, 3, 10, 30), geometry: geo)
        #expect(shift == SeriesShift(days: 1, minutes: 90))
        #expect(shift.apply(to: nycDate(2026, 10, 5, 9, 0), geometry: geo) == nycDate(2026, 10, 6, 10, 30))
    }

    @Test func seriesShiftBackwardsOverMidnight() {
        let shift = SeriesShift.between(old: nycDate(2026, 11, 3, 0, 30), new: nycDate(2026, 11, 2, 23, 30), geometry: geo)
        #expect(shift == SeriesShift(days: -1, minutes: 1380))
        #expect(shift.apply(to: nycDate(2026, 11, 3, 0, 30), geometry: geo) == nycDate(2026, 11, 2, 23, 30))
    }
}
