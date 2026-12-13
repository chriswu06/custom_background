import Foundation
import Testing
@testable import UnderlayCore

private func task(_ id: String, _ date: String, list: String = "L1", title: String? = nil,
                  done: Bool = false, position: String? = nil) -> GoogleTask {
    GoogleTask(taskID: id, title: title ?? id, status: done ? .completed : .needsAction,
               due: date + "T00:00:00.000Z", position: position, listID: list)
}

private let failure = GoogleAPIError.http(status: 500, message: "Backend Error")

/// Wednesday Dec 9 2026; its week runs Sun Dec 6 to Sat Dec 12.
@MainActor @Suite struct TaskStoreTests {
    let geometry = WeekGeometry(calendar: .nyc)
    let today = nycDate(2026, 12, 9, 12, 0)

    func makeStore(_ fake: FakeTaskService) -> TaskStore { TaskStore(service: fake, geometry: geometry, now: { [today] in today }) }
    var thisWeek: Date { geometry.weekStart(containing: today) }
    func load(_ store: TaskStore, week: Date? = nil) async { await store.refresh(weekStart: week ?? thisWeek) }

    @Test func loadsTheWeekAndWhatIsOverdue() async {
        let fake = FakeTaskService(
            lists: [GoogleTaskList(id: "L1"), GoogleTaskList(id: "L2")],
            tasks: [task("week", "2026-12-10"), task("done", "2026-12-07", done: true),
                    task("late", "2026-12-07", list: "L2"), task("older", "2026-11-02"),
                    task("olderDone", "2026-11-02", done: true), task("ancient", "2025-12-08")])
        let store = makeStore(fake)
        #expect(store.access == .checking)
        await load(store)
        #expect(store.access == .on)
        #expect(Set(store.tasks.map(\.taskID)) == ["week", "done", "late", "older"])
        #expect(store.tasks.count == 4) // "late" is in both answers
        #expect(store.pendingTasks.map(\.taskID) == ["older", "late"])
    }

    @Test func anotherWeekDoesNotAskForOverdueTasks() async {
        let fake = FakeTaskService()
        await load(makeStore(fake), week: nycDate(2026, 12, 13, 0, 0))
        #expect(await fake.log == ["lists", "tasks L1 2026-12-13 2026-12-19 true"])
    }

    @Test func aHiddenListIsLeftOut() async {
        let fake = FakeTaskService(lists: [GoogleTaskList(id: "L1"), GoogleTaskList(id: "L2")],
                                   tasks: [task("a", "2026-12-07"), task("b", "2026-12-07", list: "L2")])
        let store = makeStore(fake)
        await load(store)
        store.hiddenListIDs = ["L2"]
        #expect(store.visibleTasks.map(\.taskID) == ["a"])
        #expect(store.pendingTasks.map(\.taskID) == ["a"])
    }

    @Test func openTasksComeFirstThenGooglesOrder() async {
        let fake = FakeTaskService(tasks: [task("c", "2026-12-10", done: true, position: "1"),
                                           task("b", "2026-12-10", position: "3"), task("a", "2026-12-10", position: "2")])
        let store = makeStore(fake)
        await load(store)
        #expect(store.visibleTasks.map(\.taskID) == ["a", "b", "c"])
    }

    @Test func aMissingPermissionIsNotAnErrorAndIsNotAskedAgain() async {
        let fake = FakeTaskService()
        await fake.update { $0.readError = TasksUnavailable.needsPermission }
        let store = makeStore(fake)
        await load(store)
        await load(store)
        #expect(store.access == .needsPermission)
        #expect(store.banner == nil)
        #expect(await fake.count("lists") == 1)
    }

    @Test func aSwitchedOffAPIIsCheckedAgain() async {
        let fake = FakeTaskService(tasks: [task("a", "2026-12-10")])
        await fake.update { $0.readError = TasksUnavailable.apiOff }
        let store = makeStore(fake)
        await load(store)
        #expect(store.access == .apiOff)
        #expect(store.banner == nil)
        await fake.update { $0.readError = nil }
        await load(store)
        #expect(store.access == .on)
        #expect(store.tasks.count == 1)
    }

