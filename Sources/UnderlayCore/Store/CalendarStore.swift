import Foundation
import Observation

/// What one day holds, each part in order.
public struct DayAgenda: Sendable {
    public let allDay: [CalendarEvent]
    public let timed: [CalendarEvent]
    public let tasks: [GoogleTask]
}

/// The app's single source of truth: the visible week's calendars and events, kept in sync
/// with Google by polling, with optimistic writes that roll back per event on failure.
@MainActor @Observable
public final class CalendarStore {
    public private(set) var calendars: [CalendarListEntry] = []
    public private(set) var eventColors: [String: ColorDefinition] = [:]
    public private(set) var events: [CalendarEvent] = []
    public private(set) var weekStart: Date
    public private(set) var geometry: WeekGeometry
    public private(set) var isLoading = false
    public private(set) var banner: String?
    /// Calendars the user has switched off. The app persists this.
    public var hiddenCalendarIDs: Set<String> = []

    /// The same week's Google tasks; nil where there are none to show.
    public let tasks: TaskStore?

    @ObservationIgnored public var onSignedOut: (() -> Void)?

    @ObservationIgnored private let service: any CalendarService
    @ObservationIgnored private let now: () -> Date
    @ObservationIgnored private let pollInterval: Duration
    /// Bumped by every refresh start and every completed write; a refresh writes state only if
    /// nothing bumped it while it was in flight.
    @ObservationIgnored private var generation = 0
    /// The generation of the newest refresh, which owns `isLoading`.
    @ObservationIgnored private var latestRefresh = 0
    /// Whether `banner` reports a failed load (cleared by the next good refresh) rather than a failed save.
    @ObservationIgnored private var bannerIsLoadFailure = false
    @ObservationIgnored private var pollTask: Task<Void, Never>?
    /// When `events` last came from Google.
    @ObservationIgnored private var loadedAt = Date.distantPast
    /// The week that held today when last checked.
    @ObservationIgnored private var currentWeek: Date

    public init(service: any CalendarService, geometry: WeekGeometry, tasks: TaskStore? = nil,
                now: @escaping () -> Date = Date.init, pollInterval: Duration = .seconds(60)) {
        self.service = service
        self.geometry = geometry
        self.tasks = tasks
        self.now = now
        self.pollInterval = pollInterval
        currentWeek = geometry.weekStart(containing: now())
        weekStart = currentWeek
    }

    // MARK: Reading

    public var visibleEvents: [CalendarEvent] {
        events.filter { !$0.isCancelled && !hiddenCalendarIDs.contains($0.calendarID) }
    }

    public func calendar(for event: CalendarEvent) -> CalendarListEntry? {
        calendars.first { $0.id == event.calendarID }
    }

    public func colorHex(for event: CalendarEvent) -> String {
        if let colorId = event.colorId, let color = eventColors[colorId] { return color.background }
        return calendar(for: event)?.backgroundColor ?? "#4285f4"
    }

    /// Placeholders of in-flight creates have no Google id yet, so they cannot be edited.
    public func canEdit(_ event: CalendarEvent) -> Bool {
        !event.id.hasPrefix(Self.placeholderPrefix) && event.canEdit(on: calendar(for: event))
    }

    public func dismissBanner() {
        banner = nil
        bannerIsLoadFailure = false
    }

    // MARK: Sync

    /// Loads the shown week's events and tasks side by side.
    public func refresh() async {
        async let tasksDone: Void? = tasks?.refresh(weekStart: weekStart)
        await refreshEvents()
        _ = await tasksDone
    }

    /// Fetches calendars, colors and every calendar's events for the week, then swaps them in together.
    /// The result is dropped if the week changed, a newer refresh started or a write completed meanwhile,
    /// since it may predate that write. A refresh dropped only because of a write is issued again.
    private func refreshEvents() async {
        generation += 1
        let started = generation
        latestRefresh = started
        let week = weekStart
        let range = geometry.interval(from: week)
        let service = service
        isLoading = true
        func isCurrent() -> Bool { started == generation && week == weekStart }

        do {
            async let fetchedCalendars = service.calendars()
            async let fetchedColors = service.eventColors()
            let (calendars, colors) = try await (fetchedCalendars, fetchedColors)
            let events = try await withThrowingTaskGroup(of: (Int, [CalendarEvent]).self) { group in
                for (index, calendar) in calendars.enumerated() {
                    group.addTask { (index, try await service.events(calendarID: calendar.id, in: range)) }
                }
                var byCalendar = [[CalendarEvent]](repeating: [], count: calendars.count)
                for try await (index, chunk) in group { byCalendar[index] = chunk }
                return byCalendar.flatMap { $0 }
            }
            guard isCurrent() else { return await superseded() }
            self.calendars = calendars
            self.eventColors = colors
            self.events = events
            loadedAt = now()
            isLoading = false
            if bannerIsLoadFailure { dismissBanner() }
        } catch {
            guard isCurrent() else { return await superseded() }
            isLoading = false
            if error is CancellationError || Task.isCancelled {
                return  // stopPolling() cancelled it; nothing went wrong.
            } else if let auth = error as? AuthError, auth == .invalidGrant || auth == .signedOut {
                onSignedOut?()
            } else {
                banner = "Couldn't load from Google: \(Self.message(for: error))."
                bannerIsLoadFailure = true
            }
        }

        /// A newer refresh owns the result. Otherwise a write landed (the week can't have changed:
        /// `show(week:)` always starts a newer refresh), and this may be the week's only fetch,
        /// so fetch again unless polling was stopped.
        func superseded() async {
            guard started == latestRefresh else { return }
            if Task.isCancelled {
                isLoading = false
            } else {
                await refreshEvents()
            }
        }
    }

