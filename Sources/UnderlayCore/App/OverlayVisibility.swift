import Foundation

public enum OverlayVisibility: String, CaseIterable, Sendable {
    /// Raw values are what settings files already contain.
    case invisible = "hidden"
    /// A click-through background just above the wallpaper.
    case translucent = "desktop"
    case front

    public var title: String {
        switch self {
        case .invisible: "Invisible"
        case .translucent: "Translucent"
        case .front: "Front"
        }
    }

    public var next: OverlayVisibility {
        switch self {
        case .invisible: .translucent
        case .translucent: .front
        case .front: .invisible
        }
    }

    /// The translucency setting is for the background only; Front is always at full strength.
    public func effectiveOpacity(userOpacity: Double) -> Double {
        self == .front ? 1 : userOpacity
    }

    public var pollsNetwork: Bool { self != .invisible }
}
