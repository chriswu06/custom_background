import Foundation
import Observation

/// Announces events before they start and the day's tasks once, whatever the overlay shows and also while it is
/// invisible.
@MainActor @Observable
public final class CalendarWatch {
    /// What keeps reminders from being complete, for the settings page.
    public private(set) var problem: String?

    @ObservationIgnored private var store: CalendarStore
    private let settings: AppSettings
    private let post: (Notice) -> Void
    private let now: () -> Date

    private static let pause = Duration.seconds(60)
    private static let hoursAhead = 24
    private static let failuresToReport = 15
    private static let firstTaskHour = 8
    /// Until a day without tasks, or one that couldn't be loaded, is looked at again.
    private static let taskPause: TimeInterval = 900, taskRetryPause: TimeInterval = 300

    @ObservationIgnored private var reminders: CalendarReminders
    /// Kept when Google can't be reached.
    @ObservationIgnored private var events: [CalendarEvent] = []
    @ObservationIgnored private var lastAnswer: Date?
    @ObservationIgnored private var failures = 0
    @ObservationIgnored private var nextTaskLook = Date.distantPast
    @ObservationIgnored private var loop: Task<Void, Never>?
    @ObservationIgnored private var nextRing: Task<Void, Never>?

    public init(store: CalendarStore, settings: AppSettings, post: @escaping (Notice) -> Void, now: @escaping () -> Date = Date.init) {
        self.store = store
        self.settings = settings
        self.post = post
        self.now = now
        reminders = CalendarReminders(startedAt: now())
    }

    /// Goes on with another sign-in's calendar. What was announced stays known, as it may be the same account.
    public func use(_ store: CalendarStore) {
        guard store !== self.store else { return }
        let wasRunning = loop != nil
        stop()
        self.store = store
        events = []
        (failures, problem, nextTaskLook) = (0, nil, .distantPast)
        if wasRunning { start() }
    }

    public func start() {
        guard loop == nil else { return }
        loop = Task { [weak self] in
            while !Task.isCancelled {
                await self?.load()
                guard !Task.isCancelled else { return }
                self?.ringInTime()
                try? await Task.sleep(for: Self.pause)
            }
        }
    }

    public func stop() {
        loop?.cancel()
        nextRing?.cancel()
        (loop, nextRing) = (nil, nil)
    }

    /// Follows a change of the reminders' time at once.
    public func settingsChanged() {
        if loop != nil { ringInTime() }
    }

    /// Loading can take long, so the reminders have a timer of their own.
    private func ringInTime() {
        nextRing?.cancel()
        guard let next = ring() else { return }
        nextRing = Task { [weak self] in
            guard let wait = self.map({ next.timeIntervalSince($0.now()) }) else { return }
            try? await Task.sleep(for: .seconds(max(wait, 0)))
            if !Task.isCancelled { self?.ringInTime() }
        }
    }

    /// Announces what is due, and returns when the next reminder is.
    func ring() -> Date? {
        let lead = TimeInterval(settings.eventLead * 60)
        let now = now()
        reminders.due(events, lead: lead, now: now, geometry: store.geometry).forEach(post)
        return reminders.next(events, lead: lead, now: now, geometry: store.geometry)
    }

    /// Gets the coming events, and the day's tasks if they haven't been announced.
    func load() async {
        do {
            let store = store
            let coming = try await store.upcoming(hours: Self.hoursAhead)
            guard store === self.store else { return }
            events = coming
            lastAnswer = now()
            failures = 0
            problem = nil
        } catch {
            // Whoever signed out, or stopped this, knows.
            guard !(error is AuthError || error is CancellationError || Task.isCancelled) else { return }
            failures += 1
            if failures == Self.failuresToReport { report() }
        }
        await loadTasks()
    }

    private func report() {
        let last = lastAnswer.map { " since " + $0.formatted(store.geometry.dateStyle.hour().minute()) } ?? ""
        problem = "Google Calendar hasn't answered\(last)."
        post(Notice(id: "calendar/problem", kind: .calendar, title: "Calendar reminders may be missing",
                    body: "Google Calendar hasn't answered\(last).", date: now(), target: .panel(.calendar, item: nil)))
    }

    private func loadTasks() async {
        guard let tasks = store.tasks else { return }
        let now = now()
        let today = taskDate(now, in: store.geometry.calendar)
        guard now >= nextTaskLook, settings.tasksAnnouncedOn != today,
              store.geometry.calendar.component(.hour, from: now) >= Self.firstTaskHour else { return }
        do {
            let due = try await tasks.load(on: now)
            nextTaskLook = now.addingTimeInterval(Self.taskPause)
            guard !Task.isCancelled, let notice = CalendarReminders.tasks(due, now: now, geometry: store.geometry) else { return }
            settings.tasksAnnouncedOn = today
            post(notice)
        } catch {
            nextTaskLook = now.addingTimeInterval(Self.taskRetryPause)
        }
    }
}
