import Foundation

/// Decides which events to announce, and remembers which were.
struct CalendarReminders {
    /// How long after an event's start its reminder still helps, for a Mac that was asleep.
    static let grace: TimeInterval = 300

    private let startedAt: Date
    private var announced: Set<Key> = []

    /// With the start, so that a moved event is announced again. Without the calendar: an event can be in several.
    private struct Key: Hashable {
        let id: String
        let start: Date
    }

    init(startedAt: Date) { self.startedAt = startedAt }

    /// The reminders to give now. Each comes once.
    mutating func due(_ events: [CalendarEvent], lead: TimeInterval, now: Date, geometry: WeekGeometry) -> [Notice] {
        announced = announced.filter { $0.start > now.addingTimeInterval(-86400) }
        return open(events, now: now, geometry: geometry).filter { $0.key.start.addingTimeInterval(-lead) <= now }.compactMap { key, event in
            guard announced.insert(key).inserted else { return nil }
            return Notice(id: "event/\(event.id)", kind: .calendar, title: event.displayTitle,
                          body: Self.text(event, geometry: geometry), date: now, target: .day(key.start))
        }
    }

    /// When the next reminder is due.
    func next(_ events: [CalendarEvent], lead: TimeInterval, now: Date, geometry: WeekGeometry) -> Date? {
        open(events, now: now, geometry: geometry).map { $0.key.start.addingTimeInterval(-lead) }.filter { $0 > now }.min()
    }

    private func open(_ events: [CalendarEvent], now: Date, geometry: WeekGeometry) -> [(key: Key, event: CalendarEvent)] {
        events.compactMap { event in
            let key = Key(id: event.id, start: event.start.resolvedDate(in: geometry.calendar))
            guard !event.isAllDay, !event.isCancelled, event.myResponse != .declined, !event.id.hasPrefix(CalendarStore.placeholderPrefix),
                  key.start >= startedAt, now <= key.start.addingTimeInterval(Self.grace), !announced.contains(key) else { return nil }
            return (key, event)
        }
    }

    private static func text(_ event: CalendarEvent, geometry: WeekGeometry) -> String {
        let calendar = geometry.calendar
        let start = event.start.resolvedDate(in: calendar)
        let end = max(start, event.end.resolvedDate(in: calendar))
        let time = end > start && calendar.isDate(start, inSameDayAs: end)
            ? (start..<end).formatted(geometry.intervalStyle.hour().minute())
            : "Starts at " + start.formatted(geometry.dateStyle.hour().minute())
        let place = event.location?.split(whereSeparator: \.isNewline).first.map { String($0.prefix(100)) }
        return [time, place].compactMap(\.self).joined(separator: " · ")
    }

    /// The open ones of a day's tasks as one notice; nil if there are none.
    static func tasks(_ tasks: [GoogleTask], now: Date, geometry: WeekGeometry) -> Notice? {
        let titles = tasks.filter { !$0.isCompleted }.map(\.displayTitle)
        guard let first = titles.first else { return nil }
        let rest = titles.count - 3
        let names = rest > 0 ? "\(titles.prefix(3).joined(separator: ", ")) and \(rest) more"
            : "\(titles.dropLast().joined(separator: ", ")) and \(titles[titles.count - 1])"
        return Notice(id: "tasks", kind: .calendar, title: titles.count == 1 ? first : "\(titles.count) tasks due today",
                      body: titles.count == 1 ? "Task due today" : names, date: now, target: .day(now))
    }
}
