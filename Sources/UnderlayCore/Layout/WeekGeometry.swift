import Foundation

public struct WeekGeometry: Sendable {
    public let calendar: Calendar

    public init(calendar: Calendar) {
        self.calendar = calendar
    }

    /// Start of the day on `calendar.firstWeekday` that contains `date`.
    public func weekStart(containing date: Date) -> Date {
        let day = calendar.startOfDay(for: date)
        let weekday = calendar.component(.weekday, from: day)
        let back = (weekday - calendar.firstWeekday + 7) % 7
        return calendar.date(byAdding: .day, value: -back, to: day) ?? day
    }

    /// Seven start-of-day dates, built with calendar arithmetic so DST weeks stay correct.
    public func days(from weekStart: Date) -> [Date] {
        (0..<7).map { calendar.date(byAdding: .day, value: $0, to: weekStart) ?? weekStart }
    }

    /// From `weekStart` through the start of the eighth day.
    public func interval(from weekStart: Date) -> DateInterval {
        let end = calendar.date(byAdding: .day, value: 7, to: weekStart) ?? weekStart
        return DateInterval(start: weekStart, end: end)
    }

    /// Wall-clock minutes since midnight in `calendar`'s time zone.
    public func minutesFromMidnight(_ date: Date) -> Int {
        let c = calendar.dateComponents([.hour, .minute], from: date)
        return (c.hour ?? 0) * 60 + (c.minute ?? 0)
    }


    /// The hour of the empty slot at `y` points below midnight in a day column, as wall-clock time.
    public func slotStart(weekStart: Date, dayIndex: Int, y: Double, hourHeight: Double) -> Date {
        let day = days(from: weekStart)[min(max(dayIndex, 0), 6)]
        let hour = min(max(Int((y / hourHeight).rounded(.down)), 0), 23)
        return calendar.date(bySettingHour: hour, minute: 0, second: 0, of: day) ?? day
    }
}
