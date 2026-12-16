import Foundation
import Observation

/// One shape being sculpted: the target, the clay and every stroke so far, which give the clay again from the starting ball.
public struct MoldRound: Sendable {
    public let shape: MoldShapeID
    public let target: MoldGrid
    public private(set) var clay: MoldGrid
    public private(set) var strokes: [MoldStroke] = []
    /// Seconds to sculpt in, or nil for no limit.
    public let limit: Int?
    public let started: Date

    public init(shape: MoldShapeID, limit: Int?, started: Date) {
        self.shape = shape
        (target, clay) = Self.start(shape)
        self.limit = limit
        self.started = started
    }

    /// A shape's target and the lump it starts from: the same amount of clay as the target holds, so the shape can be matched
    /// without adding or taking clay away. Made once for each shape, as they never change.
    private static func start(_ shape: MoldShapeID) -> (target: MoldGrid, lump: MoldGrid) {
        let target = shape.target
        lumps.lock.lock()
        defer { lumps.lock.unlock() }
        if let lump = lumps.made[shape] { return (target, lump) }
        let lump = MoldGrid.lump(volume: target.volume)
        lumps.made[shape] = lump
        return (target, lump)
    }

    private final class Lumps: @unchecked Sendable {
        let lock = NSLock()
        var made: [MoldShapeID: MoldGrid] = [:]
    }

    private static let lumps = Lumps()

    public mutating func apply(_ stroke: MoldStroke) {
        clay.apply(stroke)
        strokes.append(stroke)
    }

    /// Seconds left at a moment, or nil without a limit.
    public func timeLeft(at now: Date) -> Double? {
        limit.map { max(0, Double($0) - now.timeIntervalSince(started)) }
    }

    public var score: MoldScore { MoldScore(clay: clay, target: target) }
}

/// How a shape went: the score's two parts, the weights it was counted with and the seconds left, which only break ties.
public struct MoldResult: Codable, Equatable, Sendable {
    public var shape: MoldShapeID
    public var score: MoldScore
    public var weights: MoldWeights
    public var timeLeft: Double

    public init(shape: MoldShapeID, score: MoldScore, weights: MoldWeights = .start, timeLeft: Double = 0) {
        self.shape = shape
        self.score = score
        self.weights = weights
        self.timeLeft = timeLeft
    }

    public var points: Int { score.points(weights) }

    /// A shape left unfinished: when Underlay quit during it.
    static func abandoned(_ shape: MoldShapeID) -> MoldResult { MoldResult(shape: shape, score: MoldScore(shape: 0, outline: 0)) }
}

/// A date's Daily: its shapes and how each one begun went.
public struct MoldDailyResult: Codable, Equatable, Sendable {
    public var shapes: [MoldShapeID]
    /// One for each shape begun, in order. A shape counts 0 from the moment it begins until it is finished, so quitting Underlay
    /// during one doesn't give it another try.
    public var results: [MoldResult] = []

    public init(shapes: [MoldShapeID]) { self.shapes = shapes }

    public var isDone: Bool { results.count >= shapes.count }
    public var points: Int { results.reduce(0) { $0 + $1.points } }
    public var possible: Int { 100 * shapes.count }
    /// The shape to play next, if any is left.
    public var next: MoldShapeID? { isDone ? nil : shapes[results.count] }
}

/// What is saved: the Dailies by date and the best score of each shape in Endless.
public struct MoldRecords: Codable, Equatable, Sendable {
    public var version = 1
    public var daily: [String: MoldDailyResult] = [:]
    /// By the shape's name.
    public var endlessBest: [String: Int] = [:]

    public init() {}

    /// Finished Dailies in a row up to `today`, or up to the day before while today's isn't finished.
    public func streak(today: String) -> Int {
        guard let todayNumber = MoldDaily.day(today) else { return 0 }
        let done = Set(daily.filter(\.value.isDone).keys.compactMap(MoldDaily.day))
        var day = done.contains(todayNumber) ? todayNumber : todayNumber - 1, count = 0
        while done.contains(day) {
            count += 1
            day -= 1
        }
        return count
    }

    public func best(_ shape: MoldShapeID) -> Int? { endlessBest[shape.rawValue] }
}

/// Mold without accounts: the Daily and Endless, played and saved on this Mac.
@MainActor @Observable
public final class MoldGame {
    public enum Mode: Equatable, Sendable {
        /// The Daily of a date, `YYYY-MM-DD`.
        case daily(String)
        case endless
    }

    public enum Phase: Equatable, Sendable {
        case home
        case playing
        /// The FINISH screen, for the shape just done.
        case finished(MoldResult)
    }

    public private(set) var phase: Phase = .home
    public private(set) var mode: Mode = .endless
    public private(set) var round: MoldRound?
    /// Goes up with each change to the clay, for drawing it again.
    public private(set) var clayChanges = 0
    public private(set) var records = MoldRecords()
    /// Today as `YYYY-MM-DD`.
    public private(set) var today = ""
    public private(set) var problem: String?
    /// False if there is a file that can't be read, which a change would overwrite.
    public private(set) var canSave = true

