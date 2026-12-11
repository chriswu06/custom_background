import AppKit
import SwiftUI
import UnderlayCore

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let demo: Bool
    private let settings = AppSettings()
    private let auxWindows = AuxWindows()
    private var store: CalendarStore?
    private var controller: OverlayController?
    private var menuBar: MenuBarController?
    private var hotKey: HotKey?

    init(demo: Bool) {
        self.demo = demo
        super.init()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        let geometry = WeekGeometry(calendar: .current)
        let service: any CalendarService = demo
            ? DemoCalendarService(now: Date(), geometry: geometry)
            : EmptyCalendarService()
        let store = CalendarStore(service: service, geometry: geometry)
        store.hiddenCalendarIDs = settings.hiddenCalendarIDs
        let controller = OverlayController(settings: settings, store: store,
                                           rootView: AnyView(WeekView(store: store)))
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
