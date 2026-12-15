import CoreFoundation
import Foundation

/// Other apps' preferences, as `defaults` reads and writes them. A protocol, so that tests and the demo use a dictionary.
public protocol PreferenceDomains: AnyObject {
    func value(_ key: String, in domain: PreferenceDomain) -> Any?
    func set(_ value: Any?, _ key: String, in domain: PreferenceDomain)
}

/// Where a preference lives.
public enum PreferenceDomain: Hashable, Sendable {
    case app(String)
    /// NSGlobalDomain: every app reads it.
    case global
    /// NSGlobalDomain for this Mac only (`defaults -currentHost`).
    case globalThisMac

    public static let dock = PreferenceDomain.app("com.apple.dock")
    public static let finder = PreferenceDomain.app("com.apple.finder")
    public static let screenshots = PreferenceDomain.app("com.apple.screencapture")
    public static let trackpad = PreferenceDomain.app("com.apple.AppleMultitouchTrackpad")
    public static let bluetoothTrackpad = PreferenceDomain.app("com.apple.driver.AppleBluetoothMultitouch.trackpad")
}

/// The real ones, through cfprefsd, the same way `defaults write` goes.
public final class MacPreferenceDomains: PreferenceDomains {
    public init() {}

    private func names(_ domain: PreferenceDomain) -> (app: CFString, host: CFString) {
        switch domain {
        case .app(let name): (name as CFString, kCFPreferencesAnyHost)
        case .global: (kCFPreferencesAnyApplication, kCFPreferencesAnyHost)
        case .globalThisMac: (kCFPreferencesAnyApplication, kCFPreferencesCurrentHost)
        }
    }

    public func value(_ key: String, in domain: PreferenceDomain) -> Any? {
        let (app, host) = names(domain)
        return CFPreferencesCopyValue(key as CFString, app, kCFPreferencesCurrentUser, host)
    }

    public func set(_ value: Any?, _ key: String, in domain: PreferenceDomain) {
        let (app, host) = names(domain)
        CFPreferencesSetValue(key as CFString, value as CFPropertyList?, app, kCFPreferencesCurrentUser, host)
        CFPreferencesSynchronize(app, kCFPreferencesCurrentUser, host)
    }
}

/// For tests and the demo.
public final class MemoryPreferenceDomains: PreferenceDomains {
    public private(set) var values: [PreferenceDomain: [String: Any]] = [:]

    public init(_ values: [PreferenceDomain: [String: Any]] = [:]) { self.values = values }

    public func value(_ key: String, in domain: PreferenceDomain) -> Any? { values[domain]?[key] }
    public func set(_ value: Any?, _ key: String, in domain: PreferenceDomain) { values[domain, default: [:]][key] = value }
}

/// What changing a preference needs before it shows.
public enum PreferenceTakesEffect: Equatable, Sendable {
    case now
    case afterRestarting(String)
    case afterLoggingIn
}

// MARK: Finder

public struct FinderOptions: Equatable, Sendable {
    public var showsHiddenFiles: Bool
    public var showsExtensions: Bool
    public var showsPathBar: Bool
    public var showsStatusBar: Bool

    public static let takesEffect = PreferenceTakesEffect.afterRestarting("Finder")

    public init(showsHiddenFiles: Bool = false, showsExtensions: Bool = false, showsPathBar: Bool = false, showsStatusBar: Bool = false) {
        self.showsHiddenFiles = showsHiddenFiles
        self.showsExtensions = showsExtensions
        self.showsPathBar = showsPathBar
        self.showsStatusBar = showsStatusBar
    }

    public init(_ domains: PreferenceDomains) {
        self.init(showsHiddenFiles: bool(domains.value("AppleShowAllFiles", in: .finder)) ?? false,
                  showsExtensions: bool(domains.value("AppleShowAllExtensions", in: .global)) ?? false,
                  showsPathBar: bool(domains.value("ShowPathbar", in: .finder)) ?? false,
                  showsStatusBar: bool(domains.value("ShowStatusBar", in: .finder)) ?? false)
    }

    public func write(to domains: PreferenceDomains) {
        domains.set(showsHiddenFiles, "AppleShowAllFiles", in: .finder)
        domains.set(showsExtensions, "AppleShowAllExtensions", in: .global)
        domains.set(showsPathBar, "ShowPathbar", in: .finder)
        domains.set(showsStatusBar, "ShowStatusBar", in: .finder)
    }
}

// MARK: Screenshots

public struct ScreenshotOptions: Equatable, Sendable {
    public enum Format: String, CaseIterable, Identifiable, Sendable {
        case png, jpg, heic, pdf
        public var id: Self { self }
        public var title: String { rawValue.uppercased() }
    }

    /// nil is the Desktop, as macOS has it.
    public var folder: String?
    public var format: Format
    public var showsThumbnail: Bool
    public var hasShadow: Bool

