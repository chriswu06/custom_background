import Foundation
import Testing
@testable import UnderlayCore

private let calendar = Calendar.nyc

private func date(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 12) -> Date {
    calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour))!
}

/// A list with exactly these dates; the IDs are the letters a, b, c…
struct DatedList: PhotoList {
    let version = UUID()
    var ids: [String]
    var dates: [Date?]

    init(_ dates: [Date?]) {
        self.dates = dates
        ids = dates.indices.map { String(UnicodeScalar(UInt8(97 + $0))) }
    }

    var count: Int { ids.count }
    func item(at index: Int) -> PhotoItem { PhotoItem(id: ids[index], kind: .photo, date: dates[index], width: 4, height: 3) }
    func index(of id: String) -> Int? { ids.firstIndex(of: id) }
    func dates(in range: Range<Int>) -> [Date?] { Array(dates[range]) }
}

@Suite struct PhotosSectionTests {
    @Test func photosOfOneDayShareASection() async {
        let list = DatedList([date(2026, 3, 1, 0), date(2026, 3, 1, 23), date(2026, 3, 2, 0), date(2026, 5, 9)])
        let days = await [PhotoSection].days(of: list, calendar: calendar)
        #expect(days == [PhotoSection(start: 0, count: 2, date: date(2026, 3, 1, 0)), PhotoSection(start: 2, count: 1, date: date(2026, 3, 2, 0)),
                         PhotoSection(start: 3, count: 1, date: date(2026, 5, 9, 0))])
    }

    @Test func daysWithAClockChangeStayWhole() async {
        // 23 hours long in New York.
        let list = DatedList([date(2026, 3, 8, 0), date(2026, 3, 8, 23), date(2026, 3, 9, 0)])
        #expect(await [PhotoSection].days(of: list, calendar: calendar)?.map(\.count) == [2, 1])
    }

    @Test func photosWithoutADateHaveTheirOwnSection() async {
        let list = DatedList([nil, nil, date(2026, 3, 1), nil])
        let days = await [PhotoSection].days(of: list, calendar: calendar)
        #expect(days?.map(\.count) == [2, 1, 1])
        #expect(days?.map { $0.date == nil } == [true, false, true])
    }

    @Test func daysOfOneMonthAreJoined() async {
        let list = DatedList([nil, date(2025, 3, 1), date(2026, 3, 1), date(2026, 3, 30), date(2026, 4, 1)])
        let months = await [PhotoSection].days(of: list, calendar: calendar)?.months(calendar: calendar)
        #expect(months?.map(\.count) == [1, 1, 2, 1])
        #expect(months?.map(\.start) == [0, 1, 2, 4])
        #expect(months?[2].date == date(2026, 3, 1, 0))
    }

    @Test func anEmptyAlbumHasNoSections() async {
        #expect(await [PhotoSection].days(of: DatedList([]), calendar: calendar) == [])
    }

    @Test func aCancelledReadingGivesNothing() async {
        let task = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return await [PhotoSection].days(of: DemoPhotoList(numbers: Array(0..<5000), newest: date(2026, 1, 1)), calendar: calendar)
        }
        #expect(await task.value == nil)
    }
}

private extension PhotoGridLayout {
    /// A plain number: `#expect` finds a `CGFloat` and an equal `Double` different.
    func top(_ index: Int) -> Double { Double(frame(of: index).minY) }
}

@Suite struct PhotosGridLayoutTests {
    /// Three columns of 100: 10 items, 1 item, 4 items.
    let layout = PhotoGridLayout(sections: [.init(start: 0, count: 10, date: nil), .init(start: 10, count: 1, date: nil), .init(start: 11, count: 4, date: nil)],
                                 width: 304, size: 90)

    @Test func theSquaresFillTheRow() {
        #expect(layout.columns == 3)
        #expect(layout.side == 100)
        #expect(layout.frame(of: 2) == CGRect(x: 204, y: 34, width: 100, height: 100))
        #expect(layout.frame(of: 3) == CGRect(x: 0, y: 136, width: 100, height: 100))
    }

    @Test func aSectionStartsBelowTheOneBefore() {
        #expect(layout.titleFrame(ofSection: 1) == CGRect(x: 0, y: 34 + 4 * 102, width: 304, height: 34))
        #expect(layout.top(10) == 34 + 4 * 102 + 34)
        #expect(layout.height == 3 * 34 + 7 * 102)
    }

    @Test func theMarginIsLeftFree() {
        let layout = PhotoGridLayout(sections: [.init(start: 0, count: 3, date: nil)], width: 328, size: 90, margin: 12)
        #expect(layout.frame(of: 0).minX == 12)
        #expect(layout.frame(of: 2).maxX == 316)
    }

