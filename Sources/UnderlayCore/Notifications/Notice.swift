import Foundation

/// What Underlay can announce. The raw values are in settings files. Each kind belongs to a panel, and is only
/// offered while that panel is on.
public enum NoticeKind: String, CaseIterable, Identifiable, Sendable {
    case calendar, messages, calls, focus, terminal, claude, spotify

    public var id: Self { self }

    public var title: String {
        switch self {
        case .calendar: "Calendar and Tasks"
        case .messages: "Messages"
        case .calls: "Missed Calls"
        case .focus: "Focus Timer"
        case .terminal: "Terminal"
        case .claude: "Claude"
        case .spotify: "Spotify"
        }
    }

    public var panel: PanelID {
        switch self {
        case .calendar: .calendar
        case .messages: .messages
        case .calls: .calls
        case .focus: .focus
        case .terminal: .terminal
        case .claude: .claude
        case .spotify: .spotify
        }
    }

    /// Until the user changes it.
    public var standard: NoticePreferences {
        switch self {
        case .spotify: NoticePreferences(isOn: false, asAlert: false)
        case .focus: NoticePreferences(inFeed: false) // of no use later
        default: NoticePreferences()
        }
    }
}

public struct NoticePreferences: Codable, Equatable, Sendable {
    public var isOn: Bool
    public var inFeed: Bool
    /// Also as a notification of macOS.
    public var asAlert: Bool

    public init(isOn: Bool = true, inFeed: Bool = true, asAlert: Bool = true) {
        self.isOn = isOn
        self.inFeed = inFeed
        self.asAlert = asAlert
    }
}

/// Something worth telling. Its text is never logged or saved by Underlay.
public struct Notice: Identifiable, Equatable, Sendable {
    /// What a click opens.
    public enum Target: Equatable, Codable, Sendable {
        /// The calendar, in the week of this day.
        case day(Date)
        /// `item` is the panel's own name for the thing in it, such as a tab.
        case panel(PanelID, item: String?)
    }

    /// A later notice with the same ID takes this one's place.
    public let id: String
    public let kind: NoticeKind
    public let title: String
    public let body: String
    public let date: Date
    public let target: Target

    public init(id: String, kind: NoticeKind, title: String, body: String, date: Date, target: Target) {
        self.id = id
        self.kind = kind
        self.title = title
        self.body = body
        self.date = date
        self.target = target
    }
}

extension Notice.Target {
    private static let key = "target"

    /// For a notification of macOS, which can outlive this run of Underlay.
    public var userInfo: [String: Any] { (try? JSONEncoder().encode(self)).map { [Self.key: $0] } ?? [:] }

    public init?(userInfo: [AnyHashable: Any]) {
        guard let data = userInfo[Self.key] as? Data, let target = try? JSONDecoder().decode(Self.self, from: data) else { return nil }
        self = target
    }
}
