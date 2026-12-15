import Foundation
import os

/// The switches that only work through parts of macOS that Apple doesn't promise to keep: Bluetooth, Night Shift, and the
/// brightness of a built-in display. A macOS update may change those parts.
public enum ControlRoute: String, CaseIterable, Sendable {
    case bluetooth, nightShift, brightness
}

/// Which of those routes did nothing on this version of macOS. Each change is read back afterwards; one that didn't happen
/// marks its route, and Underlay then sends the user to System Settings instead. After a macOS update every route is tried again.
public struct ControlRouteHealth: Sendable {
    private let store: @Sendable () -> [String: String]
    private let save: @Sendable ([String: String]) -> Void
    private let system: String

    /// `system` is the version of macOS, with its build.
    public init(defaults: UserDefaults, system: String = ProcessInfo.processInfo.operatingSystemVersionString) {
        nonisolated(unsafe) let defaults = defaults
        let key = "controlRoutesThatFailed"
        store = { defaults.dictionary(forKey: key) as? [String: String] ?? [:] }
        save = { defaults.set($0, forKey: key) }
        self.system = system
    }

    /// Kept nowhere: for the demo.
    public static func inMemory(system: String = "demo") -> ControlRouteHealth {
        let box = OSAllocatedUnfairLock(initialState: [String: String]())
        return ControlRouteHealth(store: { box.withLock { $0 } }, save: { new in box.withLock { $0 = new } }, system: system)
    }

    private init(store: @escaping @Sendable () -> [String: String], save: @escaping @Sendable ([String: String]) -> Void, system: String) {
        (self.store, self.save, self.system) = (store, save, system)
    }

    /// False only once it failed on this very version of macOS.
    public func works(_ route: ControlRoute) -> Bool { store()[route.rawValue] != system }

    public func record(_ route: ControlRoute, worked: Bool) {
        var failed = store()
        failed[route.rawValue] = worked ? nil : system
        save(failed)
    }
}
