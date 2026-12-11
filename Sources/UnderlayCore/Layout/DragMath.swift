import Foundation
import CoreGraphics

/// Pure pixel-to-time math for dragging and resizing events on the week grid.
public enum DragMath {
    public static let snapMinutes = 15
    public static let minimumMinutes = 15
    public static let clickSlop: CGFloat = 4
    public static let resizeZone: CGFloat = 6

    public static func isClick(_ translation: CGSize) -> Bool {
        hypot(translation.width, translation.height) < clickSlop
    }

    public static func dayOffset(dx: CGFloat, columnWidth: CGFloat) -> Int {
        guard columnWidth > 0 else { return 0 }
        return Int((dx / columnWidth).rounded())
    }

    public static func movedTimed(
        start: Date, end: Date, translation: CGSize,
        columnWidth: CGFloat, hourHeight: CGFloat, geometry: WeekGeometry
    ) -> (start: Date, end: Date) {
        let calendar = geometry.calendar
        let days = dayOffset(dx: translation.width, columnWidth: columnWidth)
        let dayShifted = calendar.date(byAdding: .day, value: days, to: start) ?? start
        let shifted = adding(seconds: seconds(forDy: translation.height, hourHeight: hourHeight),
                             to: dayShifted, calendar: calendar)
        let newStart = snapped(shifted, calendar: calendar)
        return (newStart, newStart.addingTimeInterval(end.timeIntervalSince(start)))
    }

    public static func resizedEnd(
        start: Date, end: Date, dy: CGFloat, hourHeight: CGFloat, geometry: WeekGeometry
    ) -> Date {
        let calendar = geometry.calendar
        let moved = adding(seconds: seconds(forDy: dy, hourHeight: hourHeight), to: end, calendar: calendar)
        let newEnd = snapped(moved, calendar: calendar)
        let minimum = calendar.date(byAdding: .minute, value: minimumMinutes, to: start)
            ?? start.addingTimeInterval(TimeInterval(minimumMinutes * 60))
        return max(newEnd, minimum)
    }

    public static func movedAllDay(
        start: Date, endExclusive: Date, dayOffset: Int, geometry: WeekGeometry
    ) -> (start: Date, endExclusive: Date) {
        let calendar = geometry.calendar
        return (
            calendar.date(byAdding: .day, value: dayOffset, to: start) ?? start,
            calendar.date(byAdding: .day, value: dayOffset, to: endExclusive) ?? endExclusive
        )
    }

    private static func seconds(forDy dy: CGFloat, hourHeight: CGFloat) -> Int {
        guard hourHeight > 0 else { return 0 }
        return Int((dy / hourHeight * 3600).rounded())
    }

    private static func adding(seconds: Int, to date: Date, calendar: Calendar) -> Date {
        calendar.date(byAdding: .second, value: seconds, to: date) ?? date
    }

    /// Rounds the wall-clock time of day to the nearest grid line (ties round up).
    /// The correction is applied as a small offset, so the grid follows wall-clock time
    /// on DST days and a repeated hour keeps its occurrence.
    private static func snapped(_ date: Date, calendar: Calendar) -> Date {
        let c = calendar.dateComponents([.hour, .minute, .second], from: date)
        let wall = (c.hour ?? 0) * 3600 + (c.minute ?? 0) * 60 + (c.second ?? 0)
        let step = snapMinutes * 60
        let target = ((wall + step / 2) / step) * step
        return adding(seconds: target - wall, to: date, calendar: calendar)
    }
}

/// A whole-series shift expressed as calendar days plus wall-clock minutes.
public struct SeriesShift: Equatable, Sendable {
    public var days: Int
    public var minutes: Int

    public init(days: Int, minutes: Int) {
        self.days = days
        self.minutes = minutes
    }

    public static func between(old: Date, new: Date, geometry: WeekGeometry) -> SeriesShift {
        let calendar = geometry.calendar
        let days = calendar.dateComponents(
            [.day], from: calendar.startOfDay(for: old), to: calendar.startOfDay(for: new)
        ).day ?? 0
        return SeriesShift(days: days,
                           minutes: geometry.minutesFromMidnight(new) - geometry.minutesFromMidnight(old))
    }

    public func apply(to date: Date, geometry: WeekGeometry) -> Date {
        let calendar = geometry.calendar
        let shiftedDays = calendar.date(byAdding: .day, value: days, to: date) ?? date
        return calendar.date(byAdding: .minute, value: minutes, to: shiftedDays) ?? shiftedDays
    }
}
