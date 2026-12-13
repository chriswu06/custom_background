import SwiftUI
import UnderlayCore

struct AllDayRowView: View {
    let store: CalendarStore
    let events: [CalendarEvent]
    let days: [Date]
    let dayWidth: CGFloat
    let geometry: WeekGeometry
    let isInteractive: Bool
    let onEdit: (CalendarEvent) -> Void
    let onDrop: (CalendarEvent, Date, Date) -> Void

    @State private var openBlock: String?
    /// The dragged bar's event at the days it would land on; nil when nothing is being dragged.
    @GestureState private var ghost: CalendarEvent?

    private static let rowSpace = "all-day"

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
                    bar(event, segment: segment, rowsHeight: CGFloat(rows) * rowHeight)
                }
            }
            if let ghost, let row = segments.first(where: { $0.eventID == ghost.id })?.row {
                ghostBar(ghost, row: row)
            }
        }
        .frame(maxWidth: .infinity, minHeight: CGFloat(rows) * rowHeight, alignment: .topLeading)
        .coordinateSpace(.named(Self.rowSpace))
        .onChange(of: isInteractive) { openBlock = nil }
        .padding(.bottom, 4)
    }

    private func frame(firstDay: Int, lastDay: Int, row: Int) -> CGRect {
        CGRect(x: WeekMetrics.gutterWidth + CGFloat(firstDay) * dayWidth,
               y: CGFloat(row) * WeekMetrics.allDayRowHeight,
               width: max(0, CGFloat(lastDay - firstDay + 1) * dayWidth - 2),
               height: WeekMetrics.allDayRowHeight - 2)
    }

    private func bar(_ event: CalendarEvent, segment: AllDaySegment, rowsHeight: CGFloat) -> some View {
        let frame = frame(firstDay: segment.firstDay, lastDay: segment.lastDay, row: segment.row)
        return EventBlockView(event: event, store: store, style: .allDay)
            .frame(width: frame.width, height: frame.height)
            .opacity(ghost?.id == event.id ? 0.4 : 1)
            .gesture(pointerGesture(event, rowsHeight: rowsHeight))
            .detailPopover(id: event.id, openBlock: $openBlock, event: event, store: store, onEdit: onEdit)
            .offset(x: frame.minX, y: frame.minY)
    }

    /// Drawn in the bar's own row, over whatever is there, so the row does not change height mid-drag.
    @ViewBuilder private func ghostBar(_ ghost: CalendarEvent, row: Int) -> some View {
        if let segment = layoutAllDay([ghost], weekStart: store.weekStart, geometry: geometry).first {
            let frame = frame(firstDay: segment.firstDay, lastDay: segment.lastDay, row: row)
            EventBlockView(event: ghost, store: store, style: .allDay, isGhost: true)
                .frame(width: frame.width, height: frame.height)
                .shadow(radius: 3)
                .offset(x: frame.minX, y: frame.minY)
                .allowsHitTesting(false)
        }
    }

    private func pointerGesture(_ event: CalendarEvent, rowsHeight: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .named(Self.rowSpace))
            .updating($ghost) { value, ghost, _ in ghost = dropped(event, value, rowsHeight: rowsHeight) }
            .onEnded { value in
                if DragMath.isClick(value.translation) {
                    openBlock = event.id
                } else if let moved = dropped(event, value, rowsHeight: rowsHeight) {
                    onDrop(event, moved.start.resolvedDate(in: geometry.calendar),
                           moved.end.resolvedDate(in: geometry.calendar))
                }
            }
    }

    /// The event where this drag would put it; nil for a click, for an event the user can't edit,
    /// and while the pointer is below the row, in the timed grid.
    private func dropped(_ event: CalendarEvent, _ value: DragGesture.Value, rowsHeight: CGFloat) -> CalendarEvent? {
        guard !DragMath.isClick(value.translation), store.canEdit(event),
              value.location.y <= rowsHeight + 4 else { return nil }
        let moved = DragMath.droppedAllDay(
            start: event.start.resolvedDate(in: geometry.calendar),
            endExclusive: event.end.resolvedDate(in: geometry.calendar),
            dx: value.translation.width, columnWidth: dayWidth, weekStart: store.weekStart, geometry: geometry)
        var ghost = event
        ghost.start = .allDay(moved.start, calendar: geometry.calendar)
        ghost.end = .allDay(moved.endExclusive, calendar: geometry.calendar)
        return ghost
    }
}
