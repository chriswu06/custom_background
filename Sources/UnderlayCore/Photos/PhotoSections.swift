import Foundation

/// Items that follow each other and were taken on the same day, or in the same month.
public struct PhotoSection: Equatable, Sendable {
    public var start: Int
    public var count: Int
    /// The start of the day or month; nil for items without a date.
    public var date: Date?

    public init(start: Int, count: Int, date: Date?) {
        self.start = start
        self.count = count
        self.date = date
    }

    public var range: Range<Int> { start..<start + count }
}

extension [PhotoSection] {
    /// Reads every date once, but keeps only the sections. Nil if the task was cancelled.
    @concurrent
    static func days(of list: any PhotoList, calendar: Calendar) async -> [PhotoSection]? {
        var sections: [PhotoSection] = []
        var day: DateInterval?
        let count = list.count, batch = 1000
        for start in stride(from: 0, to: count, by: batch) {
            if Task.isCancelled { return nil }
            autoreleasepool {
                for (offset, date) in list.dates(in: start..<Swift.min(start + batch, count)).enumerated() {
                    if let date, let day, date >= day.start, date < day.end {
                        sections[sections.count - 1].count += 1
                    } else if date == nil, day == nil, !sections.isEmpty {
                        sections[sections.count - 1].count += 1
                    } else {
                        day = date.flatMap { calendar.dateInterval(of: .day, for: $0) }
                        sections.append(PhotoSection(start: start + offset, count: 1, date: day?.start))
                    }
                }
            }
        }
        return sections
    }

    func months(calendar: Calendar) -> [PhotoSection] {
        var months: [PhotoSection] = []
        for day in self {
            let month = day.date.flatMap { calendar.dateInterval(of: .month, for: $0)?.start }
            if let last = months.last, last.date == month {
                months[months.count - 1].count += day.count
            } else {
                months.append(PhotoSection(start: day.start, count: day.count, date: month))
            }
        }
        return months
    }
}
