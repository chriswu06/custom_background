import Foundation
import Testing
@testable import UnderlayCore

/// Wednesday Dec 9 2026, noon in New York.
@MainActor @Suite struct HabitsTests {
    @MainActor final class Box { var now = nycDate(2026, 12, 9, 12, 0) }

    let box = Box()
    let file = FileManager.default.temporaryDirectory.appending(path: "habits-\(UUID().uuidString)/habits.json")

    private func makeModel() -> HabitsModel { HabitsModel(file: file, calendar: { .nyc }, now: { [box] in box.now }) }

    private func habit(_ days: String...) -> Habit { Habit(name: "Read", days: Set(days)) }

    @Test func theStreakGoesUpToTodayOrYesterday() {
        let model = makeModel()
        #expect(model.streak(habit()) == 0)
        #expect(model.streak(habit("2026-12-09")) == 1)
        #expect(model.streak(habit("2026-12-07", "2026-12-08", "2026-12-09")) == 3)
        #expect(model.streak(habit("2026-12-07", "2026-12-08")) == 2)
        #expect(model.streak(habit("2026-12-06", "2026-12-07")) == 0)
        #expect(model.streak(habit("2026-12-06", "2026-12-08", "2026-12-09")) == 2)
    }

    @Test func aStreakCrossesMonthsYearsAndClockChanges() {
        let model = makeModel()
        box.now = nycDate(2027, 3, 15, 0, 30) // the clocks changed on the 14th
        var days = Set<String>(), date = nycDate(2027, 3, 15, 12, 0)
        for _ in 0..<100 {
            days.insert(taskDate(date, in: .nyc))
            date = Calendar.nyc.date(byAdding: .day, value: -1, to: date)!
        }
        model.checkDay()
        #expect(model.streak(Habit(name: "Read", days: days)) == 100)
        #expect(model.longest(Habit(name: "Read", days: days)) == 100)
    }

    @Test func theLongestStreakCanBeAnEarlierOne() {
        let model = makeModel()
        #expect(model.longest(habit()) == 0)
        #expect(model.longest(habit("2026-11-29", "2026-11-30", "2026-12-01", "2026-12-08", "2026-12-09")) == 3)
    }

    @Test func aYearIsShownInWholeWeeks() {
        let model = makeModel()
        let weeks = model.weeks(of: 2026)
        #expect(weeks.allSatisfy { $0.count == 7 })
        let days = weeks.flatMap(\.self).compactMap(\.self)
        #expect(days.count == 365 && days.first == "2026-01-01" && days.last == "2026-12-31" && days == days.sorted())
        // January 1 was a Thursday, and weeks start on Sunday here.
        #expect(weeks[0] == [nil, nil, nil, nil, "2026-01-01", "2026-01-02", "2026-01-03"])
        #expect(model.weeks(of: 2028).flatMap(\.self).compactMap(\.self).count == 366)
    }

    @Test func aYearIsSummedUp() {
        let model = makeModel() // December 9, 2026
        let old = habit("2025-12-31", "2026-01-01", "2026-12-08", "2026-12-09")
        #expect(model.years(old) == 2025...2026)
        #expect(model.years(habit()) == 2026...2026)
        #expect(model.count(old, in: 2026) == 3 && model.count(old, in: 2025) == 1)
        // Of the days since it was first done.
        #expect(model.share(habit("2026-12-06", "2026-12-08", "2026-12-09")) == 0.75)
        #expect(model.share(habit()) == nil)
    }

    @Test func ticksAreSavedAndTakenBack() {
        let model = makeModel()
        model.add("  Read  ")
        model.add("Walk")
        model.add(" ")
        #expect(model.habits.map(\.name) == ["Read", "Walk"])
        model.toggle(model.habits[0].id)
        model.toggle(model.habits[0].id, on: "2026-12-08")
        #expect(model.streak(model.habits[0]) == 2)
        #expect(makeModel().habits == model.habits)
        model.toggle(model.habits[0].id)
        #expect(makeModel().habits[0].days == ["2026-12-08"])
    }

    @Test func tomorrowCantBeTicked() {
        let model = makeModel()
        model.add("Read")
        model.toggle(model.habits[0].id, on: "2026-12-10")
        #expect(model.habits[0].days.isEmpty)
    }

    @Test func midnightStartsANewDay() {
        let model = makeModel()
        model.add("Read")
        model.toggle(model.habits[0].id)
        #expect(model.isDone(model.habits[0]))
        #expect(model.days(7).last == "2026-12-09")
        #expect(model.days(7).first == "2026-12-03")
        box.now = nycDate(2026, 12, 10, 0, 1)
        model.checkDay()
        #expect(!model.isDone(model.habits[0]))
        #expect(model.days(7).last == "2026-12-10")
        #expect(model.streak(model.habits[0]) == 1)
    }

    /// The panel may not have noticed yet that the day changed.
    @Test func aTickRightAfterMidnightIsForTheNewDay() {
        let model = makeModel()
        model.add("Read")
        box.now = nycDate(2026, 12, 10, 0, 1)
        model.toggle(model.habits[0].id)
        #expect(model.habits[0].days == ["2026-12-10"])
    }

    @Test func renamesMovesAndDeletes() {
        let model = makeModel()
        for name in ["A", "B", "C"] { model.add(name) }
        model.rename(model.habits[0].id, to: "A2")
        model.rename(model.habits[1].id, to: " ")
        model.move(model.habits[2].id, by: -1)
        model.move(model.habits[0].id, by: -1)
        #expect(model.habits.map(\.name) == ["A2", "C", "B"])
        model.delete(model.habits[1].id)
        #expect(model.habits.map(\.name) == ["A2", "B"])
        #expect(model.deleted?.name == "C")
        model.undoDelete()
        #expect(makeModel().habits.map(\.name) == ["A2", "C", "B"])
        #expect(model.deleted == nil)
    }

    @Test func aDamagedFileIsLeftAlone() throws {
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("{".utf8).write(to: file)
        let model = makeModel()
        #expect(model.problem != nil)
        #expect(!model.canChange)
        model.add("Read")
        #expect(model.habits.isEmpty)
        #expect(try Data(contentsOf: file) == Data("{".utf8))
    }

    /// A newer version may save more than this one knows.
    @Test func aFileFromANewerVersionIsLeftAlone() throws {
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(#"{"version":2,"habits":[]}"#.utf8).write(to: file)
        #expect(!makeModel().canChange)
    }

    @Test func whatCantBeSavedIsTakenBack() throws {
        // A file where the folder should be.
        try Data().write(to: file.deletingLastPathComponent())
        let model = makeModel()
        model.add("Read")
        #expect(model.habits.isEmpty)
        #expect(model.problem != nil)
    }
}
