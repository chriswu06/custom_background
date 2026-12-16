import Foundation

public final class AppSettings {
    private let defaults: UserDefaults

    private enum Key {
        static let opacity = "opacity"
        static let visibility = "visibility"
        static let panelFrame = "panelFrame"
        static let hiddenCalendarIDs = "hiddenCalendarIDs"
        static let hiddenTaskListIDs = "hiddenTaskListIDs"
        static let panelOrder = "panelOrder"
        static let disabledPanels = "disabledPanels"
        static let lastPanel = "lastPanel"
        static let shortcuts = "shortcuts"
        static let tabWheel = "tabWheel"
        static let tabUsage = "tabUsage"
        static let theme = "theme"
        static let clock = "clock"
        static let weekStart = "weekStart"
        static let decorations = "decorations"
        static let clay = "clay"
        static let clayFolder = "clayFolder"
        static let backgroundShows = "backgroundShows"
        /// "showsInDock" was on by default until 2026-12-15; a new name, so that it is off for everyone now.
        static let showsInDock = "showsDockIcon"
        static let clockCities = "clockCities"
        static let notifications = "notifications"
        static let eventLead = "eventLead"
        static let tasksAnnouncedOn = "tasksAnnouncedOn"
        static let frontPlacement = "frontPlacement"
        static let frontHalf = "frontHalf"
        static let slidePanel = "slidePanel"
        static let slidePinned = "slidePinned"
    }

    public static let opacityRange: ClosedRange<Double> = 0.1...1.0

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
        get { defaults.string(forKey: Key.visibility).flatMap(OverlayVisibility.init(rawValue:)) ?? .translucent }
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

    /// Where Front sits: the user's own frame, or one half of its screen, beside an app tiled on the other half.
    public var frontPlacement: FrontPlacement {
        get { defaults.string(forKey: Key.frontPlacement).flatMap(FrontPlacement.init(rawValue:)) ?? .whole }
        set {
            defaults.set(newValue.rawValue, forKey: Key.frontPlacement)
            if newValue.isHalf { defaults.set(newValue.rawValue, forKey: Key.frontHalf) }
        }
    }

    /// The half chosen last, where the shortcut for whole or half puts Front; the left one until a half is chosen.
    public var frontHalf: FrontPlacement {
        defaults.string(forKey: Key.frontHalf).flatMap(FrontPlacement.init(rawValue:)).flatMap { $0.isHalf ? $0 : nil } ?? .leftHalf
    }

    public var hiddenCalendarIDs: Set<String> {
        get { Set(defaults.stringArray(forKey: Key.hiddenCalendarIDs) ?? []) }
        set { defaults.set(newValue.sorted(), forKey: Key.hiddenCalendarIDs) }
    }

    public var hiddenTaskListIDs: Set<String> {
        get { Set(defaults.stringArray(forKey: Key.hiddenTaskListIDs) ?? []) }
        set { defaults.set(newValue.sorted(), forKey: Key.hiddenTaskListIDs) }
    }

    // MARK: Appearance

    public var theme: Theme {
        get { defaults.string(forKey: Key.theme).flatMap(Theme.init(rawValue:)) ?? .system }
        set { defaults.set(newValue.rawValue, forKey: Key.theme) }
    }

    public var clock: ClockStyle {
        get { defaults.string(forKey: Key.clock).flatMap(ClockStyle.init(rawValue:)) ?? .system }
        set { defaults.set(newValue.rawValue, forKey: Key.clock) }
    }

    public var weekStart: WeekStart {
        get { defaults.string(forKey: Key.weekStart).flatMap(WeekStart.init(rawValue:)) ?? .system }
        set { defaults.set(newValue.rawValue, forKey: Key.weekStart) }
    }

    public var backgroundShows: BackgroundContent {
        get { defaults.string(forKey: Key.backgroundShows).flatMap(BackgroundContent.init(rawValue:)) ?? .calendar }
        set { defaults.set(newValue.rawValue, forKey: Key.backgroundShows) }
    }

    /// Like a menu bar app, Underlay has no icon in the Dock, and so no dot under one, unless the user turns it on.
    /// The menu bar icon and the shortcuts work either way.
    public var showsInDock: Bool {
        get { defaults.object(forKey: Key.showsInDock) as? Bool ?? false }
        set { defaults.set(newValue, forKey: Key.showsInDock) }
    }

    /// Time zone identifiers for the Clock tab, in the user's order. Ones this Mac doesn't know are skipped.
    public var clockCities: [String] {
        get { (defaults.stringArray(forKey: Key.clockCities) ?? []).filter { TimeZone(identifier: $0) != nil } }
        set { defaults.set(newValue, forKey: Key.clockCities) }
    }