    /// The visible calendars' events in the next hours and the last few minutes, whatever week is on screen.
    /// Google is only asked if the shown week doesn't have them, or not fresh enough.
    func upcoming(hours: Int) async throws -> [CalendarEvent] {
        let range = DateInterval(start: now().addingTimeInterval(-CalendarReminders.grace), end: now().addingTimeInterval(Double(hours) * 3600))
        let shown = geometry.interval(from: weekStart)
        if now().timeIntervalSince(loadedAt) <= 90, shown.start <= range.start, range.end <= shown.end {
            return visibleEvents.filter {
                $0.start.resolvedDate(in: geometry.calendar) < range.end && $0.end.resolvedDate(in: geometry.calendar) > range.start
            }
        }
        do {
            return try await visibleEvents(in: range).filter { !$0.isCancelled }
        } catch let error as AuthError where error == .invalidGrant || error == .signedOut {
            onSignedOut?()
            throw error
        }
    }

    private func visibleEvents(in range: DateInterval) async throws -> [CalendarEvent] {
        let service = service
        let calendars = self.calendars.isEmpty ? try await service.calendars() : self.calendars
        return try await withThrowingTaskGroup(of: [CalendarEvent].self) { group in
            for calendar in calendars where !hiddenCalendarIDs.contains(calendar.id) {
                group.addTask { try await service.events(calendarID: calendar.id, in: range) }
            }
            var all: [CalendarEvent] = []
            for try await chunk in group { all += chunk }
            return all
        }
    }

    /// Fetches any day's events and tasks, without touching the week on screen.
    public func agenda(for date: Date) async throws -> DayAgenda {
        let calendar = geometry.calendar
        let start = calendar.startOfDay(for: date)
        let end = calendar.date(byAdding: .day, value: 1, to: start) ?? start
        async let tasks = try? self.tasks?.load(on: start)
        let events = try await visibleEvents(in: DateInterval(start: start, end: end))
        // Google also returns events that only touch the day in the calendar's own time zone.
        let shown = events.filter { event in
            let (from, to) = (event.start.resolvedDate(in: calendar), event.end.resolvedDate(in: calendar))
            return !event.isCancelled && from < end && (to > start || from == start)
        }.sorted { a, b in
            let (first, second) = (a.start.resolvedDate(in: calendar), b.start.resolvedDate(in: calendar))
            return first == second ? a.id < b.id : first < second
        }
        return DayAgenda(allDay: shown.filter(\.isAllDay), timed: shown.filter { !$0.isAllDay }, tasks: await tasks ?? [])
    }

    public func showNextWeek() { show(week: shiftedWeek(by: 7)) }
    public func showPreviousWeek() { show(week: shiftedWeek(by: -7)) }
    public func showToday() { show(week: geometry.weekStart(containing: now())) }

    /// Switches to another time zone, clock or first weekday, keeping today on screen, or else the shown week.
    public func use(_ geometry: WeekGeometry) {
        let showsToday = weekStart == currentWeek
        // The middle of the shown week, so a few hours' difference can't land in its neighbor.
        let midweek = self.geometry.calendar.date(byAdding: .hour, value: 84, to: weekStart) ?? weekStart
        self.geometry = geometry
        tasks?.geometry = geometry
        currentWeek = geometry.weekStart(containing: now())
        show(week: showsToday ? currentWeek : geometry.weekStart(containing: midweek))
    }

    /// Follows the date into a new week, unless the user is looking at another one.
    private func rollOver() {
        let week = geometry.weekStart(containing: now())
        if weekStart == currentWeek, week != currentWeek { weekStart = week }
        currentWeek = week
    }

