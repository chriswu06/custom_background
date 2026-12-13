import Foundation

/// An in-memory `TaskService` for `Underlay --demo`: two lists with open, completed, overdue and
/// assigned tasks around `now`.
public actor DemoTaskService: TaskService {
    private var stored: [GoogleTask]
    private var nextID = 1

    public init(now: Date, geometry: WeekGeometry) {
        func day(_ offset: Int) -> String {
            let date = geometry.calendar.date(byAdding: .day, value: offset, to: now) ?? now
            return TaskBody.due(date, in: geometry.calendar)
        }
        stored = [
            GoogleTask(taskID: "t1", title: "Pay rent", notes: "Transfer from the joint account.", due: day(0), listID: "home"),
            GoogleTask(taskID: "t2", title: "Book dentist", status: .completed, due: day(0), listID: "home"),
            GoogleTask(taskID: "t3", title: "Review the launch plan", due: day(0), assignmentInfo: .init(), listID: "work"),
            GoogleTask(taskID: "t4", title: "Send invoice", due: day(-1), listID: "work"),
            GoogleTask(taskID: "t5", title: "Renew passport", due: day(-40), listID: "home"),
            GoogleTask(taskID: "t6", title: "Water the plants", due: day(1), listID: "home"),
        ]
    }

    public func taskLists() async throws -> [GoogleTaskList] {
        [GoogleTaskList(id: "home", title: "My Tasks"), GoogleTaskList(id: "work", title: "Work")]
    }

    public func tasks(listID: String, from: String, through: String, includeCompleted: Bool) async throws -> [GoogleTask] {
        stored.filter {
            $0.listID == listID && (from...through).contains($0.dueDate ?? "") && (includeCompleted || !$0.isCompleted)
        }
    }

    public func insert(_ body: TaskBody, listID: String) async throws -> GoogleTask {
        let task = GoogleTask(taskID: "new-\(nextID)", listID: listID).applying(body)
        nextID += 1
        stored.append(task)
        return task
    }

    public func patch(taskID: String, listID: String, body: TaskBody) async throws -> GoogleTask {
        try change(taskID, listID) { $0 = $0.applying(body) }
    }

    public func move(taskID: String, from listID: String, to newListID: String) async throws -> GoogleTask {
        try change(taskID, listID) { $0.listID = newListID }
    }

    public func delete(taskID: String, listID: String) async throws {
        stored.removeAll { $0.taskID == taskID && $0.listID == listID }
    }

    private func change(_ taskID: String, _ listID: String, _ edit: (inout GoogleTask) -> Void) throws -> GoogleTask {
        guard let index = stored.firstIndex(where: { $0.taskID == taskID && $0.listID == listID }) else {
            throw GoogleAPIError.http(status: 404, message: "Not Found")
        }
        edit(&stored[index])
        return stored[index]
    }
}
