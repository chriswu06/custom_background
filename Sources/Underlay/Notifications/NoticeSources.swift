import AppKit
import UnderlayCore

/// Watches what can be announced without a panel being open, as far as the user's switches want it. The Terminal
/// panel announces its commands itself.
@MainActor @Observable
final class NoticeSources {
    private(set) var calendar: CalendarWatch?
    private(set) var messages: MessagesWatch?
    private(set) var calls: CallsWatch?

    @ObservationIgnored private let settings: AppSettings
    @ObservationIgnored private let center: NoticeCenter
    @ObservationIgnored private let context: PanelContext
    @ObservationIgnored private var isSignedIn = false
    @ObservationIgnored private var claude: ClaudeNotices?
    @ObservationIgnored private var spotify: SpotifyNotices?

    init(settings: AppSettings, center: NoticeCenter, context: PanelContext) {
        self.settings = settings
        self.center = center
        self.context = context
        update()
    }

    /// Follows the account. `problem` is why the calendar went away, if the user didn't choose to leave.
    func use(_ store: CalendarStore?, problem: String?) {
        guard !context.isDemo else { return }
        isSignedIn = store != nil
        if let store {
            if let calendar { calendar.use(store) } else {
                calendar = CalendarWatch(store: store, settings: settings, post: { [center] in center.post($0) })
            }
        } else if let problem {
            center.post(Notice(id: "calendar/problem", kind: .calendar, title: "Calendar reminders have stopped", body: problem,
                               date: .now, target: .panel(.calendar, item: nil)))
        }
        update()
    }

    /// Follows a change in Settings.
    func update() {
        guard !context.isDemo else { return }
        if isSignedIn, isOn(.calendar) { calendar?.start() } else { calendar?.stop() }
        calendar?.settingsChanged()
        if isOn(.messages) != (messages != nil) {
            messages?.stop()
            messages = isOn(.messages) ? watchMessages() : nil
        }
        if isOn(.calls) != (calls != nil) {
            calls?.stop()
            calls = isOn(.calls) ? watchCalls() : nil
        }
        if isOn(.claude) != (claude != nil) {
            claude?.stop()
            claude = isOn(.claude) ? ClaudeNotices(notify: context.notify) : nil
        }
        if isOn(.spotify) != (spotify != nil) {
            spotify?.stop()
            spotify = isOn(.spotify) ? SpotifyNotices(notify: context.notify) : nil
        }
    }

    private func watchMessages() -> MessagesWatch {
        let contacts = ContactsBook.shared(isDemo: false)
        let watch = MessagesWatch(source: SharedMessages.current(isDemo: false).source, names: { contacts.names }, defaults: .standard, post: context.notify)
        watch.run()
        return watch
    }

    private func watchCalls() -> CallsWatch {
        let contacts = ContactsBook.shared(isDemo: false)
        let watch = CallsWatch(source: CallsFile(), names: { contacts.names }, defaults: .standard, post: context.notify)
        watch.run()
        return watch
    }

    private func isOn(_ kind: NoticeKind) -> Bool { settings.offeredNotices(kind)?.isOn == true }

    /// For demo mode.
    static func examples(now: Date) -> [Notice] {
        [Notice(id: "demo/terminal", kind: .terminal, title: "“make” finished", body: "After 2 min 14 s · ~/website",
                date: now.addingTimeInterval(-2400), target: .panel(.terminal, item: nil)),
         Notice(id: "demo/claude", kind: .claude, title: "“Tidy up the recipes” needs you", body: "recipes",
                date: now.addingTimeInterval(-900), target: .panel(.claude, item: nil)),
         Notice(id: "demo/messages", kind: .messages, title: "Sam · Boat Weekend", body: "Then eleven. Here’s the list: https://example.com/boat",
                date: now.addingTimeInterval(-600), target: .panel(.messages, item: "demo/boat")),
         Notice(id: "demo/call", kind: .calls, title: "Sam Reed", body: "Missed phone call", date: now.addingTimeInterval(-1500),
                target: .panel(.calls, item: nil)),
         Notice(id: "demo/event", kind: .calendar, title: "Walk with Sam", body: "Harbor",
                date: now.addingTimeInterval(-60), target: .day(now))]
    }
}

extension AppSettings {
    /// Nil for a kind whose panel is turned off or doesn't exist yet.
    @MainActor func offeredNotices(_ kind: NoticeKind) -> NoticePreferences? {
        PanelRegistry.built.contains(kind.panel) && !disabledPanels.contains(kind.panel) ? noticePreferences(kind) : nil
    }
}

/// Asks Claude Code for its sessions now and then, also those that run elsewhere on this Mac.
@MainActor
private final class ClaudeNotices {
    private static let pause = Duration.seconds(15)
    /// While no session runs, or without Claude Code.
    private static let longPause = Duration.seconds(60)

    private var loop: Task<Void, Never>?

    init(notify: @escaping (Notice) -> Void) {
        loop = Task {
            var watch = SessionWatch()
            while !Task.isCancelled {
                guard let command = ClaudeCommand.find() else {
                    try? await Task.sleep(for: Self.longPause)
                    continue
                }
                let list = ClaudeSessionList(hiding: ClaudeModel.chatFolder()) { arguments in
                    try await ToolRun.output(of: command.executable, arguments, environment: command.environment, folder: .homeDirectory)
                }
                await list.refresh()
                guard !Task.isCancelled else { return }
                let sessions = list.sessions ?? []
                if list.problem == nil, list.sessions != nil {
                    let active = Self.activeApp
                    for notice in watch.update(sessions, at: .now) where !Self.isInFront(notice, of: sessions, active) { notify(notice) }
                }
                try? await Task.sleep(for: sessions.contains(where: \.isRunning) ? Self.pause : Self.longPause)
            }
        }
    }

    func stop() { loop?.cancel() }

    /// The app the user is in, unless that is Underlay, which knows better what it shows.
    private static var activeApp: pid_t? {
        NSWorkspace.shared.frontmostApplication.map(\.processIdentifier).flatMap { $0 == getpid() ? nil : $0 }
    }

    /// The session runs in a window of the active app.
    private static func isInFront(_ notice: Notice, of sessions: [ClaudeSession], _ app: pid_t?) -> Bool {
        guard let app, case .panel(_, let id) = notice.target,
              let process = sessions.first(where: { $0.id == id })?.processID else { return false }
        return RunningProcess(id: process).belongs(to: app)
    }
}

/// Listens to what the Spotify app tells every app. This needs no permission, and doesn't ask Spotify anything.
@MainActor
private final class SpotifyNotices: NSObject {
    private var watch = SongWatch()
    private let notify: (Notice) -> Void

    init(notify: @escaping (Notice) -> Void) {
        self.notify = notify
        super.init()
        DistributedNotificationCenter.default().addObserver(
            self, selector: #selector(playerChanged), name: LocalSpotify.playerChanged, object: nil, suspensionBehavior: .deliverImmediately)
    }

    func stop() { DistributedNotificationCenter.default().removeObserver(self) }

    @objc private func playerChanged(_ notification: Notification) {
        if let notice = watch.update(notification.userInfo ?? [:], now: .now) { notify(notice) }
    }
}
