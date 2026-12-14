import CoreGraphics
import Foundation

/// Where the slices are: a ring around a middle that belongs to none. Points are measured from the wheel's center, with y
/// going down.
public struct TabWheelLayout: Equatable, Sendable {
    public static let diameter: CGFloat = 340
    public static let middle: CGFloat = 124

    public let count: Int

    public init(count: Int) { self.count = count }

    /// Degrees that each slice takes.
    public var width: Double { 360 / Double(max(count, 1)) }

    /// `reachesOut` is for a direction rather than a place: everything beyond the rim belongs to the slice before it.
    public func slice(at point: CGPoint, reachesOut: Bool = false) -> Int? {
        let distance = hypot(point.x, point.y)
        guard count > 0, distance >= Self.middle / 2, reachesOut || distance <= Self.diameter / 2 else { return nil }
        let degrees = atan2(point.x, -point.y) * 180 / .pi
        return Int(((degrees + 360 + width / 2) / width).rounded(.down)) % count
    }

    /// The middle of a slice. The first is at the top and the others follow clockwise.
    public func center(of index: Int) -> CGPoint { point(index, at: (Self.diameter + Self.middle) / 4) }

    /// Near the rim, where a slice's number is.
    public func rim(of index: Int) -> CGPoint { point(index, at: Self.diameter / 2 - 16) }

    private func point(_ index: Int, at distance: CGFloat) -> CGPoint {
        let angle = Double(index) * width * .pi / 180
        return CGPoint(x: distance * sin(angle), y: -distance * cos(angle))
    }
}

/// `size` with `point` in its middle, moved in from the screen's edges where needed.
public func placed(_ size: CGSize, around point: CGPoint, in screen: CGRect) -> CGRect {
    func start(_ middle: CGFloat, _ length: CGFloat, _ range: ClosedRange<CGFloat>) -> CGFloat {
        max(min(middle - length / 2, range.upperBound - length), range.lowerBound)
    }
    return CGRect(x: start(point.x, size.width, screen.minX...screen.maxX), y: start(point.y, size.height, screen.minY...screen.maxY),
                  width: size.width, height: size.height)
}

/// The wheel's keys being held down, until they are released over a slice.
public struct WheelHold: Sendable {
    /// A shorter press is a tap, which leaves the wheel open.
    private static let tapTime = 0.25
    /// Near the edge of the screen the wheel opens with the pointer on a slice, which is no choice yet.
    private static let distance: CGFloat = 10

    private let start: CGPoint
    private let pressedAt: TimeInterval
    public private(set) var hasMoved = false

    public init(at point: CGPoint, time: TimeInterval) {
        start = point
        pressedAt = time
    }

    public mutating func move(to point: CGPoint) {
        if hypot(point.x - start.x, point.y - start.y) >= Self.distance { hasMoved = true }
    }

    /// Whether releasing the keys now chooses what the pointer is on.
    public func chooses(at time: TimeInterval) -> Bool { hasMoved && time - pressedAt >= Self.tapTime }
}

/// 1 to 8 for the number keys, above the letters or on the number pad. By their place, as on some keyboards the row
/// needs Shift, and with ⌥ held it types other characters.
public func wheelNumber(keyCode: UInt16) -> Int? {
    let row: [UInt16] = [18, 19, 20, 21, 23, 22, 26, 28], pad: [UInt16] = [83, 84, 85, 86, 87, 88, 89, 91]
    return (row.firstIndex(of: keyCode) ?? pad.firstIndex(of: keyCode)).map { $0 + 1 }
}
