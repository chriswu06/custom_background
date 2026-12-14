import Foundation
import Observation

public struct UsedApp: Equatable, Sendable {
    /// Its bundle identifier, or its name if it has none.
    public let id: String
    public let name: String

    public init(id: String, name: String) {
        self.id = id
        self.name = name
    }
}

/// How long each app was in front, today and yesterday. Someone else looks which app that is and calls `sample`.
@MainActor @Observable
public final class ScreenTimeModel {
    public struct Use: Equatable, Identifiable, Sendable {
        public let app: UsedApp
        public let seconds: Double
        public var id: String { app.id }
    }

    private struct Saved: Codable {
        /// Seconds by app, by day as `YYYY-MM-DD`.
        var days: [String: [String: Double]] = [:]
        var names: [String: String] = [:]
    }

    /// Longer than this between two looks, the Mac slept.
    private static let longestGap: TimeInterval = 60

    /// Whether the user wants it. The file is there exactly while they do.
    public private(set) var isOn = false
    private var saved = Saved()
    private var today = ""

    /// Nil for the demo, which saves nothing.
    @ObservationIgnored private let file: URL?
    @ObservationIgnored private let calendar: () -> Calendar
    @ObservationIgnored private let now: () -> Date
    @ObservationIgnored private var last: (app: UsedApp?, date: Date)?
    @ObservationIgnored private var lastSave = Date.distantPast

    public init(file: URL?, calendar: @escaping () -> Calendar, now: @escaping () -> Date = { .now }) {
        self.file = file
        self.calendar = calendar
        self.now = now
        today = day(now())
        guard let file, let data = try? Data(contentsOf: file) else { return }
        isOn = true
        // Two days of numbers: if they can't be read, counting starts anew.
        saved = (try? JSONDecoder().decode(Saved.self, from: data)) ?? Saved()
    }

    // MARK: What to show

    /// The apps of today, the longest first. Those under a minute are left out.
    public var apps: [Use] {
        (saved.days[today] ?? [:]).filter { $0.value >= 60 }
            .map { Use(app: UsedApp(id: $0.key, name: saved.names[$0.key] ?? $0.key), seconds: $0.value) }
            .sorted { ($1.seconds, $0.app.name) < ($0.seconds, $1.app.name) }
    }

    public var total: Double { sum(today) }
    public var yesterday: Double { sum(dayBefore) }

    private func sum(_ day: String) -> Double { (saved.days[day] ?? [:]).values.reduce(0, +) }

    /// Such as "2 h 15 min".
    public static func text(_ seconds: Double) -> String {
        let minutes = Int(seconds) / 60
        return switch (minutes / 60, minutes % 60) {
        case (0, let minutes): "\(minutes) min"
        case (let hours, 0): "\(hours) h"
        case (let hours, let minutes): "\(hours) h \(minutes) min"
        }
    }

    // MARK: Counting

    /// This app is in front now; nil while nobody is there. The time since the last call belongs to the app of that call.
    public func sample(_ app: UsedApp?) {
        guard isOn else { return }
        let now = now()
        defer { last = (app, now) }
        let day = day(now)
        if day != today { today = day }
        if let last, let used = last.app {
            let gap = now.timeIntervalSince(last.date)
            if gap > 0, gap <= Self.longestGap {
                let midnight = calendar().startOfDay(for: now)
                let before = max(0, midnight.timeIntervalSince(last.date))
                if before > 0 { saved.days[self.day(last.date), default: [:]][used.id, default: 0] += before }
                saved.days[today, default: [:]][used.id, default: 0] += gap - before
                if saved.names[used.id] != used.name { saved.names[used.id] = used.name }
            }
        }
        if abs(now.timeIntervalSince(lastSave)) >= 60 { save() }
    }

    /// The user wants it.
    public func start() {
        guard !isOn else { return }
        isOn = true
        save()
    }

    /// Ends it and deletes what was counted.
    public func stop() {
        isOn = false
        (saved, last) = (Saved(), nil)
        if let file { try? FileManager.default.removeItem(at: file) }
    }

    /// Nothing is counted until the next `sample`.
    public func pause() {
        last = nil
        save()
    }

    public func save() {
        guard isOn else { return }
        lastSave = now()
        saved.days = saved.days.filter { [today, dayBefore].contains($0.key) }
        saved.names = saved.names.filter { name in saved.days.values.contains { $0[name.key] != nil } }
        guard let file, let data = try? JSONEncoder().encode(saved) else { return }
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: file, options: .atomic)
    }

    private func day(_ date: Date) -> String { taskDate(date, in: calendar()) }
    private var dayBefore: String { day(calendar().date(byAdding: .day, value: -1, to: now()) ?? now()) }
}
