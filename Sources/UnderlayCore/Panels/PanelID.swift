/// Everything Front can show. The raw values are in settings files.
public enum PanelID: String, CaseIterable, Codable, Identifiable, Sendable {
    case calendar, journal, apps, notes, calculator, terminal, messages, calls, gmail, slack, drive, maps, browser, github, files, weather, news, focus, habits, screenTime, photos, clipboard, vscode, claude, spotify, clock, controls, mold

    public var id: Self { self }

    public var title: String {
        switch self {
        case .calendar: "Calendar"
        case .journal: "Journal"
        case .apps: "Apps"
        case .notes: "Notes"
        case .calculator: "Calculator"
        case .terminal: "Terminal"
        case .messages: "Messages"
        case .calls: "Calls"
        case .gmail: "Gmail"
        case .slack: "Slack"
        case .drive: "Drive"
        case .maps: "Maps"
        case .browser: "Browser"
        case .github: "GitHub"
        case .files: "Files"
        case .weather: "Weather"
        case .news: "News"
        case .focus: "Focus"
        case .habits: "Habits"
        case .screenTime: "Screen Time"
        case .photos: "Photos"
        case .clipboard: "Clipboard"
        case .vscode: "VS Code"
        case .claude: "Claude"
        case .spotify: "Spotify"
        case .clock: "Clock"
        case .controls: "Controls"
        case .mold: "Mold"
        }
    }

    /// Kept in Translucent when it was the last tab. Mail, chats, calls, files and the like go back to the calendar,
    /// so nothing in them is left on the desktop for others to read. The web pages here show whatever is open in them.
    public var isCalm: Bool {
        [.notes, .weather, .focus, .spotify, .habits, .screenTime, .browser, .maps, .github, .clock].contains(self)
    }

    /// Shows little or nothing without the internet. These offer Wi-Fi and the Controls tab when the Mac is offline.
    public var needsInternet: Bool {
        [.gmail, .slack, .drive, .maps, .browser, .github, .weather, .news, .spotify, .claude].contains(self)
    }

    /// False for Mold, which has a button of its own beside the bell and Settings instead of an icon in the row of tabs. ← and → pass it by.
    public var isInTabRow: Bool { self != .mold }

    /// An SF Symbol.
    public var symbolName: String {
        switch self {
        case .calendar: "calendar"
        case .journal: "book.closed"
        case .apps: "square.grid.3x3"
        case .notes: "note.text"
        case .calculator: "plus.forwardslash.minus"
        case .terminal: "terminal"
        case .messages: "message"
        case .calls: "phone"
        case .gmail: "envelope"
        case .slack: "number"
        case .drive: "doc.text"
        case .maps: "map"
        case .browser: "globe"
        case .github: "arrow.triangle.pull"
        case .files: "folder"
        case .weather: "cloud.sun"
        case .news: "newspaper"
        case .focus: "stopwatch"
        case .habits: "checkmark.circle"
        case .screenTime: "hourglass"
        case .photos: "photo.on.rectangle"
        case .clipboard: "doc.on.clipboard"
        case .vscode: "chevron.left.forwardslash.chevron.right"
        case .claude: "asterisk"
        case .spotify: "music.note"
        case .clock: "clock"
        case .controls: "switch.2"
        case .mold: "cube"
        }
    }
}

/// The panels that can be switched to, in order. Never empty: the calendar is always there.
public struct PanelList: Equatable, Sendable {
    public let ids: [PanelID]

    /// Panels missing from `order` follow in their default order.
    public init(order: [PanelID], disabled: Set<PanelID>, built: Set<PanelID>) {
        ids = Self.completed(order).filter { $0 == .calendar || (built.contains($0) && !disabled.contains($0)) }
    }

    /// Without some panels, unless one of them is on screen.
    public func hiding(_ hidden: Set<PanelID>, except current: PanelID) -> PanelList { PanelList(ids: ids.filter { $0 == current || !hidden.contains($0) }) }

    private init(ids: [PanelID]) { self.ids = ids }

    /// `order` without repeats, followed by every panel it lacks in the default order.
    public static func completed(_ order: [PanelID]) -> [PanelID] {
        var seen = Set<PanelID>()
        return (order + defaultOrder).filter { seen.insert($0).inserted }
    }

    /// The tabs from left to right until the user sorts them (2026-12-14, the user's order from Calendar to Notes; the rest after them, the Clock first as the newest).
    public static let defaultOrder: [PanelID] = {
        let chosen: [PanelID] = [.calendar, .messages, .terminal, .vscode, .spotify, .gmail, .claude, .browser, .drive, .github, .slack, .files,
                                 .apps, .notes, .clock, .calls, .maps, .weather, .photos, .clipboard, .calculator, .journal, .focus, .habits, .news,
                                 .screenTime]
        return chosen + PanelID.allCases.filter { !chosen.contains($0) }
    }()

    /// The panels with an icon in the row of tabs, in order. Never empty: the calendar is one.
    public var tabs: [PanelID] { ids.filter(\.isInTabRow) }

    /// The tab `offset` places after `current`, wrapping around. From a panel outside the row, such as Mold, the count starts at the calendar.
    public func id(_ offset: Int, from current: PanelID) -> PanelID {
        let tabs = tabs
        guard let index = tabs.firstIndex(of: resolve(current)) else { return offset > 0 ? tabs[0] : tabs[tabs.count - 1] }
        let count = tabs.count
        return tabs[((index + offset) % count + count) % count]
    }

    /// The icons for `slots` places. If that is too few, the last place is for a menu with the others.
    public func row(slots: Int, current: PanelID) -> TabRow {
        let tabs = tabs
        guard tabs.count > slots else { return TabRow(shown: tabs, more: []) }
        var shown = Array(tabs.prefix(max(slots - 1, 1)))
        let current = resolve(current)
        if current.isInTabRow, !shown.contains(current) { shown[shown.count - 1] = current }
        return TabRow(shown: shown, more: tabs.filter { !shown.contains($0) })
    }

    /// What Translucent shows after Front was on `last`.
    public func background(after last: PanelID?, shows content: BackgroundContent) -> PanelID {
        let last = resolve(last)
        return content == .lastTab && last.isCalm ? last : .calendar
    }

    /// `id` if it can be shown, else the calendar.
    public func resolve(_ id: PanelID?) -> PanelID {
        id.flatMap { ids.contains($0) ? $0 : nil } ?? .calendar
    }
}

/// The tabs with an icon of their own, and those in the menu after them.
public struct TabRow: Equatable, Sendable {
    public let shown: [PanelID]
    public let more: [PanelID]

    public init(shown: [PanelID], more: [PanelID]) {
        self.shown = shown
        self.more = more
    }
}
