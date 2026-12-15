import Foundation

/// The few small things that rest on the top edge of Underlay's window in Front: snow in winter, blossoms in spring, drops of dew in
/// summer, leaves in fall. They stand still, keep clear of the round corners and of each other, and are the same each time for the
/// same width, so they don't jump about while the window is resized.
public struct WindowRim: Sendable {
    public struct Piece: Equatable, Sendable {
        /// The middle, from the window's left edge.
        public var x: Double
        /// From one end to the other.
        public var width: Double
        /// How far it rises above the edge.
        public var height: Double
        /// Radians, for leaves; 0 for the rest.
        public var tilt: Double
        /// From 0 to 1, for colors and small differences.
        public var variety: Double
    }

    /// The room above the glass that the pieces rise into.
    public static let rise = 7.0
    /// How far they may hang down over the glass, like icicles.
    public static let hang = 5.0

    public let season: Season
    public let width: Double
    /// The radius of the window's round corners; nothing lies on them.
    public let corner: Double

    public init(season: Season, width: Double, corner: Double) {
        self.season = season
        self.width = max(width, 0)
        self.corner = max(corner, 0)
    }

    /// One piece in every stretch of about this many points.
    private var spacing: Double {
        switch season {
        case .winter: 150
        case .spring: 190
        case .summer: 170
        case .fall: 160
        }
    }

    private var sizes: (width: ClosedRange<Double>, height: ClosedRange<Double>) {
        switch season {
        case .winter: (20...46, 2.6...5.4)
        case .spring: (6.5...8.5, 5.5...7)
        case .summer: (3.8...6, 3.2...4.8)
        case .fall: (8...11, 3...4)
        }
    }

    public var pieces: [Piece] {
        let start = corner + 10, end = width - corner - 10
        guard end - start > sizes.width.upperBound else { return [] }
        let count = max(1, Int((end - start) / spacing))
        let stretch = (end - start) / Double(count), kind = Season.allCases.firstIndex(of: season) ?? 0
        return (0..<count).map { index in
            let part = { (seed: Int) in SeasonScene.random(index, seed, kind) }
            let width = Self.mix(sizes.width, part(1)), room = max(0, stretch - width - 8)
            let tilt = season == .fall ? (part(4) - 0.5) * 0.7 : 0
            return Piece(x: start + Double(index) * stretch + 4 + width / 2 + room * part(2), width: width,
                         height: Self.mix(sizes.height, part(3)), tilt: tilt, variety: part(5))
        }
    }

    private static func mix(_ range: ClosedRange<Double>, _ part: Double) -> Double {
        range.lowerBound + (range.upperBound - range.lowerBound) * part
    }
}
