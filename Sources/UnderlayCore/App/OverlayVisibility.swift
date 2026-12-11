import Foundation

public enum OverlayVisibility: String, CaseIterable, Sendable {
    case hidden, desktop, front

    public var next: OverlayVisibility {
        switch self {
        case .hidden: .desktop
        case .desktop: .front
        case .front: .hidden
        }
    }

    public func effectiveOpacity(userOpacity: Double) -> Double {
        self == .front ? max(userOpacity, 0.95) : userOpacity
    }

    public var pollsNetwork: Bool { self != .hidden }
}
