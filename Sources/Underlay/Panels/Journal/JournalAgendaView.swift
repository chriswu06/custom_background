import SwiftUI
import UnderlayCore

/// The day's events and tasks, for looking. A click goes to the calendar.
struct JournalAgendaView: View {
    let day: JournalDay
    let isToday: Bool
    let geometry: WeekGeometry
    let context: PanelContext

    @State private var agenda = JournalAgenda()
    /// Goes up with Try Again.
    @State private var tries = 0

    /// What the shown agenda depends on. It loads again when any of this changes, and only then.
    private struct Source: Equatable {
        let day: JournalDay
        let store: ObjectIdentifier?
        let calendar: Calendar
        let events: [CalendarEvent]
        let hiddenCalendars: Set<String>
        let tasks: [GoogleTask]
        let hiddenLists: Set<String>
        let tries: Int
    }

    private var store: CalendarStore? { context.overlay.calendar }

    /// Nil while the panel is off screen, so that it loads again when it comes back.
    private var source: Source? {
        guard context.overlay.panel == .journal, context.overlay.isInteractive else { return nil }
        return Source(day: day, store: store.map(ObjectIdentifier.init), calendar: geometry.calendar,
                      events: store?.events ?? [], hiddenCalendars: store?.hiddenCalendarIDs ?? [],
                      tasks: store?.tasks?.tasks ?? [], hiddenLists: store?.tasks?.hiddenListIDs ?? [], tries: tries)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            title.padding(.horizontal, 16).padding(.bottom, 10)
            ScrollView {
                VStack(alignment: .leading, spacing: 2) {
                    if let store { content(store) } else { signedOut }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 10)
                .padding(.bottom, 12)
            }
        }
        .task(id: source) {
            if source != nil { await agenda.load(day, from: store) }
        }
    }

    private var title: some View {
        let start = day.start(in: geometry.calendar)
        return VStack(alignment: .leading, spacing: 1) {
            Text(start.formatted(geometry.dateStyle.weekday(.wide))).font(.system(size: 24, weight: .semibold, design: .serif))
            Text(start.formatted(geometry.dateStyle.month(.wide).day().year()) + (isToday ? " · Today" : ""))
                .font(.callout).foregroundStyle(.secondary)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.8)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }

    private var signedOut: some View {
        note("Sign in to Google in Settings → Account to see the day's events and tasks here.")
    }

    @ViewBuilder private func content(_ store: CalendarStore) -> some View {
        if let shown = agenda.shown {
            ForEach(shown.allDay) { event in eventRow(event, "All day", store) }
            ForEach(shown.timed) { event in
                eventRow(event, event.timeLabel(on: day.start(in: geometry.calendar), geometry: geometry), store)
            }
            ForEach(shown.tasks, content: taskRow)
            if shown.allDay.isEmpty, shown.timed.isEmpty, shown.tasks.isEmpty {
                Button(action: showCalendar) { note("Nothing in the calendar.") }.buttonStyle(.plain).help("Show in the calendar")
            }
            if agenda.didFail { failure("Couldn't update. This is from before.") }
        } else if agenda.didFail {
            failure("Couldn't load the day's events.")
        } else {
            HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text("Loading…").foregroundStyle(.secondary)
            }
            .padding(6)
        }
    }

    private func note(_ text: String) -> some View {
        Text(text).foregroundStyle(.secondary).multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true).padding(6).contentShape(.rect)
    }

    private func failure(_ text: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(text).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            Button("Try Again") { tries += 1 }.disabled(agenda.isLoading)
        }
        .padding(6)
    }

    private func showCalendar() { context.showCalendar(day.start(in: geometry.calendar)) }

    private func eventRow(_ event: CalendarEvent, _ time: String, _ store: CalendarStore) -> some View {
        JournalAgendaRow(action: showCalendar) {
            RoundedRectangle(cornerRadius: 1.5).fill(Color(hex: store.colorHex(for: event))).frame(width: 3)
            VStack(alignment: .leading, spacing: 1) {
                Text(event.displayTitle).lineLimit(2).multilineTextAlignment(.leading)
                Text(time).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
        }
        .opacity(event.myResponse == .declined ? 0.45 : 1)
    }

    private func taskRow(_ task: GoogleTask) -> some View {
        JournalAgendaRow(action: showCalendar) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Image(systemName: task.isCompleted ? "checkmark.circle.fill" : "circle").font(.callout)
                    .foregroundStyle(TaskChipView.color)
                    .accessibilityHidden(true)
                Text(task.displayTitle).strikethrough(task.isCompleted).lineLimit(2).multilineTextAlignment(.leading)
            }
            .opacity(task.isCompleted ? 0.6 : 1)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Task: \(task.displayTitle)\(task.isCompleted ? ", completed" : "")")
        }
    }
}

private struct JournalAgendaRow<Content: View>: View {
    let action: () -> Void
    @ViewBuilder let content: Content
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) { content }
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 6)
                .padding(.vertical, 4)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(.primary.opacity(isHovered ? 0.08 : 0), in: .rect(cornerRadius: 6))
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .help("Show in the calendar")
    }
}
