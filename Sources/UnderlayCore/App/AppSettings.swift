import Foundation

public final class AppSettings {
    private let defaults: UserDefaults

    private enum Key {
        static let opacity = "opacity"
        static let visibility = "visibility"
        static let panelFrame = "panelFrame"
        static let hiddenCalendarIDs = "hiddenCalendarIDs"
    }

    public static let opacityRange: ClosedRange<Double> = 0.3...1.0

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    public var opacity: Double {
        get {
            guard defaults.object(forKey: Key.opacity) != nil else { return 0.85 }
            return min(max(defaults.double(forKey: Key.opacity), Self.opacityRange.lowerBound), Self.opacityRange.upperBound)
        }
        set {
            defaults.set(min(max(newValue, Self.opacityRange.lowerBound), Self.opacityRange.upperBound), forKey: Key.opacity)
        }
    }

    public var visibility: OverlayVisibility {
        get { defaults.string(forKey: Key.visibility).flatMap(OverlayVisibility.init(rawValue:)) ?? .desktop }
        set { defaults.set(newValue.rawValue, forKey: Key.visibility) }
    }

    /// Stored as [x, y, width, height].
    public var panelFrame: CGRect? {
        get {
            guard let v = defaults.array(forKey: Key.panelFrame) as? [Double], v.count == 4 else { return nil }
            return CGRect(x: v[0], y: v[1], width: v[2], height: v[3])
        }
        set {
            if let f = newValue {
                defaults.set([f.origin.x, f.origin.y, f.size.width, f.size.height], forKey: Key.panelFrame)
            } else {
                defaults.removeObject(forKey: Key.panelFrame)
            }
        }
    }

    public var hiddenCalendarIDs: Set<String> {
        get { Set(defaults.stringArray(forKey: Key.hiddenCalendarIDs) ?? []) }
        set { defaults.set(newValue.sorted(), forKey: Key.hiddenCalendarIDs) }
    }
}

/// Returns `saved` only if it is at least 300x200 and at least 80% of it lies on `visibleFrame`.
public func resolvePanelFrame(saved: CGRect?, visibleFrame: CGRect) -> CGRect {
    let fallback = visibleFrame.insetBy(dx: 40, dy: 40)
    guard let saved, saved.width >= 300, saved.height >= 200 else { return fallback }
    let overlap = saved.intersection(visibleFrame)
    guard !overlap.isNull else { return fallback }
    // overlap / area >= 0.8, written without a float ratio so the boundary is exact.
    return overlap.width * overlap.height * 5 >= saved.width * saved.height * 4 ? saved : fallback
}
