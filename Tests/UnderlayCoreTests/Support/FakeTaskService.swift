import Foundation
@testable import UnderlayCore

/// An in-memory `TaskService` that records its calls and can fail or hold one of them.
actor FakeTaskService: TaskService {
    var lists: [GoogleTaskList]
    var stored: [GoogleTask]
    /// Thrown by every read while set.
    var readError: (any Error)?
    /// Thrown by the next write whose name it is paired with.
    var failNext: (call: String, error: any Error)?
    /// One line per call, such as "patch L1/t1".
    private(set) var log: [String] = []

    private var heldCall: String?
    private var waiting: CheckedContinuation<Void, Never>?

    init(lists: [GoogleTaskList] = [GoogleTaskList(id: "L1", title: "My Tasks")], tasks: [GoogleTask] = []) {
        self.lists = lists
        stored = tasks
    }

    func update(_ change: @Sendable (isolated FakeTaskService) -> Void) { change(self) }
    func count(_ call: String) -> Int { log.filter { $0.hasPrefix(call) }.count }
    func clearLog() { log = [] }

    /// The next call with this name waits until `release()`.
    func hold(_ call: String) { heldCall = call }
    func release() {
        waiting?.resume()
        waiting = nil
    }
    func waitUntilWaiting() async {
        for _ in 0..<2000 where waiting == nil { try? await Task.sleep(for: .milliseconds(1)) }
    }

    private func enter(_ call: String, _ detail: String = "") async throws {
        log.append(detail.isEmpty ? call : "\(call) \(detail)")
        if heldCall == call {
            heldCall = nil
            await withCheckedContinuation { waiting = $0 }
        }
        if let failure = failNext, failure.call == call {
            failNext = nil
            throw failure.error
        }
    }

    func taskLists() async throws -> [GoogleTaskList] {
        try await enter("lists")
        if let readError { throw readError }
        return lists
    }

    func tasks(listID: String, from: String, through: String, includeCompleted: Bool) async throws -> [GoogleTask] {
        // Read on arrival, so a held call returns what Google had before later writes.
        let found = stored.filter {
            $0.listID == listID && (from...through).contains($0.dueDate ?? "") && (includeCompleted || !$0.isCompleted)
        }
        try await enter("tasks", "\(listID) \(from) \(through) \(includeCompleted)")
        if let readError { throw readError }
        return found
    }

    func insert(_ body: TaskBody, listID: String) async throws -> GoogleTask {
        try await enter("insert", listID)
        let task = GoogleTask(taskID: "server-\(stored.count)", listID: listID).applying(body)
        stored.append(task)
        return task
    }

    func patch(taskID: String, listID: String, body: TaskBody) async throws -> GoogleTask {
        try await enter("patch", "\(listID)/\(taskID)")
        guard let index = stored.firstIndex(where: { $0.id == "\(listID)/\(taskID)" }) else {
            throw GoogleAPIError.http(status: 404, message: "Not Found")
        }
        stored[index] = stored[index].applying(body)
        return stored[index]
    }

    func move(taskID: String, from listID: String, to newListID: String) async throws -> GoogleTask {
        try await enter("move", "\(listID)/\(taskID) \(newListID)")
        guard let index = stored.firstIndex(where: { $0.id == "\(listID)/\(taskID)" }) else {
            throw GoogleAPIError.http(status: 404, message: "Not Found")
        }
        stored[index].listID = newListID
        return stored[index]
    }

    func delete(taskID: String, listID: String) async throws {
        try await enter("delete", "\(listID)/\(taskID)")
        stored.removeAll { $0.id == "\(listID)/\(taskID)" }
    }
}
