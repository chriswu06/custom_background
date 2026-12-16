import AppKit
import SwiftUI
import UnderlayCore

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let demo: Bool
    private let snapshotPath: String?
    private let settings = AppSettings()
    private let auxWindows = AuxWindows()
    private let notices: NoticeCenter
    private var alerts: MacAlerts?
    private var sources: NoticeSources?
    private var account: AccountSession?
    private var controller: OverlayController?
    private var menuBar: MenuBarController?
    private var settingsModel: SettingsModel?
    private var capture: QuickCapture?
    private let leaveBy: LeaveByModel
    private var editorHasEdits = false

    init(demo: Bool, snapshotPath: String? = nil) {
        self.demo = demo
        self.snapshotPath = snapshotPath
        leaveBy = LeaveByModel(service: demo ? DemoTravel() as any TravelService : AppleMaps(), defaults: demo ? nil : .standard, hoursAhead: demo ? 7 * 24 : 24)
        if demo { leaveBy.start = DemoTravel.home }
        notices = NoticeCenter { [settings] in settings.offeredNotices($0) }
        super.init()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        let geometry = settings.geometry
        if snapshotPath == nil { OneUnderlay.listen { [weak self] in self?.reopen() } }
        if demo {
            let tasks = TaskStore(service: DemoTaskService(now: Date(), geometry: geometry), geometry: geometry)
            let store = CalendarStore(service: DemoCalendarService(now: Date(), geometry: geometry), geometry: geometry,
                                      tasks: tasks)
            if let snapshotPath {
                let arguments = CommandLine.arguments
                let panel = arguments.firstIndex(of: "--panel").flatMap { arguments.dropFirst($0 + 1).first }.flatMap(PanelID.init)
                Task { if let panel { await Snapshot.write(panel, to: snapshotPath) } else { await Snapshot.write(store: store, to: snapshotPath) } }
                return
            }
            startOverlay { overlay in
                AnyView(DemoView(store: store, overlay: overlay, actions: actions(for: store)).environment(leaveBy))
            }
            use(store)
        } else {
            let account = AccountSession(
                configDirectory: ClientConfigStore.defaultDirectory, tokens: KeychainRefreshTokenStore(),
                transport: URLSession.underlay, geometry: geometry,
                openURL: { [weak self] url in await self?.openInBrowser(url) })
            account.onStoreChange = { [weak self] store in self?.use(store) }
            self.account = account
            startOverlay { overlay in
                AnyView(AccountView(account: account, overlay: overlay) { [weak self] store in
                    self?.actions(for: store) ?? .none
                }.environment(leaveBy))
            }
            Task {
                await account.start()
                if account.store == nil { showSignIn() }
            }
        }
    }

    private func startOverlay(content: (OverlayState) -> AnyView) {
        DockIcon.setMenu(shows: !demo && settings.showsInDock)
        let controller = OverlayController(settings: settings, notices: notices, isDemo: demo,
                                           openSettings: { [weak self] in self?.showSettings(page: $0, panel: $1) },
                                           calendar: content)
        self.controller = controller
        leaveBy.openRoute = controller.host.context.showMap
        leaveBy.openSettings = { [weak self] in self?.showSettings(page: .panels, panel: .calendar) }
        let alerts = MacAlerts(isDemo: demo) { [weak controller] in controller?.open($0) }
        self.alerts = alerts
        CallAlertWatch.shared.alerts = alerts
        alerts.onCall = { CallAlertWatch.shared.choose($0) }
        notices.alert = { alerts.show($0) }
        let sources = NoticeSources(settings: settings, center: notices, context: controller.host.context)
        self.sources = sources
        if demo { NoticeSources.examples(now: .now).forEach(notices.post) }
        let switcher = TabSwitcher(favorites: controller.host.favorites, shortcuts: { [settings] in settings.shortcuts },
                                   current: { [weak controller] in
                                       controller.flatMap { $0.slidePanel ?? ($0.visibility == .front ? $0.host.context.overlay.panel : nil) }
                                   },
                                   open: { [weak controller] id in
                                       // The slide-out panel switches its own tab, as Front does.
                                       if controller?.showInSlide(id) == true { return }
                                       controller?.open(id)
                                       // Front may already be open, with the keyboard in another app.
                                       controller?.host.view.window?.makeKeyAndOrderFront(nil)
                                       NSApp.activate()
                                       controller?.host.select(id)
                                   })
        controller.host.setOpenWheel { switcher.openWheel() }
        controller.host.setOpenSettings { [weak self] in self?.showSettings() }
        let capture = QuickCapture(model: CaptureModel(tasks: { [weak controller] in controller?.store?.tasks },
                                                       loadTasks: { [weak controller] in controller?.refreshNow() },
                                                       addNote: { [demo] in SharedNotes.store(isDemo: demo).addGeneralNote($0) }))
        self.capture = capture
        let shortcuts = settings.shortcuts
        let hotKeys: [PanelShortcuts.Role: HotKey] = [
            .cycle: HotKey(shortcuts[.cycle]) { [weak controller] in controller?.cycle() },
            .wheel: HotKey(shortcuts[.wheel], onRelease: { switcher.releaseWheel() }) { switcher.pressWheel() },
            .palette: HotKey(shortcuts[.palette]) { switcher.pressPalette() },
            .capture: HotKey(shortcuts[.capture]) { capture.toggle() },
            .slide: HotKey(shortcuts[.slide]) { [weak controller] in controller?.toggleSlide() },
            // Through the menu, which tells Settings, so that its page shows the change.
            .half: HotKey(shortcuts[.half]) { [weak self] in self?.menuBar?.switchWholeOrHalf() },
        ]
        settingsModel = SettingsModel(settings: settings, account: account, controller: controller, alerts: alerts,
                                      sources: sources, leaveBy: leaveBy, hotKeys: hotKeys,
                                      onCalendarChange: { [weak self] in self?.calendarSettingsChanged() })
        menuBar = MenuBarController(controller: controller, settings: settingsModel, hotKeys: hotKeys, account: account, openWheel: { switcher.openWheel() },
                                    openCapture: { capture.open() },
                                    onSignIn: { [weak self] in self?.showSignIn() },
                                    onSettings: { [weak self] in self?.showSettings() })
        controller.visibility = settings.visibility
        for name in [Notification.Name.NSSystemTimeZoneDidChange, NSLocale.currentLocaleDidChangeNotification] {
            NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.calendarSettingsChanged() }
            }
        }
    }

    /// The user traveled, or changed how times or weeks look, here or in System Settings.
    private func calendarSettingsChanged() {
        NSTimeZone.resetSystemTimeZone()
        let geometry = settings.geometry
        account?.geometry = geometry
        controller?.store?.use(geometry)
    }

    /// Points the overlay at another account's calendar, or at none after signing out.
    private func use(_ store: CalendarStore?) {
        store?.hiddenCalendarIDs = settings.hiddenCalendarIDs
        store?.tasks?.hiddenListIDs = settings.hiddenTaskListIDs
        controller?.store = store
        sources?.use(store, problem: account?.message)
        // It belongs to the previous store.
        auxWindows.close(id: "editor")
        if store == nil { showSignIn() } else { auxWindows.close(id: "signin") }
    }

    private func showSignIn() {
        guard let account else { return }
        auxWindows.show(id: "signin", title: "Sign In", size: SignInView.size, content: SignInView(account: account))
    }

    /// A click on the Dock icon brings the background back, whatever the window was showing.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        reopen()
        return false
    }

    /// A click on the running app, or a second Underlay handing over: back to Translucent.
    private func reopen() { controller?.visibility = .translucent }

    @objc func openSettingsFromMenu(_ sender: Any?) { showSettings() }

    private func showSettings(page: SettingsModel.Page? = nil, panel: PanelID? = nil) {
        guard let settingsModel else { return }
        if let page { settingsModel.page = page }
        if let panel { settingsModel.panel = panel }
        if auxWindows.reveal(id: "settings") { return }
        auxWindows.show(id: "settings", title: "Settings", size: SettingsView.size, band: SettingsView.bandHeight,
                        content: SettingsView(model: settingsModel) { [weak self] in self?.showSignIn() })
    }

    private func openInBrowser(_ url: URL) {
        // In Front the overlay would cover the browser.
        if controller?.visibility == .front { controller?.visibility = .translucent }
        NSWorkspace.shared.open(url)
    }

    private func actions(for store: CalendarStore) -> WeekActions {
        WeekActions(
            editEvent: { [weak self] event in
                self?.showEditor(store: store, draft: EventDraft(event: event, calendar: store.geometry.calendar), original: event)
            },
            newEvent: { [weak self] slot in
                let writable = store.calendars.filter(\.isWritable)
                guard let calendar = writable.first(where: { $0.primary == true }) ?? writable.first else { return }
                let start = slot ?? store.geometry.calendar.nextDate(after: Date(), matching: DateComponents(minute: 0),
                                                              matchingPolicy: .nextTime) ?? Date()
                self?.showEditor(store: store, draft: .new(start: start, calendarID: calendar.id), original: nil)
            },
            editTask: { [weak self] task in
                guard let tasks = store.tasks else { return }
                self?.showTaskEditor(store: tasks, draft: TaskDraft(task: task, calendar: store.geometry.calendar),
                                     original: task)
            },
            newTask: { [weak self] in
                guard let tasks = store.tasks, let list = tasks.lists.first else { return }
                self?.showTaskEditor(store: tasks, draft: TaskDraft(day: Date(), listID: list.id), original: nil)
            },
            commitDrag: { event, start, end in Self.commitDrag(event, start: start, end: end, store: store) })
    }

    private static func commitDrag(_ event: CalendarEvent, start: Date, end: Date, store: CalendarStore) {
        let calendar = store.geometry.calendar
        guard start != event.start.resolvedDate(in: calendar) || end != event.end.resolvedDate(in: calendar) else {
            return
        }
        var scope = RecurrenceScope.thisEvent
        if event.recurringEventId != nil {
            guard let choice = Prompts.recurrenceScope(title: "Move recurring event") else { return }
            scope = choice
        }
        var sendUpdates = SendUpdates.none
        if !event.otherGuests.isEmpty {
            guard let choice = Prompts.sendUpdates(title: "Send updates to guests?") else { return }
            sendUpdates = choice
        }
        Task { await store.move(event, toStart: start, end: end, scope: scope, sendUpdates: sendUpdates) }
    }

    private func showEditor(store: CalendarStore, draft: EventDraft, original: CalendarEvent?) {
        // Another click must not throw away what is being typed.
        if editorHasEdits, auxWindows.reveal(id: "editor") { return }
        editorHasEdits = false
        let editor = EventEditorView(draft: draft, original: original, store: store,
                                     onEdited: { [weak self] in self?.editorHasEdits = true },
                                     close: { [weak self] in self?.auxWindows.close(id: "editor") })
        auxWindows.show(id: "editor", title: original == nil ? "New Event" : "Edit Event",
                        size: CGSize(width: 460, height: 560), content: editor)
    }

    private func showTaskEditor(store: TaskStore, draft: TaskDraft, original: GoogleTask?) {
        if editorHasEdits, auxWindows.reveal(id: "editor") { return }
        editorHasEdits = false
        let editor = TaskEditorView(draft: draft, original: original, store: store,
                                    onEdited: { [weak self] in self?.editorHasEdits = true },
                                    close: { [weak self] in self?.auxWindows.close(id: "editor") })
        auxWindows.show(id: "editor", title: original == nil ? "New Task" : "Edit Task",
                        size: CGSize(width: 460, height: 400), content: editor)
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        let work = controller?.host.runningWork ?? []
        return work.isEmpty || Prompts.endWork(title: "Quit Underlay?", work: work, button: "Quit") ? .terminateNow : .terminateCancel
    }

    func applicationWillTerminate(_ notification: Notification) {
        controller?.host.shutDown()
    }
}