    @Test func aFailedLoadKeepsTheTasksAndClearsWithTheNext() async {
        let fake = FakeTaskService(tasks: [task("a", "2026-12-10")])
        let store = makeStore(fake)
        await load(store)
        await fake.update { $0.readError = failure }
        await load(store)
        #expect(store.banner == "Couldn't load Google Tasks: Backend Error.")
        #expect(store.tasks.count == 1)
        await fake.update { $0.readError = nil }
        await load(store)
        #expect(store.banner == nil)
    }

    // MARK: Writes

    /// Runs `write` with its service call held, and returns the tasks shown meanwhile.
    private func during(_ call: String, _ fake: FakeTaskService, _ store: TaskStore,
                        _ write: @escaping @MainActor () async -> Void) async -> [GoogleTask] {
        await fake.hold(call)
        let running = Task { await write() }
        await fake.waitUntilWaiting()
        let shown = store.tasks
        await fake.release()
        await running.value
        return shown
    }

    @Test func aNewTaskShowsAtOnce() async {
        let fake = FakeTaskService()
        let store = makeStore(fake)
        await load(store)
        let draft = TaskDraft(title: "Buy milk", day: nycDate(2026, 12, 11, 0, 0), listID: "L1")
        let shown = await during("insert", fake, store) { await store.create(draft) }
        #expect(shown.map(\.title) == ["Buy milk"])
        #expect(shown.first.map(store.canEdit) == false)
        #expect(store.tasks.map(\.taskID) == ["server-0"])
        #expect(store.tasks[0].dueDate == "2026-12-11")
        #expect(store.canEdit(store.tasks[0]))
    }

    @Test func completingAndReopening() async {
        let fake = FakeTaskService(tasks: [task("a", "2026-12-10")])
        let store = makeStore(fake)
        await load(store)
        let shown = await during("patch", fake, store) { await store.setCompleted(store.tasks[0], true) }
        #expect(shown[0].isCompleted)
        #expect(store.tasks[0].isCompleted)
        await store.setCompleted(store.tasks[0], false)
        #expect(!store.tasks[0].isCompleted)
    }

    @Test func aFailedSavePutsTheTaskBack() async {
        let fake = FakeTaskService(tasks: [task("a", "2026-12-10")])
        let store = makeStore(fake)
        await load(store)
        await fake.update { $0.failNext = ("patch", failure) }
        let shown = await during("patch", fake, store) {
            await store.move(store.tasks[0], toDay: nycDate(2026, 12, 12, 0, 0))
        }
        #expect(shown[0].dueDate == "2026-12-12")
        #expect(store.tasks[0].dueDate == "2026-12-10")
        #expect(store.banner == "Couldn't save to Google Tasks: Backend Error. Showing what Google has.")
    }

    @Test func aFailedDeletePutsTheTaskBack() async {
        let fake = FakeTaskService(tasks: [task("a", "2026-12-10")])
        let store = makeStore(fake)
        await load(store)
        await fake.update { $0.failNext = ("delete", failure) }
        let shown = await during("delete", fake, store) { await store.delete(store.tasks[0]) }
        #expect(shown.isEmpty)
        #expect(store.tasks.map(\.taskID) == ["a"])
        await store.delete(store.tasks[0])
        #expect(store.tasks.isEmpty)
    }

    @Test func changingTheListMovesThenSavesTheRest() async {
        let fake = FakeTaskService(lists: [GoogleTaskList(id: "L1"), GoogleTaskList(id: "L2")],
                                   tasks: [task("a", "2026-12-10")])
        let store = makeStore(fake)
        await load(store)
        await fake.clearLog()
        var draft = TaskDraft(task: store.tasks[0], calendar: .nyc)
        draft.listID = "L2"
        draft.title = "Renamed"
        let shown = await during("move", fake, store) { await store.update(store.tasks[0], with: draft) }
        #expect(shown.map(\.id) == ["L2/a"])
        #expect(await fake.log == ["move L1/a L2", "patch L2/a"])
        #expect(store.tasks.map(\.id) == ["L2/a"])
        #expect(store.tasks[0].title == "Renamed")
    }

