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

/// The wheel's keys being held down, until they are released over a slice.
public struct WheelHold: Sendable {
    /// A shorter press is a tap, which leaves the wheel open.
    private static let tapTime = 0.25
    /// The wheel may open with the pointer on a slice, which is no choice yet.
    private static let distance: CGFloat = 10

    private let start: CGPoint
    private let pressedAt: TimeInterval
    private var pointer: CGPoint
    private var hasMoved = false

    public init(at point: CGPoint, time: TimeInterval) {
        start = point
        pointer = point
        pressedAt = time
    }

    public mutating func move(to point: CGPoint) {
        pointer = point
        if hypot(point.x - start.x, point.y - start.y) >= Self.distance { hasMoved = true }
    }

    /// What the pointer chooses on a wheel around `center`, both measured on the screen, with y going up. On the wheel that is
    /// the slice under the pointer. Beside it, it is the direction the pointer went, so that a flick works from anywhere.
    public func slice(of layout: TabWheelLayout, around center: CGPoint) -> Int? {
        guard hasMoved else { return nil }
        let place = CGPoint(x: pointer.x - center.x, y: center.y - pointer.y)
        if hypot(place.x, place.y) <= TabWheelLayout.diameter / 2 { return layout.slice(at: place) }
        return layout.slice(at: CGPoint(x: pointer.x - start.x, y: start.y - pointer.y), reachesOut: true)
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
