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
    static let fourLineBlockHeight: CGFloat = 60
}

struct WeekView: View {
    @Bindable var store: CalendarStore
    var actions: WeekActions = .none
    let overlay: OverlayState
    @Environment(LeaveByModel.self) private var leaveBy: LeaveByModel?

    private var geometry: WeekGeometry { store.geometry }
    /// False in the click-through background: no controls, no popovers.
    private var isInteractive: Bool { overlay.isInteractive }

    var body: some View {
        let days = geometry.days(from: store.weekStart)
        let events = store.visibleEvents
        VStack(spacing: 0) {
            header(days: days)
            if let banner = store.banner {
                ErrorBannerView(message: banner) { store.dismissBanner() }
            } else if let tasks = store.tasks, let banner = tasks.banner {
                ErrorBannerView(message: banner) { tasks.dismissBanner() }
            }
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
        .task(id: LeaveByTrigger(events: events, start: leaveBy?.start, mode: leaveBy?.mode)) {
            while let leaveBy, !Task.isCancelled {
                await leaveBy.refresh(store.visibleEvents)
                try? await Task.sleep(for: .seconds(60))
            }
        }
    }

    /// What asks for new leave-by notes at once, rather than within a minute.
    private struct LeaveByTrigger: Equatable {
        let events: [CalendarEvent]
        let start: TravelPlace?
        let mode: TravelMode?
    }

    private func header(days: [Date]) -> some View {
        // The buttons stay where they are while paging, however long the date is.
        PanelHeader(title: rangeText(days: days), overlay: overlay) {
            Button { store.showPreviousWeek() } label: { Image(systemName: "chevron.left") }
            Button("Today") { store.showToday() }.fixedSize()
            Button { store.showNextWeek() } label: { Image(systemName: "chevron.right") }
            addButton.padding(.horizontal, 8)
        }
    }

    @ViewBuilder private var addButton: some View {
        if store.tasks?.access == .on {
            Menu {
                Button("New Event") { actions.newEvent(nil) }
                Button("New Task") { actions.newTask() }
            } label: {
                Image(systemName: "plus")
            }
            // As a button, so that it looks like the header's other buttons; a borderless menu keeps its own color.
            .menuStyle(.button)
            .buttonStyle(HeaderButtonStyle())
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
                VStack(spacing: 0) {
                    Text(day.formatted(geometry.dateStyle.weekday(.abbreviated)))
                        .font(.meta.weight(.bold))
                        .foregroundStyle(isToday ? AnyShapeStyle(Color.today) : AnyShapeStyle(.secondary))
                    Text(day.formatted(geometry.dateStyle.day()))
                        .font(.numeral(19, weight: isToday ? .semibold : .regular))
                        .foregroundStyle(isToday ? Color.today : .primary)
                        .frame(height: 26)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 3)
                .background { if isToday { TodayTag() } }
                .frame(width: dayWidth)
            }
        }
        .padding(.top, 6)
        .padding(.bottom, 4)
    }
}

/// Behind today's name and date: a small piece of glass in the color of today.
private struct TodayTag: View {
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 11, style: .continuous), isDark = scheme == .dark
        shape
            .fill(LinearGradient(colors: [Color.today.opacity(isDark ? 0.24 : 0.14), Color.today.opacity(isDark ? 0.1 : 0.05)],
                                 startPoint: .top, endPoint: .bottom))
            .background(shape.fill(.white.opacity(isDark ? 0.06 : 0.45)))
            .overlay(shape.strokeBorder(LinearGradient(colors: [Color.today.opacity(0.6), Color.today.opacity(0.18)],
                                                       startPoint: .top, endPoint: .bottom), lineWidth: 1))
            .shadow(color: Color.today.opacity(isDark ? 0.3 : 0.18), radius: 6, y: 2)
    }
}

extension Color {
    /// Today, and the line that shows the time now.
    static let today = Color(hex: "#FF4D6A")

    init(hex: String, opacity: Double = 1) {
        let rgb = hexToRGB(hex) ?? (0.26, 0.52, 0.96)
        self.init(.sRGB, red: rgb.r, green: rgb.g, blue: rgb.b, opacity: opacity)
    }
}