    /// The screenshot tool reads them each time.
    public static let takesEffect = PreferenceTakesEffect.now

    public init(folder: String? = nil, format: Format = .png, showsThumbnail: Bool = true, hasShadow: Bool = true) {
        self.folder = folder
        self.format = format
        self.showsThumbnail = showsThumbnail
        self.hasShadow = hasShadow
    }

    public init(_ domains: PreferenceDomains) {
        let type = (domains.value("type", in: .screenshots) as? String)?.lowercased()
        self.init(folder: (domains.value("location", in: .screenshots) as? String).flatMap { $0.isEmpty ? nil : $0 },
                  format: type.flatMap { $0 == "jpeg" ? .jpg : Format(rawValue: $0) } ?? .png,
                  showsThumbnail: bool(domains.value("show-thumbnail", in: .screenshots)) ?? true,
                  hasShadow: !(bool(domains.value("disable-shadow", in: .screenshots)) ?? false))
    }

    public func write(to domains: PreferenceDomains) {
        domains.set(folder, "location", in: .screenshots)
        domains.set(format.rawValue, "type", in: .screenshots)
        domains.set(showsThumbnail, "show-thumbnail", in: .screenshots)
        domains.set(!hasShadow, "disable-shadow", in: .screenshots)
    }
}

// MARK: Keyboard and trackpad

/// The steps of System Settings' sliders, slowest first. macOS reads them when you log in.
public enum KeyRepeat {
    /// `KeyRepeat`: time between repeats, in 15 ms units.
    public static let rates = [120, 90, 60, 30, 12, 6, 2]
    /// `InitialKeyRepeat`: the wait before the first repeat, longest first.
    public static let delays = [120, 94, 68, 35, 25, 15]

    /// The step nearest to a stored value.
    public static func step(of value: Int?, in steps: [Int], default fallback: Int) -> Int {
        let value = value ?? steps[fallback]
        return steps.indices.min { abs(steps[$0] - value) < abs(steps[$1] - value) } ?? fallback
    }
}

public struct PointerOptions: Equatable, Sendable {
    /// Steps of `KeyRepeat.rates` and `.delays`.
    public var repeatRate: Int
    public var repeatDelay: Int
    public var tapToClick: Bool
    public var naturalScrolling: Bool
    /// 0 to 3, as `com.apple.trackpad.scaling`.
    public var trackingSpeed: Double

    public static let takesEffect = PreferenceTakesEffect.afterLoggingIn

    public init(repeatRate: Int = 5, repeatDelay: Int = 3, tapToClick: Bool = false, naturalScrolling: Bool = true, trackingSpeed: Double = 1) {
        self.repeatRate = repeatRate
        self.repeatDelay = repeatDelay
        self.tapToClick = tapToClick
        self.naturalScrolling = naturalScrolling
        self.trackingSpeed = trackingSpeed
    }

    public init(_ domains: PreferenceDomains) {
        self.init(repeatRate: KeyRepeat.step(of: int(domains.value("KeyRepeat", in: .global)), in: KeyRepeat.rates, default: 5),
                  repeatDelay: KeyRepeat.step(of: int(domains.value("InitialKeyRepeat", in: .global)), in: KeyRepeat.delays, default: 3),
                  tapToClick: bool(domains.value("Clicking", in: .trackpad)) ?? false,
                  naturalScrolling: bool(domains.value("com.apple.swipescrolldirection", in: .global)) ?? true,
                  trackingSpeed: double(domains.value("com.apple.trackpad.scaling", in: .global)) ?? 1)
    }

    public func write(to domains: PreferenceDomains) {
        domains.set(KeyRepeat.rates[min(max(repeatRate, 0), KeyRepeat.rates.count - 1)], "KeyRepeat", in: .global)
        domains.set(KeyRepeat.delays[min(max(repeatDelay, 0), KeyRepeat.delays.count - 1)], "InitialKeyRepeat", in: .global)
        // The built-in trackpad, a Magic Trackpad, and the setting that says which taps click.
        domains.set(tapToClick, "Clicking", in: .trackpad)
        domains.set(tapToClick, "Clicking", in: .bluetoothTrackpad)
        domains.set(tapToClick ? 1 : 0, "com.apple.mouse.tapBehavior", in: .globalThisMac)
        domains.set(naturalScrolling, "com.apple.swipescrolldirection", in: .global)
        domains.set(min(max(trackingSpeed, 0), 3), "com.apple.trackpad.scaling", in: .global)
    }
}

// MARK: The Dock

/// Read from the Dock's own preferences; changed through System Events, which the Dock follows at once.
public struct DockOptions: Equatable, Sendable {
    public enum Edge: String, CaseIterable, Identifiable, Sendable {
        case left, bottom, right
        public var id: Self { self }
        public var title: String { rawValue.capitalized }
    }

