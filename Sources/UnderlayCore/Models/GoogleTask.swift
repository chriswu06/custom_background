import Foundation

public struct GoogleTaskList: Codable, Equatable, Identifiable, Sendable {
    public var id: String
    public var title: String?

    public init(id: String, title: String? = nil) {
        self.id = id
        self.title = title
    }
}

public enum TaskStatus: String, Codable, Sendable {
    case needsAction, completed
}

/// A task from the Google Tasks API, which has dates but no times.
public struct GoogleTask: Decodable, Equatable, Identifiable, Sendable {
    /// Where a task assigned from Docs or Chat came from.
    public struct Assignment: Decodable, Equatable, Sendable {
        public var linkToTask: URL?

        public init(linkToTask: URL? = nil) { self.linkToTask = linkToTask }
    }

    public var taskID: String
    public var title: String?
    public var notes: String?
    public var status: TaskStatus?
    /// As Google sends it: the date at midnight UTC. Use `day(in:)`.
    public var due: String?
    /// Sorts the tasks of one list.
    public var position: String?
    public var webViewLink: URL?
    public var assignmentInfo: Assignment?
    /// The list it was loaded from; not part of Google's answer.
    public var listID = ""

    private enum CodingKeys: String, CodingKey {
        case taskID = "id", title, notes, status, due, position, webViewLink, assignmentInfo
    }

    public init(taskID: String, title: String? = nil, notes: String? = nil, status: TaskStatus? = .needsAction,
                due: String? = nil, position: String? = nil, webViewLink: URL? = nil,
                assignmentInfo: Assignment? = nil, listID: String) {
        self.taskID = taskID
        self.title = title
        self.notes = notes
        self.status = status
        self.due = due
        self.position = position
        self.webViewLink = webViewLink
        self.assignmentInfo = assignmentInfo
        self.listID = listID
    }

    /// Unique across lists.
    public var id: String { "\(listID)/\(taskID)" }
    public var isCompleted: Bool { status == .completed }
    public var isAssigned: Bool { assignmentInfo != nil }
    public var displayTitle: String { title.flatMap { $0.isEmpty ? nil : $0 } ?? "(No title)" }

    /// The due date as `YYYY-MM-DD`.
    public var dueDate: String? { due.map { String($0.prefix(10)) } }

    /// The start of the due day in `calendar`, whatever its time zone.
    public func day(in calendar: Calendar) -> Date? {
        dueDate.map { EventDateTime(date: $0).resolvedDate(in: calendar) }
    }

    public func applying(_ body: TaskBody) -> GoogleTask {
        var task = self
        if let title = body.title { task.title = title }
        if let notes = body.notes { task.notes = notes }
        if let due = body.due { task.due = due }
        if let status = body.status { task.status = status }
        return task
    }
}

/// The fields of a task to write; nil fields are left out, so Google keeps them.
public struct TaskBody: Encodable, Equatable, Sendable {
    public var title: String?
    public var notes: String?
    public var due: String?
    public var status: TaskStatus?

    public init(title: String? = nil, notes: String? = nil, due: String? = nil, status: TaskStatus? = nil) {
        self.title = title
        self.notes = notes
        self.due = due
        self.status = status
    }

    /// `day`'s date as Google wants it.
    public static func due(_ day: Date, in calendar: Calendar) -> String {
        taskDate(day, in: calendar) + "T00:00:00.000Z"
    }
}

/// `YYYY-MM-DD` of `day` in `calendar`.
public func taskDate(_ day: Date, in calendar: Calendar) -> String {
    EventDateTime.allDay(day, calendar: calendar).date ?? ""
}

/// What the task editor edits.
public struct TaskDraft: Equatable, Sendable {
    public var title: String
    public var notes: String
    public var day: Date
    public var listID: String

    public init(title: String = "", notes: String = "", day: Date, listID: String) {
        self.title = title
        self.notes = notes
        self.day = day
        self.listID = listID
    }

    public init(task: GoogleTask, calendar: Calendar) {
        self.init(title: task.title ?? "", notes: task.notes ?? "",
                  day: task.day(in: calendar) ?? calendar.startOfDay(for: Date()), listID: task.listID)
    }

    public func validationError() -> String? {
        title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "Add a title." : nil
    }

    public func body(calendar: Calendar) -> TaskBody {
        TaskBody(title: title, notes: notes.isEmpty ? nil : notes, due: TaskBody.due(day, in: calendar))
    }

    /// The fields that differ from `task`, apart from its list; nil if none do.
    public func changes(from task: GoogleTask, calendar: Calendar) -> TaskBody? {
        let due = TaskBody.due(day, in: calendar)
        let body = TaskBody(title: title == task.title ?? "" ? nil : title,
                            notes: notes == task.notes ?? "" ? nil : notes,
                            due: due.prefix(10) == task.dueDate ?? "" ? nil : due)
        return body == TaskBody() ? nil : body
    }
}
