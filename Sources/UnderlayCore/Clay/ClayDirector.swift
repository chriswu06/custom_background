import Foundation

/// The things Clay does now and then by himself. Each is a trigger of the same name in the state machine `Clay`.
public enum ClayIdle: String, CaseIterable, Sendable {
    /// Pushes his glasses back up his nose. The most common.
    case glasses
    /// Ducks below the edge and peeks back out, paws on the edge. Also how he comes back after being away.
    case peek
    case stretch
    /// Mostly in the evening.
    case yawn
}

/// When Clay blinks and which idle comes next: often enough to feel alive, never on a beat, and never the same twice in a row.
/// docs/clay-animation-guide.md gives the animator the same numbers.
public struct ClayDirector: Sendable {
    /// Seconds between blinks.
    public static let blinkGap: ClosedRange<Double> = 2.5...6.5
    /// How often a blink is two quick ones.
    public static let doubleBlinkChance = 0.15
    /// Seconds between idles.
    public static let idleGap: ClosedRange<Double> = 35...90
    /// Seconds before the same idle may come again, for the big ones.
    public static let cooldown: [ClayIdle: Double] = [.stretch: 600, .yawn: 300]
    /// Seconds without a key or the pointer moving before Clay dozes off.
    public static let dozeAfter: Double = 300
    /// Seconds away after which he comes back with a peek.
    public static let peekAfterAway: Double = 60

    private var random: ClayRandom
    private var last: ClayIdle?
    private var played: [ClayIdle: Date] = [:]

    public init(seed: UInt64 = .random(in: .min ... .max)) {
        random = ClayRandom(seed: seed)
    }

    /// Seconds until the next blink, and whether it is a double one.
    public mutating func nextBlink() -> (after: Double, isDouble: Bool) {
        (Double.random(in: Self.blinkGap, using: &random), Double.random(in: 0..<1, using: &random) < Self.doubleBlinkChance)
    }

    /// Seconds until the next idle.
    public mutating func nextIdleGap() -> Double { Double.random(in: Self.idleGap, using: &random) }

    /// The idle to play at `date`, which is then counted as played.
    public mutating func pickIdle(at date: Date, calendar: Calendar) -> ClayIdle {
        let hour = calendar.component(.hour, from: date)
        let isEvening = hour >= 21 || hour < 6
        let weights: [(ClayIdle, Double)] = ClayIdle.allCases.map { idle in
            guard idle != last else { return (idle, 0) }
            if let wait = Self.cooldown[idle], let then = played[idle], date.timeIntervalSince(then) < wait { return (idle, 0) }
            let weight: Double = switch idle {
            case .glasses: 4
            case .peek: 2
            case .stretch: 2
            case .yawn: isEvening ? 3 : 0.5
            }
            return (idle, weight)
        }
        let total = weights.reduce(0) { $0 + $1.1 }
        // Everything else is cooling down: glasses are always fine.
        var pick = ClayIdle.glasses
        if total > 0 {
            var roll = Double.random(in: 0..<total, using: &random)
            for (idle, weight) in weights where weight > 0 {
                if roll < weight { pick = idle; break }
                roll -= weight
            }
        }
        last = pick
        played[pick] = date
        return pick
    }

    public static func isDozing(secondsSinceInput: Double) -> Bool { secondsSinceInput >= dozeAfter }

    /// What Clay does on coming back into view after `away` seconds: a peek after a while, nothing after a moment.
    public static func greeting(afterAway away: Double) -> ClayIdle? { away >= peekAfterAway ? .peek : nil }
}

/// SplitMix64: the same seed, the same Clay, which the tests need.
public struct ClayRandom: RandomNumberGenerator, Sendable {
    private var state: UInt64
    public init(seed: UInt64) { state = seed }
    public mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}
