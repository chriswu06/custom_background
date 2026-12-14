import Foundation
import Observation

/// Google tasks for the week `CalendarStore` shows, plus the overdue ones. Kept apart from the events
/// so that nothing that goes wrong with Tasks affects the calendar. Writes show at once and are taken
/// back if Google refuses them.
@MainActor @Observable
public final class TaskStore {
    public enum Access: Equatable, Sendable {
        case checking
        case on
        /// The sign-in is from before the app asked for Tasks, or the user left it unticked.
        case needsPermission
        /// The Tasks API is not enabled in the Google Cloud project.
        case apiOff
    }

    public private(set) var access = Access.checking
    public private(set) var lists: [GoogleTaskList] = []
    public private(set) var tasks: [GoogleTask] = []
    public private(set) var banner: String?
    /// Lists the user has switched off. The app persists this.
    public var hiddenListIDs: Set<String> = []

    /// Follows the calendar's.
    var geometry: WeekGeometry

    /// How far back overdue tasks count as pending, as in Google Calendar.
    private static let pendingDays = 365

    @ObservationIgnored private let service: any TaskService
    @ObservationIgnored private let now: () -> Date
    /// Bumped by every refresh start and every completed write, like `CalendarStore.generation`.
    @ObservationIgnored private var generation = 0
    @ObservationIgnored private var latestRefresh = 0
    @ObservationIgnored private var bannerIsLoadFailure = false

    public init(service: any TaskService, geometry: WeekGeometry, now: @escaping () -> Date = Date.init) {
        self.service = service
        self.geometry = geometry
        self.now = now
    }

    // MARK: Reading

    /// Tasks of the lists that are on: open ones first, then in Google's order.
    public var visibleTasks: [GoogleTask] { shown(tasks, of: lists) }

    private func shown(_ tasks: [GoogleTask], of lists: [GoogleTaskList]) -> [GoogleTask] {
        let order = Dictionary(lists.enumerated().map { ($1.id, $0) }, uniquingKeysWith: { first, _ in first })
        func key(_ task: GoogleTask) -> (Int, Int, String, String) {
            (task.isCompleted ? 1 : 0, order[task.listID] ?? .max, task.position ?? "", task.taskID)
        }
        return tasks.filter { !hiddenListIDs.contains($0.listID) }.sorted { key($0) < key($1) }
    }

    /// Open tasks from before today, oldest first.
    public var pendingTasks: [GoogleTask] {
        let today = date(now())
        return visibleTasks.filter { !$0.isCompleted && ($0.dueDate ?? today) < today }
            .sorted { ($0.dueDate ?? "") < ($1.dueDate ?? "") }
    }

    public func list(for task: GoogleTask) -> GoogleTaskList? { lists.first { $0.id == task.listID } }

    /// A task that is still being created has no Google id yet.
    public func canEdit(_ task: GoogleTask) -> Bool { !task.taskID.hasPrefix(CalendarStore.placeholderPrefix) }

    public func dismissBanner() {
        banner = nil
        bannerIsLoadFailure = false
    }

    // MARK: Loading

    /// Loads the lists and the week's tasks and, in the current week, the overdue ones. An answer that
    /// may predate a write is dropped and asked for again.
    func refresh(weekStart: Date) async {
        guard access != .needsPermission else { return } // only a new sign-in, with a new store, helps
        generation += 1
        let started = generation
        latestRefresh = started

        let result: Result<([GoogleTaskList], [GoogleTask]), any Error>
        do {
            result = .success(try await load(weekStart: weekStart))
        } catch {
            result = .failure(error)
        }
        guard started == generation else {
            if started == latestRefresh, !Task.isCancelled { await refresh(weekStart: weekStart) }
            return
        }
        switch result {
        case .success(let (lists, tasks)):
            (self.lists, self.tasks) = (lists, tasks)
            access = .on
            if bannerIsLoadFailure { dismissBanner() }
        case .failure(let reason as TasksUnavailable):
            (lists, tasks) = ([], [])
            access = reason == .needsPermission ? .needsPermission : .apiOff
            if bannerIsLoadFailure { dismissBanner() }
        case .failure(let error):
            // The calendar's own refresh deals with an expired sign-in.
            guard !(error is CancellationError || error is AuthError || Task.isCancelled) else { return }
            banner = "Couldn't load Google Tasks: \(CalendarStore.message(for: error))."
            bannerIsLoadFailure = true
        }
    }

