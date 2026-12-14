import Foundation
import Testing
@testable import UnderlayCore

/// Wednesday Dec 9 2026, noon in New York.
@MainActor @Suite struct CaptureTests {
    @MainActor final class Box {
        var now = nycDate(2026, 12, 9, 12, 0)
        var notes: [String] = []
        var noteProblem: String?
        var tasks: TaskStore?
        var loads = 0
    }

    let box = Box()

    func makeModel() -> CaptureModel {
        CaptureModel(now: { [box] in box.now }, tasks: { [box] in box.tasks }, loadTasks: { [box] in box.loads += 1 }) { [box] text in
            if box.noteProblem == nil { box.notes.append(text) }
            return box.noteProblem
        }
    }

    func signIn(_ fake: FakeTaskService) async {
        let box = box
        let store = TaskStore(service: fake, geometry: WeekGeometry(calendar: .nyc), now: { box.now })
        await store.refresh(weekStart: nycDate(2026, 12, 6, 0, 0))
        box.tasks = store
    }

    @Test func aNoteIsSavedAndTheFieldIsEmptyAgain() async {
        let model = makeModel()
        model.open()
        model.text = "  Buy tea\nand milk \n"
        #expect(await model.save())
        #expect(box.notes == ["Buy tea\nand milk"])
        #expect(model.text == "")
    }

    @Test func nothingTypedSavesNothing() async {
        let model = makeModel()
        model.text = " \n "
        #expect(await !model.save())
        #expect(box.notes.isEmpty)
    }

    @Test func aNoteThatCantBeSavedStaysWithTheReason() async {
        let model = makeModel()
        box.noteProblem = "The file is damaged."
        model.text = "Buy tea"
        #expect(await !model.save())
        #expect(model.text == "Buy tea")
        #expect(model.problem == "The file is damaged.")
        model.text = "Buy tea now"
        #expect(model.problem == nil)
        box.noteProblem = nil
        #expect(await model.save())
    }

    @Test func aTaskHasItsTitleInTheFirstLine() async {
        let fake = FakeTaskService()
        await signIn(fake)
        let model = makeModel()
        model.open()
        model.kind = .task
        model.text = "\nCall Ann\n\nAbout the trip\nand the car\n"
        #expect(await model.save())
        let stored = await fake.stored
        #expect(stored.map(\.title) == ["Call Ann"])
        #expect(stored.map(\.notes) == ["About the trip\nand the car"])
        #expect(stored.map(\.dueDate) == ["2026-12-09"])
        #expect(stored.map(\.listID) == ["L1"])
    }

    @Test func aTaskGoesToTheChosenDayAndList() async {
        let fake = FakeTaskService(lists: [GoogleTaskList(id: "L1"), GoogleTaskList(id: "L2")])
        await signIn(fake)
        let model = makeModel()
        model.open()
        model.kind = .task
        #expect(model.days.count == 7)
        #expect(model.days.first == nycDate(2026, 12, 9, 0, 0))
        model.day = model.days[2]
        model.listID = "L2"
        model.text = "Water the plants"
        #expect(await model.save())
        #expect(await fake.stored.map(\.dueDate) == ["2026-12-11"])
        #expect(await fake.stored.map(\.listID) == ["L2"])
        // The list stays for the next one, the day doesn't.
        #expect(model.listID == "L2")
        #expect(model.day == model.days[0])
    }

    @Test func aListThatIsGoneGivesWayToTheFirst() async {
        await signIn(FakeTaskService())
        let model = makeModel()
        model.listID = "gone"
        #expect(model.listID == "L1")
    }

    @Test func aTaskGoogleRefusesStaysWithTheReason() async {
        let fake = FakeTaskService()
        await signIn(fake)
        await fake.update { $0.failNext = ("insert", GoogleAPIError.http(status: 500, message: "Backend Error")) }
        let model = makeModel()
        model.kind = .task
        model.text = "Call Ann"
        #expect(await !model.save())
        #expect(model.text == "Call Ann")
        #expect(model.problem?.hasPrefix("Couldn't save to Google Tasks") == true)
        #expect(!model.isSaving)
        #expect(await model.save())
        #expect(await fake.stored.count == 1)
    }

    @Test func returnPressedTwiceSavesOnce() async {
        let fake = FakeTaskService()
        await signIn(fake)
        await fake.hold("insert")
        let model = makeModel()
        model.kind = .task
        model.text = "Call Ann"
        let first = Task { await model.save() }
        await fake.waitUntilWaiting()
        #expect(model.isSaving)
        #expect(await !model.save())
        await fake.release()
        #expect(await first.value)
        #expect(await fake.stored.count == 1)
    }

    @Test func withoutGoogleTasksATaskSaysWhatIsMissing() async {
        let model = makeModel()
        #expect(model.missing == nil)
        model.kind = .task
        #expect(model.missing == "Sign in to Google to add tasks.")
        model.text = "Call Ann"
        #expect(await !model.save())
        #expect(model.text == "Call Ann")
        await signIn(FakeTaskService())
        #expect(model.missing == nil)
    }

    /// Underlay may have been invisible since it started, and the calendar loads when it is shown.
    @Test func openingItLoadsTheTasksIfNothingHas() async {
        let box = box
        let fake = FakeTaskService()
        await fake.update { $0.readError = GoogleAPIError.http(status: 500, message: "Backend Error") }
        let store = TaskStore(service: fake, geometry: WeekGeometry(calendar: .nyc), now: { box.now })
        let model = makeModel()
        model.open()
        #expect(box.loads == 0) // signed out
        box.tasks = store
        model.open()
        #expect(box.loads == 1)
        model.kind = .task
        #expect(model.missing == "Google Tasks is still loading.")
        await store.refresh(weekStart: nycDate(2026, 12, 6, 0, 0))
        #expect(model.missing?.hasPrefix("Couldn't load Google Tasks") == true)
        await fake.update { $0.readError = nil }
        await store.refresh(weekStart: nycDate(2026, 12, 6, 0, 0))
        #expect(model.missing == nil)
        model.open()
        #expect(box.loads == 1)
    }

    @Test func textIsKeptButAPastDayIsNot() {
        let model = makeModel()
        model.open()
        model.day = model.days[1]
        model.text = "Call Ann"
        model.open()
        #expect(model.text == "Call Ann")
        #expect(model.day == nycDate(2026, 12, 10, 0, 0))
        box.now = nycDate(2026, 12, 12, 9, 0)
        model.open()
        #expect(model.text == "Call Ann")
        #expect(model.day == nycDate(2026, 12, 12, 0, 0))
    }
}
