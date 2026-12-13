import Foundation

public final class GoogleTasksClient: TaskService {
    private let connection: GoogleConnection
    private let requests = GoogleRequests(baseURL: URL(string: "https://tasks.googleapis.com/tasks/v1")!)

    public init(auth: AuthSession, transport: HTTPTransport) {
        connection = GoogleConnection(auth: auth, transport: transport) { reason in
            switch reason {
            case "ACCESS_TOKEN_SCOPE_INSUFFICIENT": TasksUnavailable.needsPermission
            case "SERVICE_DISABLED": TasksUnavailable.apiOff
            default: nil
            }
        }
    }

    public func taskLists() async throws -> [GoogleTaskList] {
        try await connection.pages {
            requests.request("GET", ["users", "@me", "lists"], query: GoogleRequests.optional("pageToken", $0))
        }
    }

    public func tasks(listID: String, from: String, through: String,
                      includeCompleted: Bool) async throws -> [GoogleTask] {
        let query = [
            "dueMin": "\(from)T00:00:00Z", "dueMax": "\(through)T23:59:59Z", "maxResults": "100",
            // Tasks completed in Google's own apps count as hidden.
            "showCompleted": "\(includeCompleted)", "showHidden": "\(includeCompleted)", "showAssigned": "true",
        ].map { URLQueryItem(name: $0.key, value: $0.value) }
        let tasks: [GoogleTask] = try await connection.pages {
            requests.request("GET", ["lists", listID, "tasks"],
                             query: query + GoogleRequests.optional("pageToken", $0))
        }
        return tasks.filter { task in task.dueDate.map { (from...through).contains($0) } ?? false }
            .map { stamped($0, listID) }
    }

    public func insert(_ body: TaskBody, listID: String) async throws -> GoogleTask {
        try await task(requests.withJSONBody(requests.request("POST", ["lists", listID, "tasks"]), body), listID)
    }

    public func patch(taskID: String, listID: String, body: TaskBody) async throws -> GoogleTask {
        try await task(requests.withJSONBody(requests.request("PATCH", ["lists", listID, "tasks", taskID]), body), listID)
    }

    public func move(taskID: String, from listID: String, to newListID: String) async throws -> GoogleTask {
        try await task(requests.request("POST", ["lists", listID, "tasks", taskID, "move"],
                                        query: [URLQueryItem(name: "destinationTasklist", value: newListID)]), newListID)
    }

    public func delete(taskID: String, listID: String) async throws {
        do {
            _ = try await connection.send(requests.request("DELETE", ["lists", listID, "tasks", taskID]))
        } catch GoogleAPIError.http(status: 404, _) {
            // Already gone.
        }
    }

    private func task(_ request: URLRequest, _ listID: String) async throws -> GoogleTask {
        stamped(try JSONDecoder.google.decode(GoogleTask.self, from: try await connection.send(request)), listID)
    }

    private func stamped(_ task: GoogleTask, _ listID: String) -> GoogleTask {
        var task = task
        task.listID = listID
        return task
    }
}
