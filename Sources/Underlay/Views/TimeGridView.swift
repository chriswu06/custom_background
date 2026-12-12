import SwiftUI
import UnderlayCore

struct TimeGridView: View {
    let store: CalendarStore
    let events: [CalendarEvent]
    let days: [Date]
    let dayWidth: CGFloat
    let geometry: WeekGeometry
    let onEdit: (CalendarEvent) -> Void
    let onNewEvent: (Date) -> Void

    private let hourHeight = WeekMetrics.hourHeight
    private let gutter = WeekMetrics.gutterWidth
    private let lineInset = WeekMetrics.hourLineInset

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.vertical, showsIndicators: false) { grid }
                .onAppear { proxy.scrollTo("hour-\(WeekMetrics.initialHour)", anchor: .top) }
        }
    }

    private var grid: some View {
        VStack(spacing: 0) {
            ForEach(0..<24, id: \.self) { hour in
                HStack(alignment: .top, spacing: 0) {
                    Text(hourLabel(hour))
                        .font(.caption2).foregroundStyle(.secondary)
                        .frame(width: gutter - 6, alignment: .trailing)
                        .offset(y: hour == 0 ? 0 : -6)
                    Rectangle().fill(.primary.opacity(0.12)).frame(height: 1)
                        .padding(.leading, 6)
                }
                .padding(.top, lineInset)
                .frame(height: hourHeight, alignment: .top)
                .id("hour-\(hour)")
            }
        }
        .padding(.bottom, lineInset)
        .overlay(alignment: .topLeading) { eventLayer.padding(.top, lineInset) }
        .overlay(alignment: .topLeading) { nowLine.padding(.top, lineInset) }
    }

    private func hourLabel(_ hour: Int) -> String {
        guard hour > 0 else { return "" }
        // A fixed January day, so no label is skipped or repeated when today is a DST change.
        let winterDay = Date(timeIntervalSinceReferenceDate: 0)
        let date = geometry.calendar.date(bySettingHour: hour, minute: 0, second: 0, of: winterDay) ?? winterDay
        return date.formatted(.dateTime.hour())
    }

    private var eventLayer: some View {
        let segments = layoutTimed(events, weekStart: store.weekStart, geometry: geometry)
        let byID = Dictionary(events.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        return ZStack(alignment: .topLeading) {
            Color.clear.contentShape(Rectangle())
                .onTapGesture(coordinateSpace: .local) { location in openSlot(at: location) }
            // Keyed by event and day, so an open popover stays with its event across refreshes.
            ForEach(segments, id: \.blockID) { segment in
                if let event = byID[segment.eventID] {
                    block(event, segment)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func openSlot(at location: CGPoint) {
        // A click that closes an open popover only closes it.
        guard location.x >= gutter, dayWidth > 0, !DetailPopover.closedJustNow else { return }
        onNewEvent(geometry.slotStart(weekStart: store.weekStart, dayIndex: Int((location.x - gutter) / dayWidth),
                                      y: location.y, hourHeight: hourHeight))
    }

    private func block(_ event: CalendarEvent, _ segment: TimedSegment) -> some View {
        let startMinutes = CGFloat(geometry.minutesFromMidnight(segment.start))
        // A segment that runs to midnight has end minutes 0, so measure it from its own length.
        let minutes = CGFloat(segment.end.timeIntervalSince(segment.start) / 60)
        let columnWidth = dayWidth / CGFloat(segment.columnCount)
        let frame = CGRect(
            x: gutter + CGFloat(segment.dayIndex) * dayWidth + CGFloat(segment.column) * columnWidth,
            y: startMinutes / 60 * hourHeight,
            width: columnWidth - 2,
            height: max(18, minutes / 60 * hourHeight - 1))
        return EventBlockView(event: event, store: store, style: .timed(height: frame.height))
            .frame(width: frame.width, height: frame.height)
            .opensDetail(of: event, store: store, onEdit: onEdit)
            .offset(x: frame.minX, y: frame.minY)
    }

    /// Redraws once a minute, and only draws in today's column.
    private var nowLine: some View {
        TimelineView(.periodic(from: .now, by: 60)) { context in
            let now = context.date
            if let index = days.firstIndex(where: { geometry.calendar.isDate($0, inSameDayAs: now) }) {
                let y = CGFloat(geometry.minutesFromMidnight(now)) / 60 * hourHeight
                ZStack(alignment: .topLeading) {
                    Rectangle().fill(Color.red).frame(width: dayWidth, height: 1)
                        .offset(x: gutter + CGFloat(index) * dayWidth, y: y)
                    Circle().fill(Color.red).frame(width: 8, height: 8)
                        .offset(x: gutter + CGFloat(index) * dayWidth - 4, y: y - 3.5)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
        }
        .allowsHitTesting(false)
    }
}

private extension TimedSegment {
    var blockID: String { "\(eventID)#\(dayIndex)" }
}
