import AppKit
import SwiftUI
import UnderlayCore

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let demo: Bool
    private let snapshotPath: String?
    private let settings = AppSettings()
    private let auxWindows = AuxWindows()
    private var store: CalendarStore?
    private var controller: OverlayController?
    private var menuBar: MenuBarController?
    private var hotKey: HotKey?

    init(demo: Bool, snapshotPath: String? = nil) {
        self.demo = demo
        self.snapshotPath = snapshotPath
        super.init()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        let geometry = WeekGeometry(calendar: .current)
        let service: any CalendarService = demo
            ? DemoCalendarService(now: Date(), geometry: geometry)
            : EmptyCalendarService()
        let store = CalendarStore(service: service, geometry: geometry)
        if let snapshotPath {
            Task { await Snapshot.write(store: store, to: snapshotPath) }
            return
        }
        store.hiddenCalendarIDs = settings.hiddenCalendarIDs
        NSApp.mainMenu = EditMenu.make()
        let controller = OverlayController(settings: settings, store: store,
                                           rootView: AnyView(WeekView(store: store, actions: actions(for: store))))
        self.store = store
        self.controller = controller
        menuBar = MenuBarController(controller: controller, auxWindows: auxWindows, showsSignIn: !demo)
        let hotKey = HotKey { [weak controller] in controller?.cycle() }
        self.hotKey = hotKey
        menuBar?.hotKey = hotKey
        controller.visibility = settings.visibility
    }

    private func actions(for store: CalendarStore) -> WeekActions {
        WeekActions(
            editEvent: { [weak self] event in
                self?.showEditor(store: store, draft: EventDraft(event: event, calendar: .current), original: event)
            },
            newEvent: { [weak self] slot in
                let writable = store.calendars.filter(\.isWritable)
                guard let calendar = writable.first(where: { $0.primary == true }) ?? writable.first else { return }
                let start = slot ?? Calendar.current.nextDate(after: Date(), matching: DateComponents(minute: 0),
                                                              matchingPolicy: .nextTime) ?? Date()
                self?.showEditor(store: store, draft: .new(start: start, calendarID: calendar.id), original: nil)
            },
            commitDrag: { event, start, end in Self.commitDrag(event, start: start, end: end, store: store) })
    }

    private static func commitDrag(_ event: CalendarEvent, start: Date, end: Date, store: CalendarStore) {
        guard start != event.start.resolvedDate(in: .current) || end != event.end.resolvedDate(in: .current) else {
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
        let editor = EventEditorView(draft: draft, original: original, store: store) { [weak self] in
            self?.auxWindows.close(id: "editor")
        }
        auxWindows.show(id: "editor", title: original == nil ? "New Event" : "Edit Event",
                        size: CGSize(width: 460, height: 560), content: editor)
    }

    func applicationWillTerminate(_ notification: Notification) {
        hotKey?.unregister()
    }
}
