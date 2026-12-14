import Foundation
import Observation

/// Runs the focus timer, whether or not its panel is open, and keeps things quiet during the work.
@MainActor @Observable
public final class FocusModel {
    public struct Day: Codable, Equatable, Sendable {
        var day = ""
        public var rounds = 0
        public var minutes = 0
    }

    private enum Key {
        static let plan = "focusPlan", timer = "focusTimer", day = "focusDay"
    }

    public private(set) var timer: FocusTimer { didSet { if timer != oldValue { save(timer, Key.timer) } } }
    public var plan: FocusPlan { didSet { if plan != oldValue { save(plan, Key.plan) } } }
    private var day: Day { didSet { save(day, Key.day) } }

    /// Nil for the demo, which saves nothing.
    @ObservationIgnored private let defaults: UserDefaults?
    @ObservationIgnored private let calendar: () -> Calendar
    @ObservationIgnored private let now: () -> Date
    /// Returns how many alerts were held back, when the quiet ends.
    @ObservationIgnored private let setQuiet: (Bool) -> Int
    @ObservationIgnored private let notify: (Notice) -> Void

    @ObservationIgnored private var isQuiet = false
    /// What ended before Underlay was opened is no news.
    @ObservationIgnored private var hasChecked = false
    @ObservationIgnored private var ticking: Task<Void, Never>?
    /// Keeps macOS from slowing the clock down while Underlay is in the background. The Mac may still sleep.
    @ObservationIgnored private var activity: (any NSObjectProtocol)?

    public init(defaults: UserDefaults?, calendar: @escaping () -> Calendar, now: @escaping () -> Date = { .now },
                setQuiet: @escaping (Bool) -> Int, notify: @escaping (Notice) -> Void) {
        self.defaults = defaults
        self.calendar = calendar
        self.now = now
        self.setQuiet = setQuiet
        self.notify = notify
        func read<Value: Decodable>(_ key: String) -> Value? {
            defaults?.data(forKey: key).flatMap { try? JSONDecoder().decode(Value.self, from: $0) }
        }
        plan = (read(Key.plan) ?? FocusPlan()).inRange
        timer = read(Key.timer) ?? FocusTimer()
        day = read(Key.day) ?? Day()
    }

    /// What was finished today.
    public var today: Day { day.day == name(of: now()) ? day : Day() }

    // MARK: Controls

    /// Starts, pauses, or goes on.
    public func toggle() {
        if timer.isRunning { timer.pause(at: now()) } else { timer.start(at: now(), plan) }
        follow()
    }

    public func skip() {
        timer.skip(at: now(), plan)
        follow()
    }

    public func end() {
        timer.end()
        follow()
    }

    /// Goes on with what was running when Underlay was closed.
    public func run() { follow() }

    /// The panel was turned off, or Underlay quits.
    public func shutDown() {
        stopTicking()
        quiet(false)
    }

    private func follow() {
        check()
        guard timer.isRunning else { return stopTicking() }
        guard ticking == nil else { return }
        activity = ProcessInfo.processInfo.beginActivity(options: .userInitiatedAllowingIdleSystemSleep, reason: "Focus timer")
        ticking = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                guard timer.isRunning else { return stopTicking() }
                // Not all at once, as the time that passes while the Mac sleeps isn't counted here.
                try? await Task.sleep(for: .seconds(min(timer.left(at: now(), plan) + 0.02, 5)))
                if !Task.isCancelled { check() }
            }
        }
    }

    private func stopTicking() {
        ticking?.cancel()
        ticking = nil
        if let activity { ProcessInfo.processInfo.endActivity(activity) }
        activity = nil
    }

    /// Looks whether a part has ended.
    func check() {
        let isNews = hasChecked
        hasChecked = true
        var until: Date?
        if case .running(let date) = timer.run { until = date }
        let ended = timer.update(at: now(), plan)
        if ended == .work, let until { count(until) }
        // The alert about the end of a round comes after the quiet, and the one about the next round before it.
        let focuses = timer.isFocusing(at: now())
        let held = focuses ? 0 : quiet(false)
        if let ended, isNews { announce(ended, held: held) }
        if focuses { quiet(true) }
    }

    @discardableResult private func quiet(_ quiet: Bool) -> Int {
        guard quiet != isQuiet else { return 0 }
        isQuiet = quiet
        return setQuiet(quiet)
    }

    // MARK: Telling

    private func announce(_ ended: FocusTimer.Phase, held: Int) {
        let title: String, body: String
        if ended == .work {
            title = "Round finished"
            let minutes = Self.minutes(Int(timer.length(plan) / 60))
            let pause = timer.isRunning ? "Take a break of \(minutes)." : "Time for a break of \(minutes)."
            body = switch held {
            case 0: pause
            case 1: pause + " 1 alert was held back and is under the bell."
            default: pause + " \(held) alerts were held back and are under the bell."
            }
        } else {
            title = "The break is over"
            body = timer.isRunning ? "Round \(timer.rounds + 1) has started." : "Start the next round when you are ready."
        }
        // Naming something in the panel makes it an alert while the panel is on screen, too.
        notify(Notice(id: "focus", kind: .focus, title: title, body: body, date: now(), target: .panel(.focus, item: "timer")))
    }

    public static func minutes(_ count: Int) -> String { count == 1 ? "1 minute" : "\(count) minutes" }

    private func count(_ date: Date) {
        let name = name(of: date)
        if day.day != name { day = Day(day: name) }
        day.rounds += 1
        day.minutes += plan.work
    }

    private func name(of date: Date) -> String {
        let parts = calendar().dateComponents([.year, .month, .day], from: date)
        return "\(parts.year ?? 0)-\(parts.month ?? 0)-\(parts.day ?? 0)"
    }

    private func save(_ value: some Encodable, _ key: String) { defaults?.set(try? JSONEncoder().encode(value), forKey: key) }
}
