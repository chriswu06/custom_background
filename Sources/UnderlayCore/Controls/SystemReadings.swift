import Foundation

/// The battery, in words.
public struct BatteryReading: Equatable, Sendable {
    public var percent: Int
    public var isCharging: Bool
    public var isOnPower: Bool
    /// Minutes; nil while macOS is still working it out.
    public var minutesLeft: Int?

    public init(percent: Int, isCharging: Bool, isOnPower: Bool, minutesLeft: Int?) {
        self.percent = percent
        self.isCharging = isCharging
        self.isOnPower = isOnPower
        self.minutesLeft = minutesLeft
    }

    public var detail: String {
        let time = minutesLeft.flatMap { $0 > 0 ? Self.duration($0) : nil }
        if isCharging { return time.map { "Charging, full in \($0)" } ?? "Charging" }
        if isOnPower { return percent >= 95 ? "Charged" : "On power, not charging" }
        return time.map { "\($0) left" } ?? "On battery"
    }

    static func duration(_ minutes: Int) -> String {
        minutes < 60 ? "\(minutes) min" : minutes % 60 == 0 ? "\(minutes / 60) h" : "\(minutes / 60) h \(minutes % 60) min"
    }
}

/// The startup disk.
public struct StorageReading: Equatable, Sendable {
    public var free: Int64
    public var total: Int64

    public init(free: Int64, total: Int64) {
        self.free = free
        self.total = total
    }

    public var usedFraction: Double { total > 0 ? min(max(Double(total - free) / Double(total), 0), 1) : 0 }

    public var detail: String {
        let style = ByteCountFormatStyle(style: .file)
        return "\(free.formatted(style)) free of \(total.formatted(style))"
    }
}

/// A display mode, as far as choosing one goes.
public struct ScreenMode: Equatable, Hashable, Sendable {
    /// What things look like, in points.
    public var width: Int
    public var height: Int
    public var pixelWidth: Int
    public var pixelHeight: Int
    public var refresh: Double
    public var isUsable: Bool

    public init(width: Int, height: Int, pixelWidth: Int, pixelHeight: Int, refresh: Double, isUsable: Bool = true) {
        self.width = width
        self.height = height
        self.pixelWidth = pixelWidth
        self.pixelHeight = pixelHeight
        self.refresh = refresh
        self.isUsable = isUsable
    }

    public var isSharp: Bool { pixelWidth > width }
    public var title: String { "\(width) × \(height)" }
}

public enum ScreenModes {
    /// One mode for each size things can look like: the sharp one where there is one, at the current refresh rate, largest last.
    public static func choices(_ modes: [ScreenMode], current: ScreenMode) -> [ScreenMode] {
        let usable = modes.filter(\.isUsable)
        let grouped = Dictionary(grouping: usable) { "\($0.width)x\($0.height)" }
        return grouped.values.compactMap { group in
            group.max { a, b in
                // Sharp first, then the refresh rate nearest to the current one, then the most pixels.
                let keyA = (a.isSharp ? 1 : 0, -abs(a.refresh - current.refresh), a.pixelWidth)
                let keyB = (b.isSharp ? 1 : 0, -abs(b.refresh - current.refresh), b.pixelWidth)
                return keyA < keyB
            }
        }
        // Only the shape of the screen: a mode for another aspect would be stretched.
        .filter { abs(Double($0.width) / Double($0.height) - Double(current.width) / Double(current.height)) < 0.02 || $0.width == current.width }
        .sorted { $0.width == $1.width ? $0.height < $1.height : $0.width < $1.width }
    }
}

/// The System Settings pages Underlay can only open: macOS keeps them to itself.
public struct SettingsPage: Identifiable, Equatable, Sendable {
    public let id: String
    public let title: String
    public let symbolName: String
    public let url: URL

    init(_ title: String, _ symbolName: String, _ page: String) {
        id = title
        self.title = title
        self.symbolName = symbolName
        url = URL(string: "x-apple.systempreferences:\(page)")!
    }

    public static let wifi = SettingsPage("Wi-Fi", "wifi", "com.apple.wifi-settings-extension")
    public static let bluetooth = SettingsPage("Bluetooth", "antenna.radiowaves.left.and.right", "com.apple.BluetoothSettings")
    public static let focus = SettingsPage("Focus", "moon", "com.apple.Focus-Settings.extension")
    public static let displays = SettingsPage("Displays", "display", "com.apple.Displays-Settings.extension")
    public static let sound = SettingsPage("Sound", "speaker.wave.2", "com.apple.Sound-Settings.extension")
    public static let desktopDock = SettingsPage("Desktop & Dock", "dock.rectangle", "com.apple.Desktop-Settings.extension")
    public static let automation = SettingsPage("Automation", "gearshape.2", "com.apple.settings.PrivacySecurity.extension?Privacy_Automation")
    public static let system = SettingsPage("System Settings", "gear", "")
    public static let accessibility = SettingsPage("Accessibility", "accessibility", "com.apple.settings.PrivacySecurity.extension?Privacy_Accessibility")
    public static let bluetoothPrivacy = SettingsPage("Bluetooth privacy", "antenna.radiowaves.left.and.right", "com.apple.settings.PrivacySecurity.extension?Privacy_Bluetooth")

    /// What only System Settings may change, each for a reason of macOS's own: security, an account, or the system itself.
    public static let lockedAway: [SettingsPage] = [
        SettingsPage("Privacy & Security", "hand.raised", "com.apple.settings.PrivacySecurity.extension"),
        SettingsPage("FileVault", "lock.shield", "com.apple.settings.PrivacySecurity.extension?FileVault"),
        SettingsPage("Apple Account", "person.crop.circle", "com.apple.systempreferences.AppleIDSettings"),
        SettingsPage("Software Update", "arrow.triangle.2.circlepath", "com.apple.Software-Update-Settings.extension"),
        SettingsPage("Notifications", "bell.badge", "com.apple.Notifications-Settings.extension"),
        SettingsPage("Users & Groups", "person.2", "com.apple.Users-Groups-Settings.extension"),
        SettingsPage("Touch ID & Password", "touchid", "com.apple.Touch-ID-Settings.extension"),
        SettingsPage("Lock Screen", "lock", "com.apple.Lock-Screen-Settings.extension"),
        SettingsPage("Network", "network", "com.apple.Network-Settings.extension"),
        SettingsPage("Sharing", "square.and.arrow.up", "com.apple.Sharing-Settings.extension"),
        SettingsPage("Login Items", "list.bullet.rectangle", "com.apple.LoginItems-Settings.extension"),
        SettingsPage("Time Machine", "clock.arrow.circlepath", "com.apple.Time-Machine-Settings.extension"),
        SettingsPage("Internet Accounts", "at", "com.apple.Internet-Accounts-Settings.extension"),
        SettingsPage("Appearance", "paintpalette", "com.apple.Appearance-Settings.extension"),
        desktopDock,
    ]
}
