import AppKit
import SwiftUI
import UnderlayCore

@MainActor
final class OverlayController: NSObject, NSWindowDelegate {
    private let settings: AppSettings
    /// The calendar to keep in sync while the overlay is visible; nil while signed out.
    var store: CalendarStore? {
        didSet {
            guard store !== oldValue else { return }
            host.context.overlay.calendar = store
            oldValue?.stopPolling()
            if visibility != .invisible { store?.startPolling() }
        }
    }
    private let panel: OverlayPanel
    /// True while the controller itself moves the panel, so those moves are not saved as user choices.
    private var isSettingFrame = false
    private var dropCheck: Task<Void, Never>?

    /// Right below the desktop icons, so only the wallpaper is behind it. (The Dock and wallpaper
    /// apps have windows on the layers just above `desktopWindow`.)
    private static let backgroundLevel = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopIconWindow)) - 1)

    let host: PanelHost
    private let season = SeasonScreen()

    var visibility: OverlayVisibility = .invisible {
        didSet { applyVisibility(from: oldValue) }
    }

    init(settings: AppSettings, notices: NoticeCenter, isDemo: Bool, openSettings: @escaping (SettingsModel.Page, PanelID?) -> Void,
         calendar: (OverlayState) -> AnyView) {
        self.settings = settings
        panel = OverlayPanel(contentRect: panelFrame(saved: settings.panelFrame, screens: Self.visibleFrames()))
        // Filled in below: they need the finished controller.
        var showTranslucent: () -> Void = {}
        var select: (PanelID) -> Void = { _ in }
        var showCalendar: (Date) -> Void = { _ in }
        var showCode: (String?) -> Void = { _ in }
        var notify: (Notice) -> Void = { _ in }
        var openTarget: (Notice.Target) -> Void = { _ in }
        let state = OverlayState()
        let calendarView = NSHostingView(rootView: calendar(state))
        calendarView.sizingOptions = [] // the panel's size is the user's, never the content's
        host = PanelHost(settings: settings,
                         context: PanelContext(overlay: state, isDemo: isDemo, showTranslucent: { showTranslucent() },
                                               openSettings: { openSettings(.panels, $0) }, showCalendar: { showCalendar($0) },
                                               showCode: { showCode($0) },
                                               notify: { notify($0) }),
                         calendar: calendarView,
                         notices: NoticeFeed(center: notices, open: { openTarget($0) }, openSettings: { openSettings(.notifications, nil) }),
                         select: { select($0) })
        super.init()
        showTranslucent = { [weak self] in
            guard let self, visibility == .front else { return }
            visibility = .translucent
        }
        select = { [weak self] in self?.host.select($0) }
        showCalendar = { [weak self] date in
            self?.store?.show(weekOf: date)
            self?.open(.calendar)
        }
        showCode = { [weak self] in self?.openCode($0) }
        notify = { [weak self] notice in
            if self?.host.isShowing(notice.target) != true { notices.post(notice) }
        }
        openTarget = { [weak self] in self?.open($0) }

        let effect = NSVisualEffectView()
        effect.material = .hudWindow
        effect.blendingMode = .behindWindow
        effect.state = .active
        effect.wantsLayer = true
        effect.layer?.cornerRadius = FrontBackdrop.radius
        effect.layer?.masksToBounds = true
        host.view.frame = effect.bounds
        host.view.autoresizingMask = [.width, .height]
        effect.addSubview(host.view)
        panel.contentView = effect
        panel.delegate = self
        panel.onCancel = { [weak self] in
            guard let self, visibility == .front, !host.handleCancel() else { return }
            visibility = .translucent
        }
        _ = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            MainActor.assumeIsolated { self?.handleKey(event) ?? false } ? nil : event
        }

        // Observers capture self weakly and the controller lives for the whole app run, so the
        // tokens are not kept.
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification,
                                            object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.revalidateFrame() }
        }
        for name in [NSApplication.didBecomeActiveNotification, NSApplication.didResignActiveNotification,
                     .NSProcessInfoPowerStateDidChange, .NSCalendarDayChanged] {
            NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.reloadDecoration() }
            }
        }
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.reloadDecoration() }
        }
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.refreshAfterWake() }
        }
    }

    func cycle() { visibility = visibility.next }

    /// Goes to Front on this panel.
    func open(_ id: PanelID) {
        settings.lastPanel = id
        if visibility == .front { host.showFront(id) } else { visibility = .front }
    }

    /// Goes to what a notice is about.
    func open(_ target: Notice.Target) {
        switch target {
        case .day(let date): host.context.showCalendar(date)
        case .panel(let id, let item):
            open(id)
            if let item { host.reveal(item, in: id) }
        }
    }

    /// In the VS Code panel, or in VS Code itself if the panel is turned off.
    private func openCode(_ path: String?) {
        guard host.has(.vscode) else {
            do { try VSCodeApp.open(path.map { [$0] } ?? []) } catch { NSSound.beep() }
            host.context.showTranslucent()
            return
        }
        open(.vscode)
        if let path { host.reveal(path, in: .vscode) }
        host.select(.vscode)
    }

    func setOpacity(_ value: Double) {
        settings.opacity = value
        panel.alphaValue = visibility.effectiveOpacity(userOpacity: settings.opacity)
    }

    func refreshNow() {
        Task { await store?.refresh() }
    }

    // MARK: Window delegate

    /// Saves only what the user drags. macOS also moves windows itself when a display goes away.
    func windowDidMove(_ notification: Notification) {
        guard !isSettingFrame, visibility == .front, Self.isMouseDown else { return }
        dropCheck?.cancel()
        dropCheck = Task { [weak self] in
            // A window drag sends no mouse-up, so wait for the button.
            repeat { try? await Task.sleep(for: .milliseconds(50)) } while Self.isMouseDown && !Task.isCancelled
            guard !Task.isCancelled else { return }
            self?.settle()
        }
    }

    func windowDidEndLiveResize(_ notification: Notification) { settle() }
    func windowDidBecomeKey(_ notification: Notification) { updateSeason() }
    func windowDidResignKey(_ notification: Notification) { updateSeason() }

    /// Forgets the user's position and size.
    func resetPosition() {
        dropCheck?.cancel()
        settings.panelFrame = nil
        revalidateFrame()
    }

    // MARK: Decorations

    func reloadDecoration() {
        host.reloadDecoration()
        updateSeason()
    }

    /// The screen around the overlay is decorated only while the user is in Underlay.
    private func updateSeason() {
        let isInUse = visibility == .front && (NSApp.isActive || panel.isKeyWindow)
        if isInUse, settings.decoratesScreen, settings.decorations != .off, let screen = panel.screen {
            season.show(settings.decorations, in: screen.visibleFrame)
        } else {
            season.hide()
        }
    }

    // MARK: Private

    /// True if the key switched panels or a panel used it.
    private func handleKey(_ event: NSEvent) -> Bool {
        // Editors, Settings and popovers have windows of their own.
        visibility == .front && event.window === panel && host.handleKey(event)
    }

    private static var isMouseDown: Bool { NSEvent.pressedMouseButtons & 1 != 0 }

    /// Every screen's area without the menu bar and Dock, the primary screen first.
    private static func visibleFrames() -> [CGRect] { NSScreen.screens.map(\.visibleFrame) }

    /// Brings the panel fully on screen where it was dropped, and remembers that.
    private func settle() {
        settings.panelFrame = panelFrame(saved: panel.frame, screens: Self.visibleFrames())
        revalidateFrame()
    }

    /// Places the panel from the saved frame without saving the result, so that a display that is
    /// away for a while does not overwrite the user's choice.
    private func revalidateFrame() {
        let frame = panelFrame(saved: settings.panelFrame, screens: Self.visibleFrames())
        guard frame != panel.frame else { return }
        isSettingFrame = true
        panel.setFrame(frame, display: true)
        isSettingFrame = false
        updateSeason()
    }

    private func refreshAfterWake() {
        guard visibility != .invisible else { return }
        refreshNow()
    }

    private func applyVisibility(from previous: OverlayVisibility) {
        settings.visibility = visibility
        panel.alphaValue = visibility.effectiveOpacity(userOpacity: settings.opacity)
        if previous == .front, visibility != .front, panel.isKeyWindow {
            // Give focus back to the previously active app; the background is never key.
            panel.resignKey()
            NSApp.deactivate()
        }
        host.context.overlay.isInteractive = visibility == .front
        if visibility == .front { host.showFront(settings.lastPanel) } else { host.showBackground() }
        panel.ignoresMouseEvents = visibility != .front
        panel.hasShadow = visibility == .front
        switch visibility {
        case .invisible:
            panel.orderOut(nil)
            store?.stopPolling()
        case .translucent:
            panel.level = Self.backgroundLevel
            panel.orderFront(nil)
            store?.startPolling()
        case .front:
            panel.level = .floating
            panel.makeKeyAndOrderFront(nil)
            NSApp.activate()
            store?.startPolling() // from Hidden this starts with a refresh
            if previous != .invisible { refreshNow() }
        }
        updateSeason()
    }
}

/// What the overlay's views need to know about the window around them.
@MainActor @Observable
final class OverlayState {
    /// False in the click-through background, where controls would be dead.
    var isInteractive = false
    /// The signed-in account's calendar, for panels that show some of it; nil while signed out.
    var calendar: CalendarStore?
    /// The panel on screen.
    var panel = PanelID.calendar
    /// The panels to switch between, in order.
    var panels: [PanelID] = [.calendar]
    /// What the tabs say about things not read yet.
    var badges: [PanelID: TabBadge] = [:]
    /// The room the panel bar takes at the right of every panel's header.
    var barWidth: CGFloat = 0
}
