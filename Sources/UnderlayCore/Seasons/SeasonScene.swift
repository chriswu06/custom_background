import Foundation

/// Where the moving things of a seasonal scene are. Everything follows from the time alone, in seconds since the scene
/// began, so a scene can stop, go on or stand still at any moment. `y` counts from the top.
public struct SeasonScene: Sendable {
    public struct Piece: Equatable, Sendable {
        public var x, y, angle, opacity: Double
        /// From 0 to 1, for sizes and colors. It belongs to this fall only.
        public var variety: Double
    }

    public enum Drop: Equatable, Sendable {
        case falling(x: Double, y: Double)
        /// `progress` goes from 0 to 1 while the ring spreads.
        case ring(x: Double, progress: Double)
    }

    public struct Roll: Equatable, Sendable {
        public var x, radius, angle: Double
    }

    public let width, height: Double

    public init(width: Double, height: Double) {
        self.width = max(width, 0)
        self.height = max(height, 0)
    }

    /// A time at which everything has grown and nothing rolls, for a scene that doesn't move.
    public static let still = 200.0

    /// Snowflakes or leaves, each falling through the whole height in its own time.
    public func falling(count: Int, duration: ClosedRange<Double>, sway: Double, at time: Double) -> [Piece] {
        (0..<count).map { index in
            let seconds = Self.mix(duration, Self.random(index, 0))
            let (turn, progress) = Self.cycle(time + Self.random(index, 1) * seconds, seconds)
            let swing = min(sway, width / 2), variety = Self.random(index, turn, 2), phase = variety * 2 * .pi
            let wave = sin(progress * 2 * .pi + phase)
            return Piece(x: swing + Self.random(index, turn, 3) * (width - 2 * swing) + wave * swing,
                         y: progress * height, angle: phase + progress * 3 + wave * 0.6,
                         opacity: min(progress * 8, (1 - progress) * 5, 1), variety: variety)
        }
    }

    /// Drops that fall to `ground`, and the rings where they land.
    public func rain(count: Int, ground: Double, at time: Double) -> [Drop] {
        (0..<count).compactMap { index in
            let seconds = Self.mix(1.8...3, Self.random(index, 10))
            let (turn, progress) = Self.cycle(time + Self.random(index, 11) * seconds, seconds)
            let x = Self.random(index, turn, 12) * width
            if progress < 0.4 { return .falling(x: x, y: progress / 0.4 * ground) }
            return progress < 0.8 ? .ring(x: x, progress: (progress - 0.4) / 0.4) : nil
        }
    }

    /// Seconds from one rolling thing to the next.
    public static let rollPause = 75.0
    private static let rollDuration = 10.0

    /// Something that rolls across now and then, from either side, and gets bigger on the way if `radius` is a range.
    public func roll(radius: ClosedRange<Double>, at time: Double) -> Roll? {
        let (turn, progress) = Self.cycle(time, Self.rollPause)
        let part = (progress * Self.rollPause - (Self.rollPause - Self.rollDuration - 2)) / Self.rollDuration
        guard (0..<1).contains(part) else { return nil }
        let margin = radius.upperBound + 1, way = part * (width + 2 * margin)
        let isLeftward = Self.random(turn, 20) < 0.5
        let angle = way / ((radius.lowerBound + radius.upperBound) / 2)
        return Roll(x: isLeftward ? width + margin - way : way - margin, radius: Self.mix(radius, part), angle: isLeftward ? -angle : angle)
    }

    /// How far a plant has grown, from 0 to 1. Each starts at a time of its own.
    public static func growth(_ index: Int, at time: Double) -> Double {
        let part = min(max((time - random(index, 30) * 40) / 30, 0), 1)
        return part * part * (3 - 2 * part)
    }

    /// How big a pile of leaves is, from 0 to 1. It grows for some minutes, then the wind takes it.
    public static func pile(_ index: Int, at time: Double) -> Double {
        let seconds = 260 + 25 * Double(index)
        let passed = cycle(time, seconds).progress * seconds
        return min(passed / (seconds * 0.7), (seconds - passed) / 4, 1)
    }

    // MARK: Chance that is the same every time

    private static func cycle(_ time: Double, _ seconds: Double) -> (turn: Int, progress: Double) {
        let turns = time / seconds, whole = turns.rounded(.down)
        return (Int(whole), turns - whole)
    }

    private static func mix(_ range: ClosedRange<Double>, _ part: Double) -> Double {
        range.lowerBound + (range.upperBound - range.lowerBound) * part
    }

    /// From 0 to 1, always the same for the same numbers.
    public static func random(_ seeds: Int...) -> Double {
        var hash: UInt64 = 0
        for seed in seeds {
            hash = (hash ^ UInt64(bitPattern: Int64(seed))) &+ 0x9E37_79B9_7F4A_7C15
            hash = (hash ^ (hash >> 30)) &* 0xBF58_476D_1CE4_E5B9
            hash = (hash ^ (hash >> 27)) &* 0x94D0_49BB_1331_11EB
            hash ^= hash >> 31
        }
        return Double(hash >> 11) / Double(1 << 53)
    }
}
