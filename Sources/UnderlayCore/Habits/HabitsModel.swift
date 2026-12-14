import Foundation
import Observation

public struct Habit: Codable, Equatable, Identifiable, Sendable {
    public let id: UUID
    public var name: String
    /// When it was done, as `YYYY-MM-DD`.
    public var days: Set<String>

    public init(id: UUID = UUID(), name: String, days: Set<String> = []) {
        self.id = id
        self.name = name
        self.days = days
    }
}

/// Things to do every day, and on which days they were done.
@MainActor @Observable
public final class HabitsModel {
    private struct Saved: Codable {
        var version = 1
        var habits: [Habit]
    }

    public private(set) var habits: [Habit] = []
    /// Today as `YYYY-MM-DD`.
    public private(set) var today = ""
    /// Can be brought back.
    public private(set) var deleted: Habit?
    public private(set) var problem: String?
    /// False if there is a file that can't be read, which a change would overwrite.
    public private(set) var canChange = true
    private var deletedIndex = 0

    /// Nil for the demo, which saves nothing.
    @ObservationIgnored private let file: URL?
    @ObservationIgnored private let calendar: () -> Calendar
    @ObservationIgnored private let now: () -> Date

    public init(file: URL?, calendar: @escaping () -> Calendar, now: @escaping () -> Date = { .now }) {
        self.file = file
        self.calendar = calendar
        self.now = now
        checkDay()
        load()
    }

    private func load() {
        guard let file, FileManager.default.fileExists(atPath: file.path(percentEncoded: false)) else { return }
        if let saved = try? JSONDecoder().decode(Saved.self, from: Data(contentsOf: file)), saved.version == 1 {
            habits = saved.habits
        } else {
            canChange = false
            problem = "\((file.path(percentEncoded: false) as NSString).abbreviatingWithTildeInPath) can’t be read. It is left as it is, and habits can’t be changed until it is repaired or moved away."
        }
    }

    // MARK: Days

    /// Call it when the day may have changed.
    public func checkDay() {
        let today = taskDate(now(), in: calendar())
        if today != self.today { self.today = today }
    }

    /// The last `count` days, today at the end.
    public func days(_ count: Int) -> [String] { (0..<count).reversed().map { day($0, before: today) } }

    /// The start of a day such as "2026-12-09".
    public func date(_ day: String) -> Date { EventDateTime(date: day).resolvedDate(in: calendar()) }

    private func day(_ count: Int, before day: String) -> String {
        taskDate(calendar().date(byAdding: .day, value: -count, to: date(day)) ?? now(), in: calendar())
    }

    public func isDone(_ habit: Habit) -> Bool { habit.days.contains(today) }

    /// Days in a row up to today, or up to yesterday while today isn't done yet.
    public func streak(_ habit: Habit) -> Int {
        var day = isDone(habit) ? today : self.day(1, before: today), count = 0
        while habit.days.contains(day) {
            count += 1
            day = self.day(1, before: day)
        }
        return count
    }

    public func longest(_ habit: Habit) -> Int {
        var best = 0, run = 0, next = ""
        for day in habit.days.sorted() {
            run = day == next ? run + 1 : 1
            best = max(best, run)
            next = self.day(-1, before: day)
        }
        return best
    }

    // MARK: History

    /// The years there is something to show of: from the first day it was done to now.
    public func years(_ habit: Habit) -> ClosedRange<Int> {
        let now = Self.year(today)
        return min(habit.days.min().map(Self.year) ?? now, now)...now
    }

    /// The days of a year in weeks, as the calendar begins them. Days of other years are nil.
    public func weeks(of year: Int) -> [[String?]] {
        let calendar = calendar()
        var day = date("\(year)-01-01")
        let before = (calendar.component(.weekday, from: day) - calendar.firstWeekday + 7) % 7
        var days: [String?] = Array(repeating: nil, count: before)
        while calendar.component(.year, from: day) == year, let next = calendar.date(byAdding: .day, value: 1, to: day) {
            days.append(taskDate(day, in: calendar))
            day = next
        }
        days += Array(repeating: nil, count: (7 - days.count % 7) % 7)
        return stride(from: 0, to: days.count, by: 7).map { Array(days[$0..<$0 + 7]) }
    }

    public func count(_ habit: Habit, in year: Int) -> Int { habit.days.count { Self.year($0) == year } }

    /// On how many of the days since the first one it was done, from 0 to 1.
    public func share(_ habit: Habit) -> Double? {
        guard let first = habit.days.min(), let days = calendar().dateComponents([.day], from: date(first), to: date(today)).day else { return nil }
        return Double(habit.days.count) / Double(max(days + 1, 1))
    }

    private static func year(_ day: String) -> Int { Int(day.prefix(4)) ?? 0 }

    // MARK: Changes

    /// Ticks a day, or takes the tick back. Without a day it is today, also if midnight just passed.
    public func toggle(_ id: UUID, on day: String? = nil) {
        checkDay()
        let day = day ?? today
        guard day <= today else { return }
        change(id) { habit in
            if habit.days.remove(day) == nil { habit.days.insert(day) }
        }
    }

    public func add(_ name: String) {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }
        save(habits + [Habit(name: name)])
    }

    public func rename(_ id: UUID, to name: String) {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }
        change(id) { $0.name = name }
    }

    public func move(_ id: UUID, by steps: Int) {
        guard let index = habits.firstIndex(where: { $0.id == id }), habits.indices.contains(index + steps) else { return }
        var habits = habits
        habits.insert(habits.remove(at: index), at: index + steps)
        save(habits)
    }

    public func delete(_ id: UUID) {
        guard let index = habits.firstIndex(where: { $0.id == id }) else { return }
        var habits = habits
        let habit = habits.remove(at: index)
        if save(habits) { (deleted, deletedIndex) = (habit, index) }
    }

    public func undoDelete() {
        guard let deleted else { return }
        var habits = habits
        habits.insert(deleted, at: min(deletedIndex, habits.count))
        if save(habits) { self.deleted = nil }
    }

    public func forgetDeleted() { deleted = nil }
    public func dismissProblem() { if canChange { problem = nil } }

    private func change(_ id: UUID, _ edit: (inout Habit) -> Void) {
        guard let index = habits.firstIndex(where: { $0.id == id }) else { return }
        var habits = habits
        edit(&habits[index])
        save(habits)
    }

    /// Only what is saved is shown.
    @discardableResult private func save(_ habits: [Habit]) -> Bool {
        guard canChange else { return false }
        if let file {
            do {
                let encoder = JSONEncoder()
                encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
                try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
                try encoder.encode(Saved(habits: habits)).write(to: file, options: .atomic)
            } catch {
                problem = "Habits couldn’t be saved: \(error.localizedDescription)"
                return false
            }
        }
        self.habits = habits
        problem = nil
        return true
    }
}