    public enum Effect: String, CaseIterable, Identifiable, Sendable {
        case genie, scale
        public var id: Self { self }
        public var title: String { rawValue.capitalized }
    }

    /// 16 to 128 points.
    public var size: Double
    public var magnifies: Bool
    public var hides: Bool
    public var edge: Edge
    public var effect: Effect

    public static let sizes: ClosedRange<Double> = 16...128

    public init(size: Double = 48, magnifies: Bool = false, hides: Bool = false, edge: Edge = .bottom, effect: Effect = .genie) {
        self.size = size
        self.magnifies = magnifies
        self.hides = hides
        self.edge = edge
        self.effect = effect
    }

    public init(_ domains: PreferenceDomains) {
        self.init(size: double(domains.value("tilesize", in: .dock)) ?? 48,
                  magnifies: bool(domains.value("magnification", in: .dock)) ?? false,
                  hides: bool(domains.value("autohide", in: .dock)) ?? false,
                  edge: (domains.value("orientation", in: .dock) as? String).flatMap(Edge.init(rawValue:)) ?? .bottom,
                  effect: (domains.value("mineffect", in: .dock) as? String).flatMap(Effect.init(rawValue:)) ?? .genie)
    }

    /// The script that sets all of it, for System Events. Only fixed words and numbers go into it.
    public var script: String {
        let fraction = (min(max(size, Self.sizes.lowerBound), Self.sizes.upperBound) - Self.sizes.lowerBound) / (Self.sizes.upperBound - Self.sizes.lowerBound)
        return """
        tell application "System Events" to tell dock preferences
            set dock size to \(String(format: "%.3f", fraction))
            set magnification to \(magnifies)
            set autohide to \(hides)
            set screen edge to \(edge.rawValue)
            set minimize effect to \(effect.rawValue)
        end tell
        """
    }
}

// MARK: Hot corners

public enum ScreenCorner: String, CaseIterable, Identifiable, Sendable {
    case topLeft = "tl", topRight = "tr", bottomLeft = "bl", bottomRight = "br"
    public var id: Self { self }
    public var title: String {
        switch self {
        case .topLeft: "Top left"
        case .topRight: "Top right"
        case .bottomLeft: "Bottom left"
        case .bottomRight: "Bottom right"
        }
    }
}

/// What the Dock does when the pointer reaches a corner. The numbers are the Dock's own.
public enum HotCornerAction: Int, CaseIterable, Identifiable, Sendable {
    case none = 1, missionControl = 2, appWindows = 3, desktop = 4, startScreenSaver = 5, disableScreenSaver = 6,
         sleepDisplay = 10, launchpad = 11, notificationCenter = 12, lockScreen = 13, quickNote = 14

    public var id: Self { self }

    public var title: String {
        switch self {
        case .none: "Nothing"
        case .missionControl: "Mission Control"
        case .appWindows: "App windows"
        case .desktop: "Desktop"
        case .startScreenSaver: "Start screen saver"
        case .disableScreenSaver: "Disable screen saver"
        case .sleepDisplay: "Put display to sleep"
        case .launchpad: "Launchpad"
        case .notificationCenter: "Notification Center"
        case .lockScreen: "Lock screen"
        case .quickNote: "Quick Note"
        }
    }
}

public enum HotCorners {
    public static let takesEffect = PreferenceTakesEffect.afterRestarting("the Dock")

    public static func read(_ domains: PreferenceDomains) -> [ScreenCorner: HotCornerAction] {
        Dictionary(uniqueKeysWithValues: ScreenCorner.allCases.map { corner in
            // 0 is "nothing" too, in a Mac that never had one set.
            (corner, int(domains.value("wvous-\(corner.rawValue)-corner", in: .dock)).flatMap(HotCornerAction.init(rawValue:)) ?? .none)
        })
    }

    public static func write(_ action: HotCornerAction, at corner: ScreenCorner, to domains: PreferenceDomains) {
        domains.set(action.rawValue, "wvous-\(corner.rawValue)-corner", in: .dock)
        domains.set(0, "wvous-\(corner.rawValue)-modifier", in: .dock)
    }
}

// MARK: Reading

/// `defaults` stores booleans as numbers or as the strings YES and NO.
func bool(_ value: Any?) -> Bool? {
    switch value {
    case let value as Bool: value
    case let value as NSNumber: value.boolValue
    case let value as String: ["1", "yes", "true"].contains(value.lowercased()) ? true : ["0", "no", "false"].contains(value.lowercased()) ? false : nil
    default: nil
    }
}

func int(_ value: Any?) -> Int? {
    switch value {
    case let value as Int: value
    case let value as NSNumber: value.intValue
    case let value as String: Int(value)
    default: nil
    }
}

func double(_ value: Any?) -> Double? {
    switch value {
    case let value as Double: value
    case let value as NSNumber: value.doubleValue
    case let value as String: Double(value)
    default: nil
    }
}
