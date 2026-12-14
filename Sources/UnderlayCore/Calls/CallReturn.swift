import Foundation

/// Remembers where the user was when a call's app came to the front.
public struct CallReturn: Equatable, Sendable {
    public enum Place: Equatable, Sendable {
        case underlay
        /// Its process number.
        case app(Int32)
    }

    /// The call was started in Underlay.
    public private(set) var place = Place.underlay
    private var quietUntil = Date.distantPast

    /// When an app goes away, macOS puts another one to the front by itself, which is not where the user went.
    static let settling: TimeInterval = 1.5

    public init() {}

    /// `place` is what is in front now, if it isn't the call's app.
    public mutating func see(_ place: Place, now: Date) {
        if now >= quietUntil { self.place = place }
    }

    /// The call's app was just put away.
    public mutating func putAway(now: Date) { quietUntil = now.addingTimeInterval(Self.settling) }
}
