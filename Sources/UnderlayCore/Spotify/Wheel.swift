import CoreGraphics
import Foundation

/// What can be pressed on the click wheel.
public enum WheelPart: CaseIterable, Sendable {
    case menu, previous, next, playPause, center
}

/// The wheel is a ring around a center button. Points have their origin at the top left.
public struct WheelGeometry: Equatable, Sendable {
    /// The size at which the ring and the center button are still 44 pt wide.
    public static let minDiameter: CGFloat = 148

    public let diameter: CGFloat

    public init(diameter: CGFloat) { self.diameter = diameter }

    public var centerDiameter: CGFloat { diameter * 0.36 }
    public var ringWidth: CGFloat { (diameter - centerDiameter) / 2 }

    public func part(at point: CGPoint) -> WheelPart? {
        let distance = distance(of: point)
        if distance <= centerDiameter / 2 { return .center }
        guard distance <= diameter / 2 else { return nil }
        return switch angle(of: point) {
        case 45..<135: .next
        case 135..<225: .playPause
        case 225..<315: .previous
        default: .menu
        }
    }

    /// Degrees clockwise from the top, from 0 up to 360.
    func angle(of point: CGPoint) -> Double {
        let degrees = atan2(point.x - diameter / 2, diameter / 2 - point.y) * 180 / .pi
        return degrees < 0 ? degrees + 360 : degrees
    }

    func distance(of point: CGPoint) -> CGFloat { hypot(point.x - diameter / 2, point.y - diameter / 2) }
}

/// Turns a drag around the wheel into steps.
public struct WheelTurn: Sendable {
    public static let degreesPerStep = 15.0

    private var lastAngle: Double
    /// How far the wheel has been turned since the last step.
    private var rest = 0.0

    public init(start: CGPoint, in geometry: WheelGeometry) { lastAngle = geometry.angle(of: start) }

    /// The steps made by dragging on to `point`; positive is clockwise.
    public mutating func move(to point: CGPoint, in geometry: WheelGeometry) -> Int {
        // Close to the middle a tiny movement is a large angle.
        guard geometry.distance(of: point) > geometry.centerDiameter / 4 else { return 0 }
        let angle = geometry.angle(of: point)
        var change = angle - lastAngle
        if change > 180 { change -= 360 } else if change < -180 { change += 360 }
        lastAngle = angle
        rest += change
        // Toward zero, so after a step it takes a whole step's way to make the next one in either direction.
        let steps = (rest / Self.degreesPerStep).rounded(.towardZero)
        rest -= steps * Self.degreesPerStep
        return Int(steps)
    }
}

/// Turns scrolling on the wheel into steps.
public struct WheelScroll: Sendable {
    private static let pointsPerStep = 12.0

    private var rest = 0.0

    public init() {}

    /// `amount` is in points for a trackpad and in lines for a mouse wheel; positive goes down a list.
    public mutating func add(_ amount: Double, isPrecise: Bool) -> Int {
        if !isPrecise { return Int(amount.rounded(.awayFromZero)) }
        rest += amount
        let steps = (rest / Self.pointsPerStep).rounded(.towardZero)
        rest -= steps * Self.pointsPerStep
        return Int(steps)
    }

    public mutating func reset() { rest = 0 }
}
