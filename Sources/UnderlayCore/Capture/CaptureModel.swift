import Foundation
import Observation

/// What is being jotted down in the quick capture window. The text stays until it is saved.
@MainActor @Observable
public final class CaptureModel {
    public enum Kind: String, CaseIterable, Identifiable, Sendable {
        case note, task

        public var id: Self { self }
        public var title: String { self == .note ? "Note" : "Task" }
    }

    public var kind = Kind.note { didSet { problem = nil } }
    public var text = "" { didSet { if text != oldValue { problem = nil } } }
    /// The day of a task, one of `days`.
    public var day = Date.distantPast
    /// Why the last attempt failed.
    public private(set) var problem: String?
    public private(set) var isSaving = false
    private var chosenList: String?

    @ObservationIgnored private let now: () -> Date
    @ObservationIgnored private let tasks: () -> TaskStore?
    @ObservationIgnored private let loadTasks: () -> Void
    @ObservationIgnored private let addNote: (String) -> String?

    /// `tasks` is nil while signed out. `addNote` returns why it could not save.
    public init(now: @escaping () -> Date = Date.init, tasks: @escaping () -> TaskStore?, loadTasks: @escaping () -> Void,
                addNote: @escaping (String) -> String?) {
        self.now = now
        self.tasks = tasks
        self.loadTasks = loadTasks
        self.addNote = addNote
        day = days[0]
    }

    /// The window is about to appear.
    public func open() {
        if !days.contains(day) { day = days[0] }
        // The calendar loads them when it is shown, which may not have happened yet.
        if let access = tasks()?.access, access == .checking || access == .apiOff { loadTasks() }
    }

    /// Today and the six days after it.
    public var days: [Date] {
        let calendar = tasks()?.geometry.calendar ?? .current
        let today = calendar.startOfDay(for: now())
        return (0..<7).compactMap { calendar.date(byAdding: .day, value: $0, to: today) }
    }

    public var lists: [GoogleTaskList] { tasks()?.lists ?? [] }

    /// The list for a task: the one used last, or the first.
    public var listID: String {
        get { lists.contains { $0.id == chosenList } ? chosenList ?? "" : lists.first?.id ?? "" }
        set { chosenList = newValue }
    }

    /// Why nothing of this kind can be saved at all.
    public var missing: String? {
        guard kind == .task else { return nil }
        guard let tasks = tasks() else { return "Sign in to Google to add tasks." }
        return switch tasks.access {
        case .needsPermission: "Underlay may not see your tasks yet. Sign out and in again, and allow Google Tasks."
        case .apiOff: "The Google Tasks API is off in your Google Cloud project."
        case .checking: tasks.banner ?? "Google Tasks is still loading."
        case .on: lists.isEmpty ? "Google Tasks has no list yet." : nil
        }
    }

    /// True once it is saved.
    public func save() async -> Bool {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !isSaving, missing == nil else { return false }
        isSaving = true
        defer { isSaving = false }
        problem = switch kind {
        case .note: addNote(text)
        case .task: await tasks()?.create(draft(text))
        }
        guard problem == nil else { return false }
        self.text = ""
        day = days[0]
        return true
    }

    private func draft(_ text: String) -> TaskDraft {
        let lines = text.split(separator: "\n", maxSplits: 1, omittingEmptySubsequences: false)
        return TaskDraft(title: lines[0].trimmingCharacters(in: .whitespaces),
                         notes: lines.count > 1 ? lines[1].trimmingCharacters(in: .whitespacesAndNewlines) : "", day: day, listID: listID)
    }
}
