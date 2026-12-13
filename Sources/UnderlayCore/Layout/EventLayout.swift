import Foundation

public struct TimedSegment: Equatable, Sendable {
    public let eventID: String
    public let dayIndex: Int
    /// Clipped to the day.
    public let start: Date
    public let end: Date
    public let column: Int
    public let columnCount: Int
    public let continuesBefore: Bool
    public let continuesAfter: Bool

    public init(eventID: String, dayIndex: Int, start: Date, end: Date, column: Int,
                columnCount: Int, continuesBefore: Bool, continuesAfter: Bool) {
        self.eventID = eventID
        self.dayIndex = dayIndex
        self.start = start
        self.end = end
        self.column = column
        self.columnCount = columnCount
        self.continuesBefore = continuesBefore
        self.continuesAfter = continuesAfter
    }
}

public struct AllDaySegment: Equatable, Sendable {
    public let eventID: String
    public let firstDay: Int
    public let lastDay: Int
    public let row: Int

    public init(eventID: String, firstDay: Int, lastDay: Int, row: Int) {
        self.eventID = eventID
        self.firstDay = firstDay
        self.lastDay = lastDay
        self.row = row
    }
}

public func layoutTimed(_ events: [CalendarEvent], weekStart: Date, geometry: WeekGeometry) -> [TimedSegment] {
    let cal = geometry.calendar
    let days = geometry.days(from: weekStart)
    let weekEnd = geometry.interval(from: weekStart).end

    struct Piece {
        let id: String
        let start: Date
        let end: Date
        let before: Bool
        let after: Bool
    }
    var perDay = [[Piece]](repeating: [], count: 7)

    for event in events where !event.isAllDay && !event.isCancelled {
        let evStart = event.start.resolvedDate(in: cal)
        let evEnd = event.end.resolvedDate(in: cal)
        guard evEnd > evStart, evEnd > weekStart, evStart < weekEnd else { continue }
        for (i, dayStart) in days.enumerated() {
            let nextDay = i + 1 < 7 ? days[i + 1] : weekEnd
            let s = max(evStart, dayStart)
            let e = min(evEnd, nextDay)
            guard e > s else { continue }
            perDay[i].append(Piece(id: event.id, start: s, end: e, before: evStart < dayStart, after: evEnd > nextDay))
        }
    }

    var result: [TimedSegment] = []
    for (dayIndex, pieces) in perDay.enumerated() {
        let sorted = pieces.sorted {
            if $0.start != $1.start { return $0.start < $1.start }
            return $0.end.timeIntervalSince($0.start) > $1.end.timeIntervalSince($1.start)
        }
        var clusters: [[Piece]] = []
        var clusterEnd = Date.distantPast
        for p in sorted {
            if !clusters.isEmpty, p.start < clusterEnd {
                clusters[clusters.count - 1].append(p)
                clusterEnd = max(clusterEnd, p.end)
            } else {
                clusters.append([p])
                clusterEnd = p.end
            }
        }
        for cluster in clusters {
            var columnEnds: [Date] = []
            var assigned: [(Piece, Int)] = []
            for p in cluster {
                if let c = columnEnds.firstIndex(where: { $0 <= p.start }) {
                    columnEnds[c] = p.end
                    assigned.append((p, c))
                } else {
                    columnEnds.append(p.end)
                    assigned.append((p, columnEnds.count - 1))
                }
            }
            for (p, c) in assigned {
                result.append(TimedSegment(eventID: p.id, dayIndex: dayIndex, start: p.start, end: p.end,
                                           column: c, columnCount: columnEnds.count,
                                           continuesBefore: p.before, continuesAfter: p.after))
            }
        }
    }
    return result
}

/// Places one-day entries in the first free row below that day's all-day events, in the given order.
/// Entries outside the week are left out.
public func layoutTasks(_ entries: [(id: String, day: Date)], below events: [AllDaySegment], weekStart: Date,
                        geometry: WeekGeometry) -> [AllDaySegment] {
    var nextRow = (0..<7).map { day in
        (events.filter { $0.firstDay <= day && day <= $0.lastDay }.map(\.row).max() ?? -1) + 1
    }
    return entries.compactMap { entry in
        guard let day = geometry.calendar.dateComponents([.day], from: weekStart, to: entry.day).day,
              entry.day >= weekStart, day < 7 else { return nil }
        defer { nextRow[day] += 1 }
        return AllDaySegment(eventID: entry.id, firstDay: day, lastDay: day, row: nextRow[day])
    }
}

public func layoutAllDay(_ events: [CalendarEvent], weekStart: Date, geometry: WeekGeometry) -> [AllDaySegment] {
    let cal = geometry.calendar
    struct Span { let id: String; let first: Int; let last: Int }
    var spans: [Span] = []
    for event in events where event.isAllDay && !event.isCancelled {
        let start = event.start.resolvedDate(in: cal)
        let end = event.end.resolvedDate(in: cal)
        // Day offsets from the week start; the end offset is exclusive, and an end at or before
        // the start is treated as a single day.
        let firstOffset = cal.dateComponents([.day], from: weekStart, to: start).day ?? 0
        var endOffset = cal.dateComponents([.day], from: weekStart, to: end).day ?? firstOffset + 1
        if endOffset <= firstOffset { endOffset = firstOffset + 1 }
        let first = max(firstOffset, 0)
        let last = min(endOffset - 1, 6)
        guard first <= last else { continue }
        spans.append(Span(id: event.id, first: first, last: last))
    }
    spans.sort {
        if $0.first != $1.first { return $0.first < $1.first }
        return ($0.last - $0.first) > ($1.last - $1.first)
    }

    var rows: [[Span]] = []
    var result: [AllDaySegment] = []
    for s in spans {
        let r = rows.firstIndex { row in !row.contains { $0.first <= s.last && s.first <= $0.last } }
            ?? { rows.append([]); return rows.count - 1 }()
        rows[r].append(s)
        result.append(AllDaySegment(eventID: s.id, firstDay: s.first, lastDay: s.last, row: r))
    }
    return result
}
