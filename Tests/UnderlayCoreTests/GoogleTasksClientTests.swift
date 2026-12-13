import Foundation
import Testing
@testable import UnderlayCore

@Suite struct GoogleTasksClientTests {
    let transport = FakeTransport()

    func makeClient() throws -> GoogleTasksClient {
        let auth = AuthSession(
            config: try OAuthClientConfig.parse(Fixtures.desktopClientJSON), store: InMemoryRefreshTokenStore(token: "R1"),
            transport: transport, seededAccessToken: "A1", expiresAt: Date().addingTimeInterval(3600))
        return GoogleTasksClient(auth: auth, transport: transport)
    }

    @Test func loadsEveryPageOfTheLists() async throws {
        transport.enqueue(#"{"items":[{"id":"L1","title":"My Tasks"}],"nextPageToken":"p2"}"#)
        transport.enqueue(#"{"items":[{"id":"L2","title":"Work"}]}"#)
        let lists = try await makeClient().taskLists()
        #expect(lists == [GoogleTaskList(id: "L1", title: "My Tasks"), GoogleTaskList(id: "L2", title: "Work")])
        #expect(transport.requests[0].url?.absoluteString.hasPrefix(
            "https://tasks.googleapis.com/tasks/v1/users/@me/lists") == true)
        #expect(transport.requests[0].value(forHTTPHeaderField: "Authorization") == "Bearer A1")
        #expect(queryDict(transport.requests[1])["pageToken"] == "p2")
    }

