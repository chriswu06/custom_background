import SwiftUI
import UnderlayCore

struct AllDayRowView: View {
    let store: CalendarStore
    let events: [CalendarEvent]
    let days: [Date]
    let dayWidth: CGFloat
    let geometry: WeekGeometry
    let onEdit: (CalendarEvent) -> Void

    var body: some View {
        let segments = layoutAllDay(events, weekStart: store.weekStart, geometry: geometry)
        let byID = Dictionary(events.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let rows = max(1, (segments.map(\.row).max() ?? -1) + 1)
        let rowHeight = WeekMetrics.allDayRowHeight
        ZStack(alignment: .topLeading) {
            Text("all-day")
                .font(.caption2).foregroundStyle(.secondary)
                .frame(width: WeekMetrics.gutterWidth - 6, alignment: .trailing)
            ForEach(segments, id: \.eventID) { segment in
                if let event = byID[segment.eventID] {
                    bar(event, segment: segment)
                }
            }
        }
        .frame(maxWidth: .infinity, minHeight: CGFloat(rows) * rowHeight, alignment: .topLeading)
        .padding(.bottom, 4)
    }

    private func bar(_ event: CalendarEvent, segment: AllDaySegment) -> some View {
        let width = CGFloat(segment.lastDay - segment.firstDay + 1) * dayWidth - 2
        let x = WeekMetrics.gutterWidth + CGFloat(segment.firstDay) * dayWidth
        let y = CGFloat(segment.row) * WeekMetrics.allDayRowHeight
        let frame = CGRect(x: x, y: y, width: width, height: WeekMetrics.allDayRowHeight - 2)
        return EventBlockView(event: event, store: store, style: .allDay)
            .frame(width: frame.width, height: frame.height)
            .opensDetail(of: event, store: store, onEdit: onEdit)
            .offset(x: frame.minX, y: frame.minY)
    }
}
