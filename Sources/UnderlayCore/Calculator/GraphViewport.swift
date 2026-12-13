import CoreGraphics
import Foundation

/// The part of the plane the graph shows. It does not depend on the graph's size, so that resizing
/// uncovers more instead of stretching.
public struct GraphViewport: Equatable, Codable, Sendable {
    public enum Axes: Sendable {
        case both, x, y
    }

    public var center: GraphPoint
    public private(set) var unitsPerPointX: Double
    public private(set) var unitsPerPointY: Double

    /// 40 points are one unit on both axes.
    public static let home = GraphViewport(center: GraphPoint(x: 0, y: 0), unitsPerPointX: 0.025, unitsPerPointY: 0.025)

    public init(center: GraphPoint, unitsPerPointX: Double, unitsPerPointY: Double) {
        self.center = center
        self.unitsPerPointX = unitsPerPointX
        self.unitsPerPointY = unitsPerPointY
    }

    /// False for a view that was stored damaged.
    public var isValid: Bool {
        abs(center.x) <= Self.farthest && abs(center.y) <= Self.farthest
            && Self.scales.contains(unitsPerPointX) && Self.scales.contains(unitsPerPointY)
    }

    private static let farthest = 1e15
    private static let scales = 1e-15...1e13

    // MARK: Positions

    /// From the top left of a graph of this size.
    public func position(of point: GraphPoint, in size: CGSize) -> CGPoint {
        CGPoint(x: size.width / 2 + (point.x - center.x) / unitsPerPointX,
                y: size.height / 2 - (point.y - center.y) / unitsPerPointY)
    }

    public func point(at position: CGPoint, in size: CGSize) -> GraphPoint {
        GraphPoint(x: center.x + (position.x - size.width / 2) * unitsPerPointX,
                   y: center.y - (position.y - size.height / 2) * unitsPerPointY)
    }

    public func xRange(in size: CGSize) -> ClosedRange<Double> {
        let half = max(0, size.width / 2 * unitsPerPointX)
        return (center.x - half)...(center.x + half)
    }

    public func yRange(in size: CGSize) -> ClosedRange<Double> {
        let half = max(0, size.height / 2 * unitsPerPointY)
        return (center.y - half)...(center.y + half)
    }

    // MARK: Moving

    /// Moves the plane by a distance on screen, y downward.
    public mutating func pan(by distance: CGSize) {
        center.x = Self.limited(center.x - distance.width * unitsPerPointX)
        center.y = Self.limited(center.y + distance.height * unitsPerPointY)
    }

    /// A factor above 1 shows less of the plane, larger. The point at `position` stays where it is.
    public mutating func zoom(by factor: Double, axes: Axes, around position: CGPoint, in size: CGSize) {
        guard factor.isFinite, factor > 0 else { return }
        let fixed = point(at: position, in: size)
        if axes != .y {
            unitsPerPointX = Self.scale(unitsPerPointX / factor, near: fixed.x)
            center.x = Self.limited(fixed.x - (position.x - size.width / 2) * unitsPerPointX)
        }
        if axes != .x {
            unitsPerPointY = Self.scale(unitsPerPointY / factor, near: fixed.y)
            center.y = Self.limited(fixed.y + (position.y - size.height / 2) * unitsPerPointY)
        }
    }

    /// Far from 0 the numbers have fewer decimals left, so zooming ends earlier there.
    private static func scale(_ value: Double, near position: Double) -> Double {
        min(max(value, scales.lowerBound, abs(position) * 1e-13), scales.upperBound)
    }

    private static func limited(_ value: Double) -> Double { min(max(value, -farthest), farthest) }
}

/// Where the grid lines of one axis are.
public struct GridScale: Equatable, Sendable {
    /// The distance between lines with a label: 1, 2 or 5 times a power of ten.
    public let step: Double
    /// How many parts the thin lines between them make.
    public let parts: Int
    private let exponent: Int

    /// Labels stay readable next to each other.
    static let minimumSpacing = 70.0

    public init(unitsPerPoint: Double) {
        let target = unitsPerPoint * Self.minimumSpacing
        var exponent = Int(floor(log10(target)))
        var digit = target / pow(10, Double(exponent))
        digit = digit <= 1.0000001 ? 1 : digit <= 2.0000001 ? 2 : digit <= 5.0000001 ? 5 : 10
        if digit == 10 { (digit, exponent) = (1, exponent + 1) }
        self.exponent = exponent
        // Dividing is exact where multiplying by 0.001 is not.
        step = exponent < 0 ? digit / pow(10, Double(-exponent)) : digit * pow(10, Double(exponent))
        parts = digit == 2 ? 4 : 5
    }

    /// The labeled lines in `range`.
    public func lines(in range: ClosedRange<Double>) -> [Double] { multiples(of: step, in: range) }

    /// The labeled and the thin ones.
    public func allLines(in range: ClosedRange<Double>) -> [Double] { multiples(of: step / Double(parts), in: range) }

    private func multiples(of step: Double, in range: ClosedRange<Double>) -> [Double] {
        let first = (range.lowerBound / step).rounded(.up), last = (range.upperBound / step).rounded(.down)
        guard first.isFinite, last.isFinite, first <= last, last - first < 2000 else { return [] }
        return (0...Int(last - first)).map { (first + Double($0)) * step }
    }

    public func label(_ value: Double) -> String {
        guard abs(value) > step / 2 else { return "0" }
        let size = abs(value)
        if size < 1e-5 || size >= 1e15 || (size >= 1e7 && step >= 1e5) {
            return NumberText.scientific(value, decimals: max(0, Int(floor(log10(size) + 1e-9)) - exponent))
        }
        return NumberText.plain(value, decimals: max(0, -exponent))
    }
}