    /// One day's tasks of the lists that are on, without touching the week on screen.
    func load(on day: Date) async throws -> [GoogleTask] {
        guard access != .needsPermission else { return [] }
        let day = date(day)
        let hidden = hiddenListIDs
        let service = service
        let lists = try await service.taskLists()
        let found = try await withThrowingTaskGroup(of: [GoogleTask].self) { group in
            for list in lists where !hidden.contains(list.id) {
                group.addTask { try await service.tasks(listID: list.id, from: day, through: day, includeCompleted: true) }
            }
            var all: [GoogleTask] = []
            for try await chunk in group { all += chunk }
            return all
        }
        return shown(found, of: lists)
    }

    private func load(weekStart: Date) async throws -> ([GoogleTaskList], [GoogleTask]) {
        let calendar = geometry.calendar
        let days = geometry.days(from: weekStart).map(date)
        var ranges = [(from: days[0], through: days[6], includeCompleted: true)]
        if days.contains(date(now())),
           let first = calendar.date(byAdding: .day, value: -Self.pendingDays, to: now()),
           let last = calendar.date(byAdding: .day, value: -1, to: now()) {
            ranges.append((date(first), date(last), false))
        }
        let service = service
        let lists = try await service.taskLists()
        let found = try await withThrowingTaskGroup(of: [GoogleTask].self) { group in
            for list in lists {
                for range in ranges {
                    group.addTask {
                        try await service.tasks(listID: list.id, from: range.from, through: range.through,
                                                includeCompleted: range.includeCompleted)
                    }
                }
            }
            var byID: [String: GoogleTask] = [:] // an overdue task of this week is in both ranges
            for try await chunk in group {
                for task in chunk { byID[task.id] = task }
            }
            return byID
        }
        return (lists, Array(found.values))
    }

    // MARK: Writes

    /// Returns why it could not be saved.
    @discardableResult public func create(_ draft: TaskDraft) async -> String? {
        let body = draft.body(calendar: geometry.calendar)
        let placeholder = GoogleTask(taskID: CalendarStore.placeholderPrefix + UUID().uuidString, listID: draft.listID)
            .applying(body)
        tasks.append(placeholder)
        do {
            let created = try await service.insert(body, listID: draft.listID)
            landed(replacing: placeholder, with: created)
            return nil
        } catch {
            failed(error, replacing: placeholder, with: nil)
            return Self.refusal(error)
        }
    }

    public func update(_ task: GoogleTask, with draft: TaskDraft) async {
        await write(draft.changes(from: task, calendar: geometry.calendar), to: task, listID: draft.listID)
    }

    public func setCompleted(_ task: GoogleTask, _ isCompleted: Bool) async {
        await write(TaskBody(status: isCompleted ? .completed : .needsAction), to: task, listID: task.listID)
    }

    public func move(_ task: GoogleTask, toDay day: Date) async {
        await write(TaskBody(due: TaskBody.due(day, in: geometry.calendar)), to: task, listID: task.listID)
    }

    public func delete(_ task: GoogleTask) async {
        tasks.removeAll { $0.id == task.id }
        do {
            try await service.delete(taskID: task.taskID, listID: task.listID)
            landed(replacing: task, with: nil)
        } catch {
            failed(error, replacing: task, with: task)
        }
    }

    /// Moves the task to `listID` if that is another list, then saves `body`.
    private func write(_ body: TaskBody?, to task: GoogleTask, listID: String) async {
        guard body != nil || listID != task.listID else { return }
        var shown = task.applying(body ?? TaskBody())
        shown.listID = listID
        replace(task, with: shown)
        var saved = task // what Google has so far
        do {
            if listID != task.listID {
                saved = try await service.move(taskID: task.taskID, from: task.listID, to: listID)
                let moved = saved.applying(body ?? TaskBody())
                landed(replacing: shown, with: moved)
                shown = moved
            }
            if let body {
                saved = try await service.patch(taskID: saved.taskID, listID: saved.listID, body: body)
                landed(replacing: shown, with: saved)
            }
        } catch {
            failed(error, replacing: shown, with: saved)
        }
    }

    private func landed(replacing shown: GoogleTask, with saved: GoogleTask?) {
        generation += 1 // a load in flight may have read Google before this write
        replace(shown, with: saved)
    }

    private func failed(_ error: any Error, replacing shown: GoogleTask, with saved: GoogleTask?) {
        replace(shown, with: saved)
        banner = "\(Self.refusal(error)) Showing what Google has."
        bannerIsLoadFailure = false
    }

    private static func refusal(_ error: any Error) -> String {
        "Couldn't save to Google Tasks: \(CalendarStore.message(for: error))."
    }

    private func replace(_ old: GoogleTask, with new: GoogleTask?) {
        tasks.removeAll { $0.id == old.id || $0.id == new?.id }
        if let new { tasks.append(new) }
    }

    private func date(_ day: Date) -> String { taskDate(day, in: geometry.calendar) }
}