    public var decorations: Decorations {
        get { defaults.string(forKey: Key.decorations).flatMap(Decorations.init(rawValue:)) ?? .date }
        set { defaults.set(newValue.rawValue, forKey: Key.decorations) }
    }

    /// Clay, Underlay's mole, at the bottom corner of the window.
    public var clay: ClayStyle {
        get { defaults.string(forKey: Key.clay).flatMap(ClayStyle.init(rawValue:)) ?? .shown }
        set { defaults.set(newValue.rawValue, forKey: Key.clay) }
    }

    /// Whether a `clay.riv` in Clay's folder plays in place of the one inside Underlay. On by default (decided 2026-12-15); see `ClayRive.dropFolder`.
    public var clayFolder: Bool {
        get { defaults.object(forKey: Key.clayFolder) as? Bool ?? true }
        set { defaults.set(newValue, forKey: Key.clayFolder) }
    }

    /// How the calendar shows weeks, dates and times right now.
    public var geometry: WeekGeometry {
        WeekGeometry(calendar: displayCalendar(base: .current, clock: clock, weekStart: weekStart))
    }

    // MARK: Panels

    /// Empty until the user changes it. Names this version does not know are skipped.
    public var panelOrder: [PanelID] {
        get { (defaults.stringArray(forKey: Key.panelOrder) ?? []).compactMap(PanelID.init(rawValue:)) }
        set { defaults.set(newValue.map(\.rawValue), forKey: Key.panelOrder) }
    }

    public var disabledPanels: Set<PanelID> {
        get { Set((defaults.stringArray(forKey: Key.disabledPanels) ?? []).compactMap(PanelID.init(rawValue:))) }
        set { defaults.set(newValue.map(\.rawValue).sorted(), forKey: Key.disabledPanels) }
    }

    /// The tab the slide-out panel shows; Claude until another is chosen there.
    public var slidePanel: PanelID {
        get { defaults.string(forKey: Key.slidePanel).flatMap(PanelID.init(rawValue:)) ?? .claude }
        set { defaults.set(newValue.rawValue, forKey: Key.slidePanel) }
    }

    /// Pinned, the slide-out panel stays while the user works in another app, until it is unpinned or its shortcut is pressed.
    public var slidePinned: Bool {
        get { defaults.bool(forKey: Key.slidePinned) }
        set { defaults.set(newValue, forKey: Key.slidePinned) }
    }

    /// The panel Front returns to.
    public var lastPanel: PanelID? {
        get { defaults.string(forKey: Key.lastPanel).flatMap(PanelID.init(rawValue:)) }
        set { defaults.set(newValue?.rawValue, forKey: Key.lastPanel) }
    }

    public var shortcuts: PanelShortcuts {
        get {
            defaults.data(forKey: Key.shortcuts)
                .flatMap { try? JSONDecoder().decode(PanelShortcuts.self, from: $0) } ?? .standard
        }
        set { defaults.set(try? JSONEncoder().encode(newValue), forKey: Key.shortcuts) }
    }

    /// The favorites in the tab switcher.
    public var tabWheel: TabWheel {
        get { defaults.data(forKey: Key.tabWheel).flatMap { try? JSONDecoder().decode(TabWheel.self, from: $0) } ?? TabWheel() }
        set { defaults.set(try? JSONEncoder().encode(newValue), forKey: Key.tabWheel) }
    }

    public var tabUsage: TabUsage {
        get { defaults.data(forKey: Key.tabUsage).flatMap { try? JSONDecoder().decode(TabUsage.self, from: $0) } ?? TabUsage() }
        set { defaults.set(try? JSONEncoder().encode(newValue), forKey: Key.tabUsage) }
    }

    // MARK: Notifications

    public func noticePreferences(_ kind: NoticeKind) -> NoticePreferences {
        savedNotices[kind.rawValue] ?? kind.standard
    }

    public func setNoticePreferences(_ preferences: NoticePreferences, for kind: NoticeKind) {
        var saved = savedNotices
        saved[kind.rawValue] = preferences
        defaults.set(try? JSONEncoder().encode(saved), forKey: Key.notifications)
    }

    private var savedNotices: [String: NoticePreferences] {
        defaults.data(forKey: Key.notifications)
            .flatMap { try? JSONDecoder().decode([String: NoticePreferences].self, from: $0) } ?? [:]
    }

    public static let eventLeads = [0, 5, 10, 15, 30, 60]

    /// How many minutes before an event its reminder comes.
    public var eventLead: Int {
        get { (defaults.object(forKey: Key.eventLead) as? Int).flatMap { Self.eventLeads.contains($0) ? $0 : nil } ?? 10 }
        set { defaults.set(newValue, forKey: Key.eventLead) }
    }

    /// The day, as `YYYY-MM-DD`, whose tasks were announced last.
    public var tasksAnnouncedOn: String? {
        get { defaults.string(forKey: Key.tasksAnnouncedOn) }
        set { defaults.set(newValue, forKey: Key.tasksAnnouncedOn) }
    }
}

