import Foundation

/// How long the rounds and breaks are, in minutes.
public struct FocusPlan: Codable, Equatable, Sendable {
    public var work = 25
    public var shortBreak = 5
    public var longBreak = 15
    /// A long break comes after this many rounds.
    public var cycle = 4
    /// What goes on by itself when the part before it ends.
    public var startsBreaks = true
    public var startsWork = false

    public init() {}

    var inRange: FocusPlan {
        func minutes(_ count: Int) -> Int { min(max(count, 1), 180) }
        var plan = self
        plan.work = minutes(work)
        plan.shortBreak = minutes(shortBreak)
        plan.longBreak = minutes(longBreak)
        plan.cycle = min(max(cycle, 1), 12)
        return plan
    }
}

/// Rounds of work with breaks in between. It only knows when a part ends, so it goes on while nothing looks at it.
public struct FocusTimer: Codable, Equatable, Sendable {
    public enum Phase: String, Codable, Sendable { case work, shortBreak, longBreak }

    public enum Run: Codable, Equatable, Sendable {
        case waiting
        case running(until: Date)
        case paused(left: TimeInterval)
    }

    /// Noticed later than this, the Mac was asleep or Underlay was closed, and the user is somewhere else by now.
    private static let lateness: TimeInterval = 60

    public private(set) var phase = Phase.work
    public private(set) var run = Run.waiting
    /// Over since the last long break, finished or skipped.
    public private(set) var rounds = 0

    public init() {}

    public func length(_ plan: FocusPlan) -> TimeInterval {
        switch phase {
        case .work: Double(plan.work) * 60
        case .shortBreak: Double(plan.shortBreak) * 60
        case .longBreak: Double(plan.longBreak) * 60
        }
    }

    public func left(at now: Date, _ plan: FocusPlan) -> TimeInterval {
        switch run {
        case .waiting: length(plan)
        case .running(let until): max(0, until.timeIntervalSince(now))
        case .paused(let left): left
        }
    }

    public var isRunning: Bool {
        if case .running = run { true } else { false }
    }

    /// Whether the user wants no distraction now.
    public func isFocusing(at now: Date) -> Bool {
        guard phase == .work, case .running(let until) = run else { return false }
        return now < until
    }

    public mutating func start(at now: Date, _ plan: FocusPlan) {
        if !isRunning { run = .running(until: now + left(at: now, plan)) }
    }

    public mutating func pause(at now: Date) {
        // Past its end it isn't paused any more; `update` ends it.
        if case .running(let until) = run, until > now { run = .paused(left: until.timeIntervalSince(now)) }
    }

    /// Goes on with what comes next.
    public mutating func skip(at now: Date, _ plan: FocusPlan) {
        if phase == .work { rounds += 1 }
        advance(plan)
        run = .running(until: now + length(plan))
    }

    public mutating func end() { self = FocusTimer() }

    /// Returns what has just ended, if anything.
    public mutating func update(at now: Date, _ plan: FocusPlan) -> Phase? {
        guard case .running(let until) = run, now >= until else { return nil }
        let ended = phase
        if ended == .work { rounds += 1 }
        advance(plan)
        let goesOn = ended == .work ? plan.startsBreaks : plan.startsWork
        run = goesOn && now.timeIntervalSince(until) <= Self.lateness ? .running(until: now + length(plan)) : .waiting
        return ended
    }

    private mutating func advance(_ plan: FocusPlan) {
        switch phase {
        case .work: phase = rounds >= plan.cycle ? .longBreak : .shortBreak
        case .shortBreak: phase = .work
        case .longBreak:
            phase = .work
            rounds = 0
        }
    }
}
