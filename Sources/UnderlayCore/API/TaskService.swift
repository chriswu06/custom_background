/// The Tasks operations the store depends on. Days are `YYYY-MM-DD`, both ends included.
public protocol TaskService: Sendable {
    func taskLists() async throws -> [GoogleTaskList]
    /// `listID` is stamped on every returned task.
    func tasks(listID: String, from: String, through: String, includeCompleted: Bool) async throws -> [GoogleTask]
    func insert(_ body: TaskBody, listID: String) async throws -> GoogleTask
    func patch(taskID: String, listID: String, body: TaskBody) async throws -> GoogleTask
    func move(taskID: String, from listID: String, to newListID: String) async throws -> GoogleTask
    func delete(taskID: String, listID: String) async throws
}

/// Why Google refuses every Tasks request.
public enum TasksUnavailable: Error, Equatable, Sendable {
    /// The sign-in does not include the Tasks permission.
    case needsPermission
    /// The Tasks API is not enabled in the user's Google Cloud project.
    case apiOff
}
