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
    let onEditTask: (GoogleTask) -> Void

    @State private var openBlock: String?
    /// The dragged bar's event at the days it would land on; nil when nothing is being dragged.
    @GestureState private var ghost: CalendarEvent?
    /// The dragged task at the day it would land on.
    @GestureState private var taskGhost: GoogleTask?

    private static let rowSpace = "all-day"
    private static let pendingID = "pending"

    var body: some View {
        let eventSegments = layoutAllDay(events, weekStart: store.weekStart, geometry: geometry)
        let tasks = store.tasks?.visibleTasks ?? []
        let pending = store.tasks?.pendingTasks ?? []
        let taskSegments = layoutTasks(taskEntries(tasks, hasPending: !pending.isEmpty), below: eventSegments,
                                       weekStart: store.weekStart, geometry: geometry)
        let byID = Dictionary(events.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let taskByID = Dictionary(tasks.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let rows = max(1, ((eventSegments + taskSegments).map(\.row).max() ?? -1) + 1)
        let rowsHeight = CGFloat(rows) * WeekMetrics.allDayRowHeight
        ScrollView(.vertical) {
            ZStack(alignment: .topLeading) {
                Text("all-day")
                    .font(.caption2).foregroundStyle(.secondary)
                    .frame(width: WeekMetrics.gutterWidth - 6, alignment: .trailing)
                ForEach(eventSegments, id: \.eventID) { segment in
                    if let event = byID[segment.eventID] {
                        bar(event, segment: segment, rowsHeight: rowsHeight)
                    }
                }
                ForEach(taskSegments, id: \.eventID) { segment in
                    if let task = taskByID[segment.eventID] {
                        chip(task, segment: segment, rowsHeight: rowsHeight)
                    } else if segment.eventID == Self.pendingID {
                        pendingChip(count: pending.count, segment: segment)
                    }
                }
                if let ghost, let row = eventSegments.first(where: { $0.eventID == ghost.id })?.row {
                    ghostBar(ghost, row: row)
                }
                if let taskGhost, let row = taskSegments.first(where: { $0.eventID == taskGhost.id })?.row {
                    ghostChip(taskGhost, row: row)
                }
            }
            .frame(maxWidth: .infinity, minHeight: rowsHeight, alignment: .topLeading)
            .coordinateSpace(.named(Self.rowSpace))
        }
        .scrollDisabled(rows <= WeekMetrics.maxAllDayRows)
        .frame(height: CGFloat(min(rows, WeekMetrics.maxAllDayRows)) * WeekMetrics.allDayRowHeight)
        .onChange(of: isInteractive) { openBlock = nil }
        .padding(.bottom, 4)
    }

    private func taskEntries(_ tasks: [GoogleTask], hasPending: Bool) -> [(id: String, day: Date)] {
        (hasPending ? [(Self.pendingID, geometry.calendar.startOfDay(for: Date()))] : [])
            + tasks.compactMap { task in task.day(in: geometry.calendar).map { (task.id, $0) } }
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

    // MARK: Tasks

    @ViewBuilder private func chip(_ task: GoogleTask, segment: AllDaySegment, rowsHeight: CGFloat) -> some View {
        if let tasks = store.tasks {
            let frame = frame(firstDay: segment.firstDay, lastDay: segment.lastDay, row: segment.row)
            TaskChipView(task: task)
                .frame(width: frame.width, height: frame.height)
                .opacity(taskGhost?.id == task.id ? 0.4 : 1)
                .gesture(taskGesture(task, in: tasks, chip: frame, rowsHeight: rowsHeight))
                .blockPopover(id: task.id, openBlock: $openBlock) { close in
                    TaskDetailView(task: task, store: tasks, calendar: geometry.calendar, onEdit: onEditTask, close: close)
                }
                .accessibilityAction(named: task.isCompleted ? "Mark as not completed" : "Mark as completed") {
                    toggle(task, in: tasks)
                }
                .offset(x: frame.minX, y: frame.minY)
        }
    }

    @ViewBuilder private func pendingChip(count: Int, segment: AllDaySegment) -> some View {
        if let tasks = store.tasks {
            let frame = frame(firstDay: segment.firstDay, lastDay: segment.lastDay, row: segment.row)
            PendingChipView(count: count)
                .frame(width: frame.width, height: frame.height)
                .onTapGesture { openBlock = Self.pendingID }
                .blockPopover(id: Self.pendingID, openBlock: $openBlock) { close in
                    PendingTasksView(store: tasks, calendar: geometry.calendar, onEdit: onEditTask, close: close)
                }
                .offset(x: frame.minX, y: frame.minY)
        }
    }

    @ViewBuilder private func ghostChip(_ ghost: GoogleTask, row: Int) -> some View {
        if let day = ghost.day(in: geometry.calendar),
           let column = geometry.calendar.dateComponents([.day], from: store.weekStart, to: day).day {
            let frame = frame(firstDay: column, lastDay: column, row: row)
            TaskChipView(task: ghost)
                .frame(width: frame.width, height: frame.height)
                .shadow(radius: 3)
                .offset(x: frame.minX, y: frame.minY)
                .allowsHitTesting(false)
        }
    }

    private func taskGesture(_ task: GoogleTask, in tasks: TaskStore, chip: CGRect, rowsHeight: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .named(Self.rowSpace))
            .updating($taskGhost) { value, ghost, _ in
                guard let day = droppedDay(task, value, in: tasks, rowsHeight: rowsHeight) else { return ghost = nil }
                ghost = task.applying(TaskBody(due: TaskBody.due(day, in: geometry.calendar)))
            }
            .onEnded { value in
                if DragMath.isClick(value.translation) {
                    if value.startLocation.x - chip.minX < TaskChipView.circleWidth {
                        toggle(task, in: tasks)
                    } else {
                        openBlock = task.id
                    }
                } else if let day = droppedDay(task, value, in: tasks, rowsHeight: rowsHeight),
                          day != task.day(in: geometry.calendar) {
                    Task { await tasks.move(task, toDay: day) }
                }
            }
    }

    /// The day this drag would put the task on; nil for a click, and while the pointer is below the row.
    private func droppedDay(_ task: GoogleTask, _ value: DragGesture.Value, in tasks: TaskStore,
                            rowsHeight: CGFloat) -> Date? {
        guard !DragMath.isClick(value.translation), tasks.canEdit(task), value.location.y <= rowsHeight + 4,
              let day = task.day(in: geometry.calendar),
              let nextDay = geometry.calendar.date(byAdding: .day, value: 1, to: day) else { return nil }
        return DragMath.droppedAllDay(start: day, endExclusive: nextDay, dx: value.translation.width,
                                      columnWidth: dayWidth, weekStart: store.weekStart, geometry: geometry).start
    }

    private func toggle(_ task: GoogleTask, in tasks: TaskStore) {
        guard tasks.canEdit(task) else { return }
        Task { await tasks.setCompleted(task, !task.isCompleted) }
    }
}
