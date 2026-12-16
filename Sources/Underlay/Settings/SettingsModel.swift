import AppKit
import UnderlayCore

/// The settings window's state. Every change is saved and takes effect at once.
@MainActor @Observable
final class SettingsModel {
    enum Page: String, CaseIterable, Identifiable {
        case account, appearance, shortcuts, panels, notifications, permissions, general

        var id: Self { self }
        var title: String { rawValue.capitalized }

        var symbolName: String {
            switch self {
            case .account: "person.crop.circle"
            case .appearance: "circle.lefthalf.filled"
            case .shortcuts: "keyboard"
            case .panels: "square.grid.2x2"
            case .notifications: "bell"
            case .permissions: "lock.shield"
            case .general: "gearshape"
            }
        }
    }

    var page = Page.account
    /// The one whose settings the Panels page shows; nil for the tab wheel.
    var panel: PanelID? = .calendar

    @ObservationIgnored let settings: AppSettings
    /// Nil in demo mode.
    @ObservationIgnored let account: AccountSession?
    @ObservationIgnored let controller: OverlayController
    @ObservationIgnored let alerts: MacAlerts
    @ObservationIgnored let sources: NoticeSources
    @ObservationIgnored let leaveBy: LeaveByModel
    @ObservationIgnored private let hotKeys: [PanelShortcuts.Role: HotKey]
    /// Called when weeks, dates or times should look different.
    @ObservationIgnored private let onCalendarChange: () -> Void

    init(settings: AppSettings, account: AccountSession?, controller: OverlayController, alerts: MacAlerts, sources: NoticeSources,
         leaveBy: LeaveByModel, hotKeys: [PanelShortcuts.Role: HotKey], onCalendarChange: @escaping () -> Void) {
        self.settings = settings
        self.account = account
        self.controller = controller
        self.alerts = alerts
        self.sources = sources
        self.leaveBy = leaveBy
        self.hotKeys = hotKeys
        self.onCalendarChange = onCalendarChange
        theme = settings.theme
        opacity = settings.opacity
        backgroundShows = settings.backgroundShows
        frontPlacement = settings.frontPlacement
        clock = settings.clock
        weekStart = settings.weekStart
        decorations = settings.decorations
        clay = settings.clay
        clayFolder = settings.clayFolder
        showsInDock = settings.showsInDock
        shortcuts = settings.shortcuts
        panelOrder = PanelList.completed(settings.panelOrder)
        disabledPanels = settings.disabledPanels
        notices = Dictionary(uniqueKeysWithValues: NoticeKind.allCases.map { ($0, settings.noticePreferences($0)) })
        eventLead = settings.eventLead
        takenKeys = Self.taken(hotKeys)
        applyTheme()
    }

    // MARK: Appearance

    var theme: Theme { didSet { settings.theme = theme; applyTheme() } }
    var opacity: Double { didSet { controller.setOpacity(opacity) } }
    var backgroundShows: BackgroundContent { didSet { controller.setBackgroundShows(backgroundShows) } }
    var frontPlacement: FrontPlacement { didSet { controller.setPlacement(frontPlacement) } }
    var clock: ClockStyle { didSet { settings.clock = clock; onCalendarChange() } }
    var weekStart: WeekStart { didSet { settings.weekStart = weekStart; onCalendarChange() } }
    var decorations: Decorations { didSet { settings.decorations = decorations; controller.reloadDecoration() } }
    var clay: ClayStyle { didSet { settings.clay = clay; controller.reloadDecoration() } }
    var clayFolder: Bool { didSet { settings.clayFolder = clayFolder; controller.reloadDecoration() } }
    var showsInDock: Bool { didSet { settings.showsInDock = showsInDock; DockIcon.set(shows: showsInDock) } }

    private func applyTheme() {
        controller.followWallpaper(theme == .wallpaper)
        NSApp.appearance = switch theme {
        case .system: nil
        case .light: NSAppearance(named: .aqua)
        case .dark: NSAppearance(named: .darkAqua)
        // Until the wallpaper is known; then the controller sets it.
        case .wallpaper: NSApp.appearance
        }
    }

    // MARK: Shortcuts