    private func shiftedWeek(by days: Int) -> Date {
        geometry.calendar.date(byAdding: .day, value: days, to: weekStart) ?? weekStart
    }

    public func show(weekOf date: Date) { show(week: geometry.weekStart(containing: date)) }

    private func show(week: Date) {
        weekStart = week
        Task { await refresh() }
    }

    /// One loop: refresh, then sleep. Calling it again while it runs does nothing.
    public func startPolling() {
        guard pollTask == nil else { return }
        let interval = pollInterval
        pollTask = Task { [weak self] in
            // No strong reference is held across the sleep, so the loop never keeps the store alive.
            while !Task.isCancelled, self != nil {
                self?.rollOver()
                await self?.refresh()
                try? await Task.sleep(for: interval)
            }
        }
    }

    public func stopPolling() {
        pollTask?.cancel()
        pollTask = nil
    }

    // MARK: Writes

    public func create(_ draft: EventDraft, sendUpdates: SendUpdates) async {
        let body = draft.body(original: nil, calendar: geometry.calendar, requestID: Self.requestID)
        let placeholder = CalendarEvent(id: Self.placeholderPrefix + UUID().uuidString, body: body,
                                        calendarID: draft.calendarID)
        let snapshot = snapshot(ids: [placeholder.id])
        events.append(placeholder)
        do {
            let created = try await service.insert(body, calendarID: draft.calendarID, sendUpdates: sendUpdates)
            writeLanded()
            events.removeAll { $0.id == placeholder.id }
            upsert(created)
            if repeats(body) { await refresh() }
        } catch {
            rollBack(snapshot, after: error)
        }
    }

    public func update(_ event: CalendarEvent, with draft: EventDraft, scope: RecurrenceScope,
                       sendUpdates: SendUpdates) async {
        let calendar = geometry.calendar
        let body = draft.body(original: event, calendar: calendar, requestID: Self.requestID)
        let snapshot = snapshot(ids: [event.id])
        apply(body, toEventWithID: event.id)
        do {
            guard scope == .allEvents, let seriesID = event.recurringEventId else {
                let patched = try await service.patch(eventID: event.id, calendarID: event.calendarID,
                                                      body: body, sendUpdates: sendUpdates)
                writeLanded()
                upsert(patched)
                if repeats(body) { await refresh() }
                return
            }
            let master = try await service.event(calendarID: event.calendarID, eventID: seriesID)
            var seriesBody = draft.body(original: master, calendar: calendar, requestID: Self.requestID)
            let newEnd = draft.isAllDay ? (calendar.date(byAdding: .day, value: 1, to: draft.end) ?? draft.end)
                                        : draft.end
            let unchanged = draft.isAllDay == event.isAllDay
                && draft.start == event.start.resolvedDate(in: calendar)
                && newEnd == event.end.resolvedDate(in: calendar)
            if unchanged {
                seriesBody.start = nil
                seriesBody.end = nil
            } else {
                (seriesBody.start, seriesBody.end) = shiftedSeriesTimes(
                    master: master, instance: event, newStart: draft.start, newEnd: newEnd, allDay: draft.isAllDay)
            }
            _ = try await service.patch(eventID: seriesID, calendarID: event.calendarID,
                                        body: seriesBody, sendUpdates: sendUpdates)
            writeLanded()
            await refresh()
        } catch {
            rollBack(snapshot, after: error)
        }
    }

    public func delete(_ event: CalendarEvent, scope: RecurrenceScope, sendUpdates: SendUpdates) async {
        let seriesID = scope == .allEvents ? event.recurringEventId : nil
        let targetID = seriesID ?? event.id
        func isRemoved(_ candidate: CalendarEvent) -> Bool {
            candidate.id == event.id || (seriesID != nil && candidate.recurringEventId == seriesID)
        }
        let snapshot = snapshot(ids: events.filter(isRemoved).map(\.id))
        events.removeAll(where: isRemoved)
        do {
            try await service.delete(eventID: targetID, calendarID: event.calendarID, sendUpdates: sendUpdates)
            writeLanded()
            // A refresh that read Google before the delete landed may have put them back,
            // including instances from a week fetched meanwhile.
            events.removeAll(where: isRemoved)
        } catch {
            rollBack(snapshot, after: error)
        }
    }

    /// Patches the full attendee list with only the user's own response changed, notifying the organizer.
    public func respond(to event: CalendarEvent, with status: ResponseStatus) async {
        let current = events.first { $0.id == event.id } ?? event
        guard var attendees = current.attendees,
              let selfIndex = attendees.firstIndex(where: { $0.isSelf == true }) else { return }
        attendees[selfIndex].responseStatus = status
        let body = EventBody(attendees: attendees)
        let snapshot = snapshot(ids: [event.id])
        apply(body, toEventWithID: event.id)
        do {
            let patched = try await service.patch(eventID: event.id, calendarID: event.calendarID,
                                                  body: body, sendUpdates: .all)
            writeLanded()
            upsert(patched)
        } catch {
            rollBack(snapshot, after: error)
        }
    }

