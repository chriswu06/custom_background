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
        let controller = OverlayController(settings: settings, store: store,
                                           rootView: AnyView(WeekView(store: store, actions: .none)))
        self.store = store
        self.controller = controller
        menuBar = MenuBarController(controller: controller, auxWindows: auxWindows, showsSignIn: !demo)
        let hotKey = HotKey { [weak controller] in controller?.cycle() }
        self.hotKey = hotKey
        menuBar?.hotKey = hotKey
        controller.visibility = settings.visibility
    }

    func applicationWillTerminate(_ notification: Notification) {
        hotKey?.unregister()
    }
}