    private(set) var shortcuts: PanelShortcuts
    /// The shortcut waiting for its new keys.
    private(set) var recording: PanelShortcuts.Role?
    /// Why the last keys pressed were not taken.
    private(set) var refusal: (role: PanelShortcuts.Role, reason: String)?
    /// The global shortcuts whose keys another app already has.
    private(set) var takenKeys: Set<PanelShortcuts.Role>
    @ObservationIgnored private var keyMonitor: Any?

    func record(_ role: PanelShortcuts.Role) {
        stopRecording()
        refusal = nil
        recording = role
        hotKeys.values.forEach { $0.pause() }
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            MainActor.assumeIsolated { self?.take(event) }
            return nil
        }
    }

    func stopRecording() {
        guard recording != nil else { return }
        recording = nil
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
        keyMonitor = nil
        registerKeys()
    }

    private func registerKeys() {
        // All are let go first, as two may have swapped their keys.
        hotKeys.values.forEach { $0.pause() }
        for (role, key) in hotKeys { key.use(shortcuts[role]) }
        takenKeys = Self.taken(hotKeys)
    }

    private static func taken(_ keys: [PanelShortcuts.Role: HotKey]) -> Set<PanelShortcuts.Role> {
        Set(keys.filter { !$0.value.isRegistered }.keys)
    }

    private func take(_ event: NSEvent) {
        guard let role = recording else { return }
        let modifiers = Shortcut.Modifiers(event.modifierFlags)
        if event.keyCode == 53, modifiers.isEmpty { return stopRecording() }
        let label = Shortcut.label(keyCode: event.keyCode, characters: event.characters(byApplyingModifiers: []) ?? "")
        let shortcut = Shortcut(keyCode: event.keyCode, modifiers: modifiers, keyLabel: label)
        if let problem = shortcuts.problem(setting: role, to: shortcut) {
            refusal = (role, problem)
        } else if HotKey.isUsedByMacOS(shortcut) {
            refusal = (role, "macOS already uses \(shortcut.title).")
        } else {
            refusal = nil
            shortcuts[role] = shortcut
            settings.shortcuts = shortcuts
        }
        stopRecording()
    }

    func restoreShortcuts() {
        stopRecording()
        refusal = nil
        shortcuts = .standard
        settings.shortcuts = shortcuts
        registerKeys()
    }

    // MARK: Panels

    private var panelOrder: [PanelID]
    private var disabledPanels: Set<PanelID>

    /// Every finished panel, on or off, in order.
    var panels: [PanelID] { panelOrder.filter(PanelRegistry.built.contains) }

    func movePanels(from source: IndexSet, to destination: Int) {
        var order = panels
        order.move(fromOffsets: source, toOffset: destination)
        panelOrder = PanelList.completed(order)
        settings.panelOrder = panelOrder
        controller.host.reload()
    }

    func isOn(_ id: PanelID) -> Bool { !disabledPanels.contains(id) }

    func setOn(_ id: PanelID, _ isOn: Bool) {
        if isOn {
            disabledPanels.remove(id)
        } else {
            if let work = controller.host.runningWork(in: id),
               !Prompts.endWork(title: "Turn off \(id.title)?", work: [work], button: "Turn Off") { return }
            disabledPanels.insert(id)
        }
        settings.disabledPanels = disabledPanels
        controller.host.reload()
        sources.update()
    }

    // MARK: Notifications

    private var notices: [NoticeKind: NoticePreferences]
    var eventLead: Int { didSet { settings.eventLead = eventLead; sources.update() } }

    func isOffered(_ kind: NoticeKind) -> Bool { panels.contains(kind.panel) && isOn(kind.panel) }

    func notices(_ kind: NoticeKind) -> NoticePreferences { notices[kind] ?? kind.standard }

    func setNotices(_ kind: NoticeKind, _ part: WritableKeyPath<NoticePreferences, Bool>, _ isOn: Bool) {
        var preferences = notices(kind)
        preferences[keyPath: part] = isOn
        notices[kind] = preferences
        settings.setNoticePreferences(preferences, for: kind)
        sources.update()
        if isOn, preferences.isOn, preferences.asAlert, part != \.inFeed { Task { await alerts.askIfNeeded() } }
    }
}