    /// Nil for the demo, which saves nothing.
    @ObservationIgnored private let file: URL?
    @ObservationIgnored private let calendar: () -> Calendar
    @ObservationIgnored private let now: () -> Date
    @ObservationIgnored private var random = SystemRandomNumberGenerator()

    public init(file: URL?, calendar: @escaping () -> Calendar, now: @escaping () -> Date = { .now }) {
        self.file = file
        self.calendar = calendar
        self.now = now
        checkDay()
        load()
    }

    // MARK: Days

    public func checkDay() {
        let today = taskDate(now(), in: calendar())
        if today != self.today { self.today = today }
    }

    /// Today's Daily, as far as it is played.
    public var todaysDaily: MoldDailyResult { records.daily[today] ?? MoldDailyResult(shapes: MoldDaily.shapes(for: today)) }

    public var streak: Int { records.streak(today: today) }

    // MARK: Playing

    /// Begins today's Daily, or its next shape. Nothing happens once it is finished.
    public func startDaily() {
        guard phase != .playing else { return }
        checkDay()
        var daily = todaysDaily
        guard let shape = daily.next else { return }
        // Counted as 0 until finished.
        daily.results.append(.abandoned(shape))
        var records = records
        records.daily[today] = daily
        guard save(records) else { return }
        begin(shape, limit: MoldDaily.seconds, mode: .daily(today))
    }

    /// Begins a shape in Endless: the one given, or another one at random.
    public func startEndless(_ shape: MoldShapeID? = nil) {
        guard phase != .playing else { return }
        let others = MoldLibrary.shapes.filter { $0 != round?.shape }
        let shape = shape ?? others.randomElement(using: &random) ?? .ball
        begin(shape, limit: nil, mode: .endless)
    }

    private func begin(_ shape: MoldShapeID, limit: Int?, mode: Mode) {
        self.mode = mode
        round = MoldRound(shape: shape, limit: limit, started: now())
        clayChanges += 1
        phase = .playing
    }

    public func apply(_ stroke: MoldStroke) {
        guard phase == .playing, round != nil else { return }
        if isOutOfTime { return finish() }
        round?.apply(stroke)
        clayChanges += 1
    }

    /// Seconds left in a timed shape, or nil.
    public var timeLeft: Double? { round?.timeLeft(at: now()) }

    private var isOutOfTime: Bool { timeLeft.map { $0 <= 0 } ?? false }

    /// Call it every so often while a shape is timed: ends it when the time is up.
    public func tick() {
        if phase == .playing, isOutOfTime { finish() }
    }

    /// Done: the clay is scored as it is.
    public func finish() {
        guard phase == .playing, let round else { return }
        let result = MoldResult(shape: round.shape, score: round.score, timeLeft: round.timeLeft(at: now()) ?? 0)
        var records = records
        switch mode {
        case .daily(let date):
            if var daily = records.daily[date], let index = daily.results.indices.last, daily.results[index].shape == round.shape {
                daily.results[index] = result
                records.daily[date] = daily
            }
        case .endless:
            let key = round.shape.rawValue
            records.endlessBest[key] = max(records.endlessBest[key] ?? 0, result.points)
        }
        save(records)
        phase = .finished(result)
    }

    /// The Daily that the shape just finished belongs to.
    public var currentDaily: MoldDailyResult? {
        guard case .daily(let date) = mode else { return nil }
        return records.daily[date]
    }

    /// Back to the start page. A Daily's shape left this way counts as it is, as when its time runs out.
    public func goHome() {
        if phase == .playing, case .daily = mode { finish() }
        phase = .home
        round = nil
        clayChanges += 1
    }

    public func dismissProblem() { if canSave { problem = nil } }

    // MARK: Saving

    private func load() {
        guard let file, FileManager.default.fileExists(atPath: file.path(percentEncoded: false)) else { return }
        if let saved = try? JSONDecoder().decode(MoldRecords.self, from: Data(contentsOf: file)), saved.version == 1 {
            records = saved
        } else {
            canSave = false
            problem = "\((file.path(percentEncoded: false) as NSString).abbreviatingWithTildeInPath) can’t be read. It is left as it is, and Daily results can’t be saved until it is repaired or moved away."
        }
    }

    /// Only what is saved is kept.
    @discardableResult private func save(_ records: MoldRecords) -> Bool {
        guard canSave else { return false }
        if let file {
            do {
                let encoder = JSONEncoder()
                encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
                try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
                try encoder.encode(records).write(to: file, options: .atomic)
            } catch {
                problem = "Mold couldn’t save: \(error.localizedDescription)"
                return false
            }
        }
        self.records = records
        problem = nil
        return true
    }
}