    @Test func asksForTheDaysWithCompletedAndAssignedTasks() async throws {
        transport.enqueue(#"{"items":[{"id":"t1","title":"Pay rent","status":"needsAction","due":"2026-12-12T00:00:00.000Z"}]}"#)
        let tasks = try await makeClient().tasks(listID: "L1", from: "2026-12-06", through: "2026-12-12",
                                                 includeCompleted: true)
        let request = transport.requests[0]
        #expect(request.url?.path == "/tasks/v1/lists/L1/tasks")
        let query = queryDict(request)
        #expect(query["dueMin"] == "2026-12-06T00:00:00Z")
        #expect(query["dueMax"] == "2026-12-12T23:59:59Z")
        #expect(query["showCompleted"] == "true")
        #expect(query["showHidden"] == "true")
        #expect(query["showAssigned"] == "true")
        #expect(query["maxResults"] == "100")
        #expect(tasks.map(\.id) == ["L1/t1"])
        #expect(tasks[0].listID == "L1")
    }

    @Test func openTasksOnlyLeavesCompletedOnesOut() async throws {
        transport.enqueue("{}")
        _ = try await makeClient().tasks(listID: "L1", from: "2025-12-12", through: "2026-12-11", includeCompleted: false)
        #expect(queryDict(transport.requests[0])["showCompleted"] == "false")
        #expect(queryDict(transport.requests[0])["showHidden"] == "false")
    }

    /// Google's API filters by a moment; a task just outside the days must not slip in.
    @Test func dropsTasksOutsideTheDays() async throws {
        transport.enqueue(#"{"items":[{"id":"in","due":"2026-12-12T00:00:00.000Z"},{"id":"out","due":"2026-12-13T00:00:00.000Z"},{"id":"none"}]}"#)
        let tasks = try await makeClient().tasks(listID: "L1", from: "2026-12-06", through: "2026-12-12",
                                                 includeCompleted: true)
        #expect(tasks.map(\.taskID) == ["in"])
    }

    /// Midnight UTC is still the day before in New York.
    @Test func aDueDateIsThatDayInEveryTimeZone() {
        let task = GoogleTask(taskID: "t", due: "2026-12-12T00:00:00.000Z", listID: "L1")
        #expect(task.day(in: .nyc) == nycDate(2026, 12, 12, 0, 0))
        #expect(TaskBody.due(nycDate(2026, 12, 12, 23, 30), in: .nyc) == "2026-12-12T00:00:00.000Z")
    }

    @Test func writesOnlyTheGivenFields() async throws {
        transport.enqueue(#"{"id":"t1","title":"New"}"#)
        transport.enqueue(#"{"id":"t1","title":"New","status":"completed"}"#)
        let client = try makeClient()
        let created = try await client.insert(TaskBody(title: "New", notes: "", due: "2026-12-12T00:00:00.000Z"), listID: "L1")
        #expect(created.id == "L1/t1")
        _ = try await client.patch(taskID: "t1", listID: "L1", body: TaskBody(status: .completed))
        let bodies = try transport.requests.map {
            try #require(JSONSerialization.jsonObject(with: $0.httpBody ?? Data()) as? [String: String])
        }
        #expect(transport.requests.map(\.httpMethod) == ["POST", "PATCH"])
        #expect(bodies == [["title": "New", "notes": "", "due": "2026-12-12T00:00:00.000Z"], ["status": "completed"]])
    }

    @Test func movesBetweenLists() async throws {
        transport.enqueue(#"{"id":"t9","title":"Moved"}"#)
        let moved = try await makeClient().move(taskID: "t1", from: "L1", to: "L2")
        #expect(transport.requests[0].url?.path == "/tasks/v1/lists/L1/tasks/t1/move")
        #expect(queryDict(transport.requests[0])["destinationTasklist"] == "L2")
        #expect(moved.id == "L2/t9")
    }

    @Test func deletingATaskThatIsGoneIsFine() async throws {
        transport.enqueue(status: 204, "")
        transport.enqueue(status: 404, #"{"error":{"code":404,"message":"Not Found"}}"#)
        let client = try makeClient()
        try await client.delete(taskID: "t1", listID: "L1")
        try await client.delete(taskID: "t1", listID: "L1")
        #expect(transport.requests.map(\.httpMethod) == ["DELETE", "DELETE"])
    }

    @Test(arguments: [
        ("ACCESS_TOKEN_SCOPE_INSUFFICIENT", TasksUnavailable.needsPermission),
        ("SERVICE_DISABLED", TasksUnavailable.apiOff),
    ])
    func saysWhyTasksAreUnavailable(reason: String, expected: TasksUnavailable) async throws {
        transport.enqueue(status: 403, #"{"error":{"code":403,"message":"No.","details":[{"@type":"type.googleapis.com/google.rpc.ErrorInfo","reason":"\#(reason)"}]}}"#)
        let client = try makeClient()
        await #expect(throws: expected) { _ = try await client.taskLists() }
    }

    @Test func otherRefusalsKeepGooglesMessage() async throws {
        transport.enqueue(status: 403, #"{"error":{"code":403,"message":"Rate Limit Exceeded"}}"#)
        let client = try makeClient()
        await #expect(throws: GoogleAPIError.http(status: 403, message: "Rate Limit Exceeded")) {
            _ = try await client.taskLists()
        }
    }
}

@Suite struct TaskDraftTests {
    @Test func needsATitle() {
        var draft = TaskDraft(title: "  ", notes: "", day: nycDate(2026, 12, 12, 0, 0), listID: "L1")
        #expect(draft.validationError() != nil)
        draft.title = "Pay rent"
        #expect(draft.validationError() == nil)
    }

    @Test func aPatchHoldsOnlyWhatChanged() {
        let task = GoogleTask(taskID: "t", title: "Pay rent", notes: "Bank", due: "2026-12-12T00:00:00.000Z", listID: "L1")
        var draft = TaskDraft(task: task, calendar: .nyc)
        #expect(draft.changes(from: task, calendar: .nyc) == nil)
        draft.notes = ""
        #expect(draft.changes(from: task, calendar: .nyc) == TaskBody(notes: ""))
        draft.day = nycDate(2026, 12, 14, 9, 0)
        #expect(draft.changes(from: task, calendar: .nyc) == TaskBody(notes: "", due: "2026-12-14T00:00:00.000Z"))
    }
}
