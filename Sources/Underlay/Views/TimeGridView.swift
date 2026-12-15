import SwiftUI
import UnderlayCore

struct TimeGridView: View {
    let store: CalendarStore
    let events: [CalendarEvent]
    let days: [Date]
    let dayWidth: CGFloat
    let geometry: WeekGeometry
    let isInteractive: Bool
    let onEdit: (CalendarEvent) -> Void
    let onNewEvent: (Date) -> Void
    let onDrop: (CalendarEvent, Date, Date) -> Void

    @State private var openBlock: String?
    /// The dragged event at the time it would land on; nil when nothing is being dragged.
    @GestureState private var ghost: CalendarEvent?

    /// Drags are measured in the event layer, so they hold when the grid scrolls.
    private static let layerSpace = "events"
    nonisolated static let viewportSpace = "grid"
    private let hourHeight = WeekMetrics.hourHeight
    private let gutter = WeekMetrics.gutterWidth
    private let lineInset = WeekMetrics.hourLineInset

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.vertical, showsIndicators: false) { grid }
                .coordinateSpace(.named(Self.viewportSpace))
                .onAppear { proxy.scrollTo("hour-\(WeekMetrics.initialHour)", anchor: .top) }
        }
        .onChange(of: isInteractive) { openBlock = nil }
    }

    private var grid: some View {
        VStack(spacing: 0) {
            ForEach(0..<24, id: \.self) { hour in
                HStack(alignment: .top, spacing: 0) {
                    Text(hourLabel(hour))
                        .font(.caption2.weight(.semibold)).monospacedDigit().foregroundStyle(.secondary)
                        .frame(width: gutter - 6, alignment: .trailing)
                        .offset(y: hour == 0 ? 0 : -6)
                    Rectangle().fill(.primary.opacity(0.16)).frame(height: 1)
                        .padding(.leading, 6)
                }
                .padding(.top, lineInset)
                .frame(height: hourHeight, alignment: .top)
                .id("hour-\(hour)")
            }
        }
        .padding(.bottom, lineInset)
        .overlay(alignment: .topLeading) {
            GeometryReader { layer in eventLayer(layer) }.padding(.vertical, lineInset)
        }
        .overlay(alignment: .topLeading) { nowLine.padding(.top, lineInset) }
    }

    private func hourLabel(_ hour: Int) -> String {
        guard hour > 0 else { return "" }
        // A fixed January day, so no label is skipped or repeated when today is a DST change.
        let winterDay = Date(timeIntervalSinceReferenceDate: 0)
        let date = geometry.calendar.date(bySettingHour: hour, minute: 0, second: 0, of: winterDay) ?? winterDay
        return date.formatted(geometry.dateStyle.hour())
    }

    private func eventLayer(_ layer: GeometryProxy) -> some View {
        let segments = layoutTimed(events, weekStart: store.weekStart, geometry: geometry)
        let byID = Dictionary(events.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        return ZStack(alignment: .topLeading) {
            Color.clear.contentShape(Rectangle())
                .onTapGesture(coordinateSpace: .local) { location in openSlot(at: location) }
            // Keyed by event and day, so an open popover stays with its event across refreshes.
            ForEach(segments, id: \.blockID) { segment in
                if let event = byID[segment.eventID] {
                    block(event, segment, layer)
                }
            }
            if let ghost { ghostBlocks(ghost) }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .coordinateSpace(.named(Self.layerSpace))
    }

    private func openSlot(at location: CGPoint) {
        // A click that closes an open popover only closes it.
        guard location.x >= gutter, dayWidth > 0, !PopoverClosing.wasJustNow else { return }
        onNewEvent(geometry.slotStart(weekStart: store.weekStart, dayIndex: Int((location.x - gutter) / dayWidth),
                                      y: location.y, hourHeight: hourHeight))
    }

    private func frame(of segment: TimedSegment) -> CGRect {
        let startMinutes = CGFloat(geometry.minutesFromMidnight(segment.start))
        // A segment that runs to midnight has end minutes 0, so measure it from its own length.
        let minutes = CGFloat(segment.end.timeIntervalSince(segment.start) / 60)
        let columnWidth = dayWidth / CGFloat(segment.columnCount)
        return CGRect(
            x: gutter + CGFloat(segment.dayIndex) * dayWidth + CGFloat(segment.column) * columnWidth,
            y: startMinutes / 60 * hourHeight,
            width: max(0, columnWidth - 2),
            height: max(18, minutes / 60 * hourHeight - 1))
    }

    private func block(_ event: CalendarEvent, _ segment: TimedSegment, _ layer: GeometryProxy) -> some View {
        let frame = frame(of: segment)
        return EventBlockView(event: event, store: store, style: .timed(height: frame.height))
            .frame(width: frame.width, height: frame.height)
            .opacity(ghost?.id == event.id ? 0.4 : 1)
            .gesture(pointerGesture(event, segment, frame, layer))
            .detailPopover(id: segment.blockID, openBlock: $openBlock, event: event, store: store, onEdit: onEdit)
            .offset(x: frame.minX, y: frame.minY)
    }

    private func ghostBlocks(_ ghost: CalendarEvent) -> some View {
        ForEach(layoutTimed([ghost], weekStart: store.weekStart, geometry: geometry), id: \.blockID) { segment in
            let frame = frame(of: segment)
            EventBlockView(event: ghost, store: store, style: .timed(height: frame.height), isGhost: true)
                .frame(width: frame.width, height: frame.height)
                .shadow(radius: 3)
                .offset(x: frame.minX, y: frame.minY)
        }
        .allowsHitTesting(false)
    }

    /// One gesture for click, move and resize, told apart by distance and by where it starts.
    private func pointerGesture(_ event: CalendarEvent, _ segment: TimedSegment, _ frame: CGRect,
                                _ layer: GeometryProxy) -> some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .named(Self.layerSpace))
            .updating($ghost) { value, ghost, _ in
                ghost = dropped(event, segment, frame, value, layer)
            }
            .onEnded { value in
                if DragMath.isClick(value.translation) {
                    openBlock = segment.blockID
                } else if let moved = dropped(event, segment, frame, value, layer) {
                    onDrop(event, moved.start.resolvedDate(in: geometry.calendar),
                           moved.end.resolvedDate(in: geometry.calendar))
                }
            }
    }

    /// The event where this drag would put it; nil for a click, for an event the user can't edit,
    /// and while the pointer is above the grid, in the all-day row.
    private func dropped(_ event: CalendarEvent, _ segment: TimedSegment, _ frame: CGRect,
                         _ value: DragGesture.Value, _ layer: GeometryProxy) -> CalendarEvent? {
        let viewportTop = -layer.frame(in: .named(Self.viewportSpace)).minY
        guard !DragMath.isClick(value.translation), store.canEdit(event),
              value.location.y >= viewportTop else { return nil }
        let start = event.start.resolvedDate(in: geometry.calendar)
        let end = event.end.resolvedDate(in: geometry.calendar)
        var moved = (start: start, end: end)
        // The bottom edge of an event that runs past midnight is in its last segment.
        if !segment.continuesAfter, value.startLocation.y >= frame.maxY - DragMath.resizeZone {
            moved.end = DragMath.droppedEnd(start: start, end: end, dy: value.translation.height,
                                            hourHeight: hourHeight, geometry: geometry)
        } else {
            moved = DragMath.droppedTimed(start: start, end: end, translation: value.translation,
                                          columnWidth: dayWidth, hourHeight: hourHeight,
                                          weekStart: store.weekStart, geometry: geometry)
        }
        var ghost = event
        ghost.start = .timed(moved.start, timeZone: geometry.calendar.timeZone)
        ghost.end = .timed(moved.end, timeZone: geometry.calendar.timeZone)
        return ghost
    }

    /// Redraws once a minute, and only draws in today's column.
    private var nowLine: some View {
        TimelineView(.periodic(from: .now, by: 60)) { context in
            let now = context.date
            if let index = days.firstIndex(where: { geometry.calendar.isDate($0, inSameDayAs: now) }) {
                let y = CGFloat(geometry.minutesFromMidnight(now)) / 60 * hourHeight
                ZStack(alignment: .topLeading) {
                    Capsule().fill(Color.today).frame(width: dayWidth, height: 2)
                        .shadow(color: Color.today.opacity(0.6), radius: 3)
                        .offset(x: gutter + CGFloat(index) * dayWidth, y: y - 0.5)
                    Circle().fill(Color.today).frame(width: 10, height: 10).overlay(Circle().strokeBorder(.white, lineWidth: 2))
                        .offset(x: gutter + CGFloat(index) * dayWidth - 5, y: y - 4.5)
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
