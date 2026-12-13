import Foundation

/// One month as rows of seven days, in the calendar and with the first weekday the user chose.
public struct JournalMonth: Sendable {
    public struct Cell: Hashable, Sendable {
        public let day: JournalDay
        public let number: Int
    }

    public let start: Date
    /// Nil where a week has days of another month.
    public let weeks: [[Cell?]]
    public let weekdays: [String]
    private let calendar: Calendar

    public init(containing day: JournalDay, calendar: Calendar) {
        self.init(containing: day.start(in: calendar), calendar: calendar)
    }

    private init(containing date: Date, calendar: Calendar) {
        self.calendar = calendar
        let interval = calendar.dateInterval(of: .month, for: date)
        start = interval?.start ?? date
        let count = calendar.range(of: .day, in: .month, for: date)?.count ?? 30
        let blanks = (calendar.component(.weekday, from: start) - calendar.firstWeekday + 7) % 7
        var cells = [Cell?](repeating: nil, count: blanks)
        for offset in 0..<count {
            let day = calendar.date(byAdding: .day, value: offset, to: start) ?? start
            cells.append(Cell(day: JournalDay(day, in: calendar.timeZone), number: calendar.component(.day, from: day)))
        }
        cells += [Cell?](repeating: nil, count: (7 - cells.count % 7) % 7)
        weeks = stride(from: 0, to: cells.count, by: 7).map { Array(cells[$0..<$0 + 7]) }
        let names = calendar.veryShortStandaloneWeekdaySymbols
        weekdays = names.indices.map { names[($0 + calendar.firstWeekday - 1) % names.count] }
    }

    public var days: [JournalDay] { weeks.joined().compactMap { $0?.day } }

    public func adding(months: Int) -> JournalMonth {
        JournalMonth(containing: calendar.date(byAdding: .month, value: months, to: start) ?? start, calendar: calendar)
    }
}

extension CalendarEvent {
    /// A timed event's times as they concern one day: "10:00 – 11:30 AM", "Until 1:00 AM".
    public func timeLabel(on day: Date, geometry: WeekGeometry) -> String {
        let calendar = geometry.calendar
        let from = start.resolvedDate(in: calendar), to = max(from, end.resolvedDate(in: calendar))
        let dayStart = calendar.startOfDay(for: day)
        let dayEnd = calendar.date(byAdding: .day, value: 1, to: dayStart) ?? dayStart
        let time = geometry.dateStyle.hour().minute()
        switch (from < dayStart, to > dayEnd) {
        case (true, true): return "All day"
        case (true, false): return to == dayEnd ? "All day" : "Until \(to.formatted(time))"
        case (false, true): return "From \(from.formatted(time))"
        case (false, false):
            if from == to { return from.formatted(time) }
            // An interval that ends at midnight would spell out both dates.
            if to == dayEnd { return "\(from.formatted(time)) – \(to.formatted(time))" }
            return (from..<to).formatted(geometry.intervalStyle.hour().minute())
        }
    }
}