    @Test func aSaveThatFailsAfterTheMoveShowsWhatGoogleHas() async {
        let fake = FakeTaskService(lists: [GoogleTaskList(id: "L1"), GoogleTaskList(id: "L2")],
                                   tasks: [task("a", "2026-12-10", title: "Old")])
        let store = makeStore(fake)
        await load(store)
        await fake.update { $0.failNext = ("patch", failure) }
        var draft = TaskDraft(task: store.tasks[0], calendar: .nyc)
        draft.listID = "L2"
        draft.title = "Renamed"
        await store.update(store.tasks[0], with: draft)
        #expect(store.tasks.map(\.id) == ["L2/a"])
        #expect(store.tasks[0].title == "Old")
        #expect(store.banner?.hasPrefix("Couldn't save to Google Tasks") == true)
    }

    @Test func anUnchangedDraftSendsNothing() async {
        let fake = FakeTaskService(tasks: [task("a", "2026-12-10")])
        let store = makeStore(fake)
        await load(store)
        await fake.clearLog()
        await store.update(store.tasks[0], with: TaskDraft(task: store.tasks[0], calendar: .nyc))
        #expect(await fake.log.isEmpty)
    }

    @Test func aLoadThatStartedBeforeASaveIsRepeated() async {
        let fake = FakeTaskService(tasks: [task("a", "2026-12-10")])
        let store = makeStore(fake)
        await load(store)
        await fake.hold("tasks") // holds an answer in which the task is still open
        let refresh = Task { await load(store) }
        await fake.waitUntilWaiting()
        await store.setCompleted(store.tasks[0], true)
        await fake.release()
        await refresh.value
        #expect(store.tasks.map(\.isCompleted) == [true])
    }

    // MARK: With the calendar

    @Test func theCalendarLoadsTasksForItsWeekAndSurvivesTheirFailure() async {
        let tasks = FakeTaskService(tasks: [task("a", "2026-12-10")])
        let events = FakeCalendarService(
            calendars: [CalendarListEntry(id: "c", summary: "C", accessRole: "owner")],
            events: [CalendarEvent(id: "e", start: .timed(nycDate(2026, 12, 9, 9, 0), timeZone: Calendar.nyc.timeZone),
                                   end: .timed(nycDate(2026, 12, 9, 10, 0), timeZone: Calendar.nyc.timeZone), calendarID: "c")])
        let taskStore = makeStore(tasks)
        let store = CalendarStore(service: events, geometry: geometry, tasks: taskStore, now: { [today] in today })
        await store.refresh()
        #expect(taskStore.tasks.count == 1)
        await tasks.update { $0.readError = TasksUnavailable.needsPermission }
        await store.refresh()
        #expect(store.events.count == 1)
        #expect(store.banner == nil)
        #expect(taskStore.tasks.isEmpty)
    }
}

@Suite struct TaskLayoutTests {
    let geometry = WeekGeometry(calendar: .nyc)
    let weekStart = nycDate(2026, 12, 6, 0, 0)

    @Test func tasksTakeTheFirstFreeRowBelowTheEventsOfTheirDay() {
        let events = layoutAllDay([allDayEvent("trip", "2026-12-07", "2026-12-10"), allDayEvent("fair", "2026-12-07", "2026-12-08")],
                                  weekStart: weekStart, geometry: geometry)
        let rows = layoutTasks([("m1", nycDate(2026, 12, 7, 0, 0)), ("m2", nycDate(2026, 12, 7, 0, 0)),
                                ("tue", nycDate(2026, 12, 8, 0, 0)), ("sun", nycDate(2026, 12, 6, 0, 0)),
                                ("next", nycDate(2026, 12, 13, 0, 0)), ("last", nycDate(2026, 12, 5, 0, 0))],
                               below: events, weekStart: weekStart, geometry: geometry)
        #expect(rows == [
            AllDaySegment(eventID: "m1", firstDay: 1, lastDay: 1, row: 2),
            AllDaySegment(eventID: "m2", firstDay: 1, lastDay: 1, row: 3),
            AllDaySegment(eventID: "tue", firstDay: 2, lastDay: 2, row: 1),
            AllDaySegment(eventID: "sun", firstDay: 0, lastDay: 0, row: 0),
        ])
    }
}
