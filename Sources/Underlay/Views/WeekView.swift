import AppKit
import SwiftUI
import UnderlayCore

/// What the week view asks its host to do.
struct WeekActions {
    /// Opens the editor for an existing event (from the detail popover).
    var editEvent: (CalendarEvent) -> Void = { _ in }
    /// `nil` opens a blank editor (from the header's "+").
    var newEvent: (Date?) -> Void = { _ in }
    var editTask: (GoogleTask) -> Void = { _ in }
    var newTask: () -> Void = {}
    /// The event's new start and end; for an all-day event the end is exclusive.
    var commitDrag: (CalendarEvent, Date, Date) -> Void = { _, _, _ in }

    static var none: WeekActions { WeekActions() }
}

enum WeekMetrics {
    static let hourHeight: CGFloat = 48
    static let gutterWidth: CGFloat = 44
    static let allDayRowHeight: CGFloat = 20
    /// More rows than this scroll, so that the hours below stay usable.
    static let maxAllDayRows = 6
    static let sidePadding: CGFloat = 12
    static let initialHour = 7
    /// Space above each hour's line inside its row, so that scrolling a row to the top shows its
    /// whole label (which is centered on the line). Events and the now-line shift down to match.
    static let hourLineInset: CGFloat = 8
    /// Below this height a timed block shows its title and time on one line.
    static let twoLineBlockHeight: CGFloat = 34
}

struct WeekView: View {
    @Bindable var store: CalendarStore
    var actions: WeekActions = .none
    /// False in the click-through background: no controls, no popovers.
    var isInteractive = true

    private var geometry: WeekGeometry { store.geometry }

    var body: some View {
        let days = geometry.days(from: store.weekStart)
        let events = store.visibleEvents
        VStack(spacing: 0) {
            if let banner = store.banner {
                ErrorBannerView(message: banner) { store.dismissBanner() }
            } else if let tasks = store.tasks, let banner = tasks.banner {
                ErrorBannerView(message: banner) { tasks.dismissBanner() }
            }
            header(days: days)
            GeometryReader { proxy in
                let dayWidth = max(0, proxy.size.width - WeekMetrics.gutterWidth - WeekMetrics.sidePadding * 2) / 7
                VStack(spacing: 0) {
                    dayLabels(days: days, dayWidth: dayWidth)
                    AllDayRowView(store: store, events: events, days: days, dayWidth: dayWidth,
                                  geometry: geometry, isInteractive: isInteractive, onEdit: actions.editEvent,
                                  onDrop: actions.commitDrag, onEditTask: actions.editTask)
                    Divider().opacity(0.4)
                    TimeGridView(store: store, events: events, days: days, dayWidth: dayWidth,
                                 geometry: geometry, isInteractive: isInteractive, onEdit: actions.editEvent,
                                 onNewEvent: { actions.newEvent($0) }, onDrop: actions.commitDrag)
                }
                .padding(.horizontal, WeekMetrics.sidePadding)
            }
        }
        .foregroundStyle(.primary)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func header(days: [Date]) -> some View {
        HStack(spacing: 8) {
            Group {
                WindowDragHandle()
                    .frame(width: 28, height: 22)
                    .overlay(Image(systemName: "line.3.horizontal").foregroundStyle(.secondary).allowsHitTesting(false))
                    .help("Drag to move")
                Button { store.showPreviousWeek() } label: { Image(systemName: "chevron.left") }
                Button("Today") { store.showToday() }
                Button { store.showNextWeek() } label: { Image(systemName: "chevron.right") }
            }
            .opacity(isInteractive ? 1 : 0)
            Text(rangeText(days: days)).font(.title3.weight(.semibold)).padding(.leading, 6)
            Spacer()
            addButton
                .opacity(isInteractive ? 1 : 0)
        }
        .buttonStyle(.borderless)
        .padding(.horizontal, WeekMetrics.sidePadding)
        .padding(.vertical, 8)
    }

    @ViewBuilder private var addButton: some View {
        if store.tasks?.access == .on {
            Menu {
                Button("New Event") { actions.newEvent(nil) }
                Button("New Task") { actions.newTask() }
            } label: {
                Image(systemName: "plus")
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .help("New event or task")
        } else {
            Button { actions.newEvent(nil) } label: { Image(systemName: "plus") }.help("New event")
        }
    }

    private func rangeText(days: [Date]) -> String {
        guard let first = days.first, let last = days.last else { return "" }
        return (first..<last).formatted(geometry.intervalStyle.month(.abbreviated).day().year())
    }

    private func dayLabels(days: [Date], dayWidth: CGFloat) -> some View {
        HStack(spacing: 0) {
            Color.clear.frame(width: WeekMetrics.gutterWidth, height: 0)
            ForEach(Array(days.enumerated()), id: \.offset) { _, day in
                let isToday = geometry.calendar.isDateInToday(day)
                VStack(spacing: 2) {
                    Text(day.formatted(geometry.dateStyle.weekday(.abbreviated)).uppercased())
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(isToday ? Color.red : .secondary)
                    Text(day.formatted(geometry.dateStyle.day()))
                        .font(.title3.weight(.medium))
                        .foregroundStyle(isToday ? Color.white : .primary)
                        .frame(width: 30, height: 30)
                        .background(Circle().fill(isToday ? Color.red : .clear))
                }
                .frame(width: dayWidth)
            }
        }
        .padding(.bottom, 4)
    }
}

/// A header area that moves the borderless window when dragged.
private struct WindowDragHandle: NSViewRepresentable {
    final class HandleView: NSView {
        override func mouseDown(with event: NSEvent) { window?.performDrag(with: event) }
    }

    func makeNSView(context: Context) -> HandleView { HandleView() }
    func updateNSView(_ view: HandleView, context: Context) {}
}

extension Color {
    init(hex: String, opacity: Double = 1) {
        let rgb = hexToRGB(hex) ?? (0.26, 0.52, 0.96)
        self.init(.sRGB, red: rgb.r, green: rgb.g, blue: rgb.b, opacity: opacity)
    }
}
