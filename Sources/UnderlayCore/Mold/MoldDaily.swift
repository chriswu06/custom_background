import Foundation

/// The Daily: the same five shapes for everyone on a date, from easy to hard, whatever the time zone, as each player's date turns at
/// their own midnight. The picks come from the date alone, so every copy of Underlay agrees without asking a server.
public enum MoldDaily {
    public static let count = 5
    /// Seconds for each shape.
    public static let seconds = 60
    /// The mix, in order: two easy, two medium and one hard.
    public static let mix: [MoldDifficulty] = [.easy, .easy, .medium, .medium, .hard]
    /// Each date's picks avoid the day before's, so the days are counted from here.
    static let firstDay = days(2026, 1, 1)

    /// The five shapes for a date given as `YYYY-MM-DD`. Until there are hard shapes, the hard one is another medium one.
    public static func shapes(for date: String) -> [MoldShapeID] {
        guard let day = day(date) else { return [] }
        var yesterday: Set<MoldShapeID> = []
        var picks: [MoldShapeID] = []
        for number in min(day, firstDay)...day {
            picks = pick(number, avoiding: yesterday)
            yesterday = Set(picks)
        }
        return picks
    }

    /// The number of a day, counted from 1970-01-01, for a date given as `YYYY-MM-DD`.
    static func day(_ date: String) -> Int? {
        let parts = date.split(separator: "-").compactMap { Int($0) }
        // Dates come from a file any program of the user's can write: a year far out would overflow the count.
        guard parts.count == 3, (1...9999).contains(parts[0]), (1...12).contains(parts[1]), (1...31).contains(parts[2]) else { return nil }
        return days(parts[0], parts[1], parts[2])
    }

    /// Days from 1970-01-01 to a date in the Gregorian calendar, in whole numbers.
    static func days(_ year: Int, _ month: Int, _ day: Int) -> Int {
        let y = month <= 2 ? year - 1 : year
        let era = (y >= 0 ? y : y - 399) / 400
        let yearOfEra = y - era * 400
        let dayOfYear = (153 * (month + (month > 2 ? -3 : 9)) + 2) / 5 + day - 1
        let dayOfEra = yearOfEra * 365 + yearOfEra / 4 - yearOfEra / 100 + dayOfYear
        return era * 146_097 + dayOfEra - 719_468
    }

    private static func pick(_ day: Int, avoiding yesterday: Set<MoldShapeID>) -> [MoldShapeID] {
        var random = SplitMix64(seed: UInt64(bitPattern: Int64(day)) &+ 0x4d6f_6c64)
        // Each difficulty's shapes shuffled, then those not in yesterday's Daily first.
        var pools: [MoldDifficulty: [MoldShapeID]] = [:]
        for difficulty in MoldDifficulty.allCases {
            var pool = MoldLibrary.shapes(difficulty)
            random.shuffle(&pool)
            pools[difficulty] = pool.filter { !yesterday.contains($0) } + pool.filter { yesterday.contains($0) }
        }
        var picks: [MoldShapeID] = []
        for difficulty in mix {
            // Harder first if this difficulty has run out, then easier.
            let order = [difficulty] + MoldDifficulty.allCases.filter { $0 > difficulty } + MoldDifficulty.allCases.filter { $0 < difficulty }.reversed()
            guard let from = order.first(where: { !(pools[$0] ?? []).isEmpty }) else { break }
            picks.append(pools[from]!.removeFirst())
        }
        return picks
    }
}

/// Random numbers that come out the same on every system for the same seed.
struct SplitMix64 {
    private var state: UInt64

    init(seed: UInt64) { state = seed }

    mutating func next() -> UInt64 {
        state &+= 0x9e37_79b9_7f4a_7c15
        var z = state
        z = (z ^ (z >> 30)) &* 0xbf58_476d_1ce4_e5b9
        z = (z ^ (z >> 27)) &* 0x94d0_49bb_1331_11eb
        return z ^ (z >> 31)
    }

    /// Fisher–Yates, with its own numbers rather than the system's.
    mutating func shuffle<T>(_ items: inout [T]) {
        guard items.count > 1 else { return }
        for i in stride(from: items.count - 1, to: 0, by: -1) {
            let j = Int(next() % UInt64(i + 1))
            items.swapAt(i, j)
        }
    }
}