    /// For all-day events `end` is the exclusive end day.
    public func move(_ event: CalendarEvent, toStart: Date, end: Date, scope: RecurrenceScope,
                     sendUpdates: SendUpdates) async {
        let body = EventBody(start: dateTime(toStart, allDay: event.isAllDay),
                             end: dateTime(end, allDay: event.isAllDay))
        let snapshot = snapshot(ids: [event.id])
        apply(body, toEventWithID: event.id)
        do {
            guard scope == .allEvents, let seriesID = event.recurringEventId else {
                let patched = try await service.patch(eventID: event.id, calendarID: event.calendarID,
                                                      body: body, sendUpdates: sendUpdates)
                writeLanded()
                upsert(patched)
                return
            }
            let master = try await service.event(calendarID: event.calendarID, eventID: seriesID)
            var seriesBody = EventBody()
            (seriesBody.start, seriesBody.end) = shiftedSeriesTimes(
                master: master, instance: event, newStart: toStart, newEnd: end, allDay: event.isAllDay)
            _ = try await service.patch(eventID: seriesID, calendarID: event.calendarID,
                                        body: seriesBody, sendUpdates: sendUpdates)
            writeLanded()
            await refresh()
        } catch {
            rollBack(snapshot, after: error)
        }
    }

    // MARK: Helpers

    /// Discards any refresh in flight: it may have read Google before this write landed.
    private func writeLanded() {
        generation += 1
    }

    /// Google answers a repeating event with its series; only a new fetch has the instances.
    private func repeats(_ body: EventBody) -> Bool { body.recurrence?.isEmpty == false }

    nonisolated static let placeholderPrefix = "local-"

    private static func requestID() -> String { UUID().uuidString }

    static func message(for error: any Error) -> String {
        if case let GoogleAPIError.http(_, message) = error { return message }
        return error.localizedDescription
    }

    private func dateTime(_ date: Date, allDay: Bool) -> EventDateTime {
        allDay ? .allDay(date, calendar: geometry.calendar) : .timed(date, timeZone: geometry.calendar.timeZone)
    }

    /// Moves the series by how far the instance's start and end moved, in calendar days plus
    /// wall-clock minutes, so the series keeps its first occurrence's date and survives DST.
    private func shiftedSeriesTimes(master: CalendarEvent, instance: CalendarEvent, newStart: Date,
                                    newEnd: Date, allDay: Bool) -> (EventDateTime, EventDateTime) {
        let calendar = geometry.calendar
        let startShift = SeriesShift.between(old: instance.start.resolvedDate(in: calendar), new: newStart,
                                             geometry: geometry)
        let endShift = SeriesShift.between(old: instance.end.resolvedDate(in: calendar), new: newEnd,
                                           geometry: geometry)
        var start = dateTime(startShift.apply(to: master.start.resolvedDate(in: calendar), geometry: geometry),
                             allDay: allDay)
        var end = dateTime(endShift.apply(to: master.end.resolvedDate(in: calendar), geometry: geometry),
                           allDay: allDay)
        if master.isAllDay != allDay {
            start.clearsOtherForm = true
            end.clearsOtherForm = true
        }
        return (start, end)
    }

    private struct Snapshot {
        let id: String
        let original: CalendarEvent?
    }

    /// The current version of each id, or nil for an id that is not present (removed on rollback).
    private func snapshot(ids: [String]) -> [Snapshot] {
        ids.map { id in Snapshot(id: id, original: events.first { $0.id == id }) }
    }

    /// Restores only the snapshotted ids, so events a refresh updated meanwhile are kept.
    /// A failed write changed nothing on Google, so refreshes in flight stay valid.
    private func rollBack(_ snapshot: [Snapshot], after error: any Error) {
        for entry in snapshot {
            if let original = entry.original {
                upsert(original)
            } else {
                events.removeAll { $0.id == entry.id }
            }
        }
        banner = "Couldn't save to Google: \(Self.message(for: error)). Showing what Google has."
        bannerIsLoadFailure = false
    }

    private func apply(_ body: EventBody, toEventWithID id: String) {
        guard let index = events.firstIndex(where: { $0.id == id }) else { return }
        events[index] = events[index].applying(body)
    }

    private func upsert(_ event: CalendarEvent) {
        if let index = events.firstIndex(where: { $0.id == event.id }) {
            events[index] = event
        } else {
            events.append(event)
        }
    }
}