/// Where the overlay goes: `saved`, moved the shortest way onto the nearest screen so that all of it
/// shows, and shrunk only if that screen is smaller. `screens` are visible frames, the primary first.
/// Without a usable saved frame it is the primary screen inset by 40.
public func panelFrame(saved: CGRect?, screens: [CGRect]) -> CGRect {
    guard let primary = screens.first else { return saved ?? CGRect(x: 0, y: 0, width: 1000, height: 700) }
    guard let saved, saved.width >= 300, saved.height >= 200 else { return primary.insetBy(dx: 40, dy: 40) }

    func overlap(_ screen: CGRect) -> CGFloat {
        let shared = screen.intersection(saved)
        return shared.isNull ? 0 : shared.width * shared.height
    }
    func distance(_ screen: CGRect) -> CGFloat {
        hypot(max(screen.minX - saved.midX, 0, saved.midX - screen.maxX),
              max(screen.minY - saved.midY, 0, saved.midY - screen.maxY))
    }
    let mostShared = screens.max { overlap($0) < overlap($1) } ?? primary
    let screen = overlap(mostShared) > 0 ? mostShared : screens.min { distance($0) < distance($1) } ?? primary

    let width = min(saved.width, screen.width), height = min(saved.height, screen.height)
    return CGRect(x: min(max(saved.minX, screen.minX), screen.maxX - width),
                  y: min(max(saved.minY, screen.minY), screen.maxY - height),
                  width: width, height: height)
}

/// Where Front sits on the screen.
public enum FrontPlacement: String, CaseIterable, Sendable {
    /// Over every window, where the user put it.
    case whole
    /// One half of the screen, so that macOS can tile another app on the other half.
    case leftHalf, rightHalf

    public var title: String {
        switch self {
        case .whole: "Whole Screen"
        case .leftHalf: "Left Half"
        case .rightHalf: "Right Half"
        }
    }

    public var isHalf: Bool { self != .whole }

    /// What the shortcut for whole or half makes of it: a half from the whole screen, the whole screen from either half.
    public func switched(half: FrontPlacement) -> FrontPlacement { isHalf ? .whole : half }
}

/// Front's frame. A half is that half of the screen the window is on (as `panelFrame` places it), the primary screen without a saved
/// frame, split on a whole point so that two halves neither overlap nor leave a gap.
public func frontFrame(_ placement: FrontPlacement, saved: CGRect?, screens: [CGRect]) -> CGRect {
    let frame = panelFrame(saved: saved, screens: screens)
    guard placement.isHalf else { return frame }
    func overlap(_ screen: CGRect) -> CGFloat {
        let shared = screen.intersection(frame)
        return shared.isNull ? 0 : shared.width * shared.height
    }
    guard let screen = screens.max(by: { overlap($0) < overlap($1) }) else { return frame }
    let middle = (screen.minX + screen.width / 2).rounded(.down)
    return placement == .leftHalf
        ? CGRect(x: screen.minX, y: screen.minY, width: middle - screen.minX, height: screen.height)
        : CGRect(x: middle, y: screen.minY, width: screen.maxX - middle, height: screen.height)
}

public enum SlideOut {
    /// Narrower, panels would have no room for their controls.
    public static let narrowest: CGFloat = 420
    /// Its row of icons: every tab, then the tab wheel, Mold, the bell, Settings and the pin at the right of the first row.
    public static let iconWidth: CGFloat = 26, spacing: CGFloat = 2, rowHeight: CGFloat = 26, edge: CGFloat = 8, tools = 5

    /// How many tab icons go in a row of a panel this wide.
    public static func columns(width: CGFloat) -> Int {
        let room = width - edge * 2 - CGFloat(tools) * iconWidth
        return max(Int((room + spacing) / (iconWidth + spacing)), 1)
    }

    /// The rows that all tabs take, so that none is left out or has to be scrolled to.
    public static func rows(tabs: Int, width: CGFloat) -> Int {
        let columns = columns(width: width)
        return max((tabs + columns - 1) / columns, 1)
    }

    /// The height of the icons above the tab, with a little room below them.
    public static func barHeight(tabs: Int, width: CGFloat) -> CGFloat { CGFloat(rows(tabs: tabs, width: width)) * rowHeight + 4 }
}

/// The slide-out panel: about a third of `screen` (a visible frame), along its right edge, or just past that edge while out of sight.
public func slideOutFrame(in screen: CGRect, isOut: Bool = true) -> CGRect {
    let width = min(max((screen.width / 3).rounded(), SlideOut.narrowest), screen.width)
    return CGRect(x: isOut ? screen.maxX - width : screen.maxX, y: screen.minY, width: width, height: screen.height)
}