    @Test func aNarrowGridHasOneColumn() {
        let layout = PhotoGridLayout(sections: [.init(start: 0, count: 3, date: nil)], width: 50, size: 90)
        #expect(layout.columns == 1)
        #expect(layout.side == 50)
    }

    @Test func visibleItemsAreTheOnesInView() {
        for top in stride(from: -40.0, to: layout.height + 60, by: 7) {
            for height in [1.0, 60, 300] {
                let bottom = top + height
                let expected = (0..<15).filter { layout.frame(of: $0).maxY + PhotoGridLayout.spacing > top && layout.frame(of: $0).minY < bottom }
                #expect(Array(layout.items(from: top, to: bottom)) == expected, "\(top) to \(bottom)")
                let titles = (0..<3).filter { layout.titleFrame(ofSection: $0).minY < bottom && (($0 < 2 ? layout.titleFrame(ofSection: $0 + 1).minY : layout.height) > top) }
                #expect(Array(layout.sections(from: top, to: bottom)) == (bottom > 0 ? titles : []), "\(top) to \(bottom)")
            }
        }
    }

    @Test func anEmptyGridShowsNothing() {
        let layout = PhotoGridLayout(sections: [], width: 300, size: 90)
        #expect(layout.items(from: 0, to: 500).isEmpty)
        #expect(layout.count == 0)
    }

    @Test(arguments: [(4, -1, 1), (4, 1, 7), (8, 1, 9), (9, 1, 10), (10, -1, 9), (10, 1, 11), (12, -1, 10), (13, 1, 14), (1, -1, 1), (14, 1, 14), (13, -2, 9), (2, 5, 13)])
    func rowsAreStepsOfTheArrowKeys(from: Int, rows: Int, to: Int) {
        #expect(layout.item(from, movedByRows: rows) == to)
    }

    @Test func aHugeLibraryIsCheap() async {
        let list = DemoPhotoList(numbers: Array(0..<100_000), newest: Date())
        let days = await [PhotoSection].days(of: list, calendar: calendar)!
        let layout = PhotoGridLayout(sections: days, width: 1200, size: 120)
        #expect(layout.count == 100_000)
        let end = layout.items(from: layout.height - 800, to: layout.height)
        #expect(end.upperBound == 100_000)
        #expect(end.count < 100)
        #expect(layout.frame(of: 99_999).maxY <= layout.height)
    }
}

@Suite struct PhotosAnchorTests {
    private let before = DatedList((1...20).map { date(2026, 1, $0) })

    private func layout(_ list: DatedList, size: Double = 90) async -> PhotoGridLayout {
        PhotoGridLayout(sections: await [PhotoSection].days(of: list, calendar: calendar)!, width: 304, size: size)
    }

    @Test func whatIsInViewStaysThereWhenOlderPhotosArrive() async {
        let old = await layout(before), top = old.top(8) - 20
        let anchor = PhotoGridAnchor(layout: old, list: before, top: top, visibleHeight: 300)
        var after = before
        after.ids.insert(contentsOf: ["x", "y"], at: 0)
        after.dates.insert(contentsOf: [date(2025, 1, 1), date(2025, 1, 2)], at: 0)
        let new = await layout(after)
        #expect(anchor.top(in: new, list: after, visibleHeight: 300) == new.top(10) - 20)
    }

    @Test func theNextOneCountsWhenTheFirstWasDeleted() async {
        let old = await layout(before), top = old.top(8)
        let anchor = PhotoGridAnchor(layout: old, list: before, top: top, visibleHeight: 300)
        var after = before
        after.ids.remove(at: 8)
        after.dates.remove(at: 8)
        let new = await layout(after)
        #expect(anchor.top(in: new, list: after, visibleHeight: 300) == new.top(8) - (old.top(9) - top))
    }

    @Test func theEndStaysTheEnd() async {
        let old = await layout(before)
        let anchor = PhotoGridAnchor(layout: old, list: before, top: old.height - 300, visibleHeight: 300)
        var after = before
        after.ids.append("z")
        after.dates.append(date(2026, 2, 1))
        let new = await layout(after)
        #expect(anchor.top(in: new, list: after, visibleHeight: 300) == new.height - 300)
    }

    @Test func neverBeyondTheEnd() async {
        let old = await layout(before)
        let anchor = PhotoGridAnchor(layout: old, list: before, top: 500, visibleHeight: 300)
        let after = DatedList([date(2026, 1, 1)])
        #expect(anchor.top(in: await layout(after), list: after, visibleHeight: 300) == 0)
    }

    @Test func anotherSizeKeepsThePhotoInView() async {
        let old = await layout(before), top = old.top(8)
        let anchor = PhotoGridAnchor(layout: old, list: before, top: top, visibleHeight: 300)
        let new = await layout(before, size: 200)
        #expect(anchor.top(in: new, list: before, visibleHeight: 300) == new.top(8))
    }
}
