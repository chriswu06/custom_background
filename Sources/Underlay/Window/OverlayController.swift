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

    var visibility: OverlayVisibility = .invisible {
        didSet {
            // Any change of mode ends the slide-out panel at once.
            endSlide()
            applyVisibility(from: oldValue)
        }
    }

    init(settings: AppSettings, notices: NoticeCenter, isDemo: Bool, openSettings: @escaping (SettingsModel.Page, PanelID?) -> Void,
         calendar: (OverlayState) -> AnyView) {
        self.settings = settings
        panel = OverlayPanel(contentRect: panelFrame(saved: settings.panelFrame, screens: Self.visibleFrames()))
        placement = settings.frontPlacement
        // Filled in below: they need the finished controller.
        var showTranslucent: () -> Void = {}
        var stepBack: () -> Void = {}
        var show: (PanelID) -> Void = { _ in }
        var select: (PanelID) -> Void = { _ in }
        var showCalendar: (Date) -> Void = { _ in }
        var showCode: (String?) -> Void = { _ in }
        var showPage: (URL) -> Void = { _ in }
        var showMap: (URL) -> Void = { _ in }
        var notify: (Notice) -> Void = { _ in }
        var focusChanged: () -> Void = {}
        var openTarget: (Notice.Target) -> Void = { _ in }
        let state = OverlayState()
        state.isSlidePinned = settings.slidePinned
        let calendarView = NSHostingView(rootView: calendar(state))
        calendarView.sizingOptions = [] // the panel's size is the user's, never the content's
        host = PanelHost(settings: settings,
                         context: PanelContext(overlay: state, isDemo: isDemo, showTranslucent: { showTranslucent() }, stepBack: { stepBack() }, show: { show($0) },
                                               openSettings: { openSettings(.panels, $0) }, showCalendar: { showCalendar($0) },
                                               showCode: { showCode($0) }, showPage: { showPage($0) }, showMap: { showMap($0) },
                                               notify: { notify($0) }, setQuiet: { isQuiet in
                                                   state.isFocusing = isQuiet
                                                   focusChanged()
                                                   return notices.setQuiet(isQuiet)
                                               }),
                         calendar: calendarView,
                         notices: NoticeFeed(center: notices, open: { openTarget($0) }, openSettings: { openSettings(.notifications, nil) }),
                         select: { select($0) })
        super.init()
        showTranslucent = { [weak self] in
            guard let self, visibility == .front else { return }
            visibility = .translucent
        }
        stepBack = { [weak self] in self?.stepBack() }
        show = { [weak self] in self?.open($0) }
        select = { [weak self] in self?.host.select($0) }
        showCalendar = { [weak self] date in
            self?.store?.show(weekOf: date)
            self?.open(.calendar)
        }
        showCode = { [weak self] in self?.openCode($0) }
        focusChanged = { [weak self] in self?.host.updateRow() }
        showPage = { [weak self] in self?.openPage($0) }
        showMap = { [weak self] in self?.openMap($0) }
        notify = { [weak self] notice in
            if self?.host.isShowing(notice.target) != true { notices.post(notice) }
        }
        openTarget = { [weak self] in self?.open($0) }
        host.setTogglePin { [weak self] in self?.togglePin() }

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
        let frame = WindowFrame(glass: effect)
        panel.contentView = frame
        host.showRim = { [weak frame] in frame?.season = $0 }
        panel.delegate = self
        panel.onCancel = { [weak self] in
            guard let self, visibility == .front || isSliding, !host.handleCancel() else { return }
            if isSliding { slideAway() } else { visibility = .translucent }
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
        for name in [.NSProcessInfoPowerStateDidChange, .NSCalendarDayChanged] as [Notification.Name] {
            NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.reloadDecoration() }
            }
        }
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.reloadDecoration() }
        }
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] note in
            let pid = (note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?.processIdentifier
            MainActor.assumeIsolated { self?.otherAppActivated(pid) }
        }
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.refreshAfterWake() }
        }
    }

    func cycle() {
        // Below another app's window, the user wants to see it and not to go on to the next mode.
        if isBelow { comeBack() } else { visibility = visibility.next }
    }

    private var isBelow: Bool { visibility == .front && panel.level != .floating }

    private func stepBack() {
        guard visibility == .front else { return }
        panel.level = .normal
    }

    private func comeBack() {
        panel.level = .floating
        panel.makeKeyAndOrderFront(nil)
        NSApp.activate()
    }

    func windowDidBecomeKey(_ notification: Notification) { if isBelow { panel.level = .floating } }

    // MARK: Slide-out panel

    /// The slide-out panel is on screen, or on its way in or out.
    private(set) var isSliding = false
    /// On its way out, where the shortcut brings it back.
    private var isLeaving = false
    /// While it is shown: a click that goes to another app.
    private var outsideClicks: Any?
    /// Counts the slides, so that one that ended early doesn't finish after the next began.
    private var slideCount = 0

    /// Pinned, it stays while the user clicks and works in another app, until it is unpinned or its shortcut is pressed.
    private var isPinned: Bool { host.context.overlay.isSlidePinned }

    private func togglePin() {
        host.context.overlay.isSlidePinned.toggle()
        settings.slidePinned = isPinned
    }

    /// The tab wheel or the search chose a tab while the slide-out panel is shown: it shows it in place of going to Front.
    /// False if the panel isn't shown.
    func showInSlide(_ id: PanelID) -> Bool {
        guard isSliding, !isLeaving else { return false }
        host.showSlide(id)
        panel.makeKeyAndOrderFront(nil)
        NSApp.activate()
        return true
    }

    /// The tab the slide-out panel shows, while it is shown.
    var slidePanel: PanelID? { isSliding && !isLeaving ? host.context.overlay.panel : nil }

    /// The shortcut of the slide-out panel. In Front it leaves Front; on a half of the screen it gives Underlay's half the keyboard.
    func toggleSlide() {
        if visibility == .front {
            if isHalf { comeBack() } else { visibility = .translucent }
        } else if isSliding, !isLeaving {
            slideAway()
        } else {
            slideIn()
        }
    }

    /// The app that was in front before the slide-out panel, which gets the keyboard back when the panel goes by its shortcut.
    private var previousApp: NSRunningApplication?

    /// From the right edge of the screen with the pointer, over any app, also one in full screen. Underlay becomes the active app, as
    /// in Front: otherwise the app below, such as a browser, takes the keyboard back, and the panel's keys would go to it.
    private func slideIn() {
        guard NSApp.modalWindow == nil else { return NSSound.beep() }
        let pointer = NSEvent.mouseLocation
        guard let screen = (NSScreen.screens.first { NSMouseInRect(pointer, $0.frame, false) } ?? NSScreen.main)?.visibleFrame else { return }
        let wasShown = isSliding
        isSliding = true
        isLeaving = false
        slideCount += 1
        dropCheck?.cancel()
        host.context.overlay.isInteractive = true
        host.showSlide()
        panel.isHalf = true
        panel.ignoresMouseEvents = false
        panel.hasShadow = true
        panel.alphaValue = 1
        panel.level = SwitcherPanel.level
        // Called back on its way out, it turns around where it is.
        if !wasShown { move(to: slideOutFrame(in: screen, isOut: false), animated: false) }
        if !wasShown, let front = NSWorkspace.shared.frontmostApplication, front != .current { previousApp = front }
        panel.makeKeyAndOrderFront(nil)
        NSApp.activate()
        move(to: slideOutFrame(in: screen), animated: true)
        // Only clicks meant for other apps come here; the click itself goes on to them.
        if outsideClicks == nil {
            outsideClicks = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown]) { [weak self] _ in
                MainActor.assumeIsolated { if self?.isPinned == false { self?.slideAway() } }
            }
        }
    }

    /// Another app came to the front, with ⌘⇥ or the Dock for instance.
    private func otherAppActivated(_ pid: pid_t?) {
        if !isPinned, pid != ProcessInfo.processInfo.processIdentifier { slideAway() }
    }

    /// Back out past the right edge; then Translucent or Invisible is as it was.
    func slideAway() {
        guard isSliding, !isLeaving else { return }
        isLeaving = true
        if let outsideClicks { NSEvent.removeMonitor(outsideClicks) }
        outsideClicks = nil
        let count = slideCount
        let screen = NSScreen.screens.first { $0.visibleFrame.intersects(panel.frame) }?.visibleFrame ?? panel.frame
        // Gone by its shortcut or Esc: the app from before has the keyboard again. After a click in another app, that one has it.
        if NSApp.isActive {
            panel.resignKey()
            if let previousApp, !previousApp.isTerminated { previousApp.activate() } else { NSApp.deactivate() }
        }
        previousApp = nil
        move(to: slideOutFrame(in: screen, isOut: false), animated: true) { [weak self] in
            guard let self, isSliding, slideCount == count else { return }
            endSlide()
            applyVisibility(from: visibility)
        }
    }

    /// Without the way out, for a change of mode while it is shown.
    private func endSlide() {
        if let outsideClicks { NSEvent.removeMonitor(outsideClicks) }
        outsideClicks = nil
        guard isSliding else { return }
        isSliding = false
        isLeaving = false
        slideCount += 1
    }

    private func move(to frame: CGRect, animated: Bool, then done: @escaping @MainActor () -> Void = {}) {
        isSettingFrame = true
        guard animated, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else {
            panel.setFrame(frame, display: true)
            isSettingFrame = false
            return done()
        }
        NSAnimationContext.runAnimationGroup { animation in
            animation.duration = 0.22
            animation.timingFunction = CAMediaTimingFunction(name: .easeOut)
            panel.animator().setFrame(frame, display: true)
        } completionHandler: { [weak self] in
            MainActor.assumeIsolated {
                self?.isSettingFrame = false
                done()
            }
        }
    }

    /// Goes to Front on this panel.
    func open(_ id: PanelID) {
        settings.lastPanel = id
        guard visibility == .front else { return visibility = .front }
        host.showFront(id)
        if isBelow { comeBack() }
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

    /// In the Browser panel, or in the user's browser if the panel is turned off.
    private func openPage(_ url: URL) {
        guard host.has(.browser) else { return openOutside(url) }
        open(.browser)
        (host.context.isDemo ? BrowserModel.demo : .shared).openInNewTab(url)
    }

    private func openMap(_ url: URL) {
        guard host.has(.maps), WebSite.maps.isApp(url) else { return openOutside(url) }
        open(.maps)
        (host.context.isDemo ? SiteModel.mapsDemo : .maps).show(url)
    }

    private func openOutside(_ url: URL) {
        if !host.context.isDemo { NSWorkspace.shared.open(url) }
        host.context.showTranslucent()
    }

    /// Front on the whole screen, or on one half of it beside an app that macOS tiles on the other half. Translucent keeps the
    /// user's own frame.
    private(set) var placement: FrontPlacement

    func setPlacement(_ placement: FrontPlacement) {
        guard placement != self.placement else { return }
        self.placement = placement
        settings.frontPlacement = placement
        applyPlacement()
    }

    /// Front sits on a half of the screen.
    var isHalf: Bool { visibility == .front && placement.isHalf }

    /// Front in `placement`, by the shortcut for whole or half: shown if it wasn't, and in front of the app beside it with the
    /// keyboard, as the user is about to work in it.
    /// The half the shortcut for whole or half goes to: the one chosen last in Settings or the menu.
    var frontHalf: FrontPlacement { settings.frontHalf }

    func showFront(_ placement: FrontPlacement) {
        setPlacement(placement)
        if visibility != .front { visibility = .front }
        comeBack()
    }

    /// A half is neither resized nor moved; it stays where macOS tiling expects it.
    private func applyPlacement() {
        panel.isHalf = isHalf
        revalidateFrame()
    }

    func setOpacity(_ value: Double) {
        settings.opacity = value
        panel.alphaValue = visibility.effectiveOpacity(userOpacity: settings.opacity)
    }

    func setBackgroundShows(_ content: BackgroundContent) {
        settings.backgroundShows = content
        if visibility == .translucent { host.showBackground(isVisible: true) }
    }

    func refreshNow() {
        Task { await store?.refresh() }
    }

    // MARK: Window delegate

    /// Saves only what the user drags. macOS also moves windows itself when a display goes away.
    func windowDidMove(_ notification: Notification) {
        guard !isSettingFrame, !isSliding, visibility == .front, Self.isMouseDown else { return }
        dropCheck?.cancel()
        dropCheck = Task { [weak self] in
            // A window drag sends no mouse-up, so wait for the button.
            repeat { try? await Task.sleep(for: .milliseconds(50)) } while Self.isMouseDown && !Task.isCancelled
            guard !Task.isCancelled else { return }
            self?.settle()
        }
    }

    func windowDidEndLiveResize(_ notification: Notification) { if !isSliding { settle() } }

    /// A half that macOS moved, such as with a display that changed, goes back to its place.
    func windowDidResize(_ notification: Notification) {
        if !isSettingFrame, !isSliding, isHalf, !Self.isMouseDown { revalidateFrame() }
    }

    /// Forgets the user's position and size.
    func resetPosition() {
        dropCheck?.cancel()
        settings.panelFrame = nil
        revalidateFrame()
    }

    func reloadDecoration() { host.reloadDecoration() }

    private var wallpaper: WallpaperWatch?

    /// For Match wallpaper: light or dark after the wallpaper behind the window, and the glass in its colors. Off, the season's colors
    /// come back and the theme is set by Settings.
    func followWallpaper(_ isOn: Bool) {
        guard isOn != (wallpaper != nil) else { return }
        wallpaper?.stop()
        wallpaper = nil
        host.wallpaperPalette = nil
        guard isOn else { return }
        wallpaper = WallpaperWatch(window: panel) { [weak self] look in
            NSApp.appearance = look.map { NSAppearance(named: $0.isDark ? .darkAqua : .aqua) } ?? nil
            self?.host.wallpaperPalette = look.flatMap(GlassPalette.init(wallpaper:))
        }
    }

    // MARK: Private

    /// True if the key switched panels or a panel used it.
    private func handleKey(_ event: NSEvent) -> Bool {
        guard event.window === panel else { return false }
        if isSliding {
            // Esc: as in Front, the first one only leaves a field, or belongs to a terminal or a web page. The other keys work as in Front.
            guard event.keyCode == 53, Shortcut.Modifiers(event.modifierFlags).isEmpty else { return host.handleKey(event) }
            if !host.handleCancel(), !isPinned { slideAway() }
            return true
        }
        // Editors, Settings and popovers have windows of their own.
        return visibility == .front && host.handleKey(event)
    }

    private static var isMouseDown: Bool { NSEvent.pressedMouseButtons & 1 != 0 }

    /// Every screen's area without the menu bar and Dock, the primary screen first.
    private static func visibleFrames() -> [CGRect] { NSScreen.screens.map(\.visibleFrame) }

    /// Brings the panel fully on screen where it was dropped, and remembers that.
    private func settle() {
        // A half isn't the user's frame: it only goes back.
        guard !isHalf else { return revalidateFrame() }
        settings.panelFrame = panelFrame(saved: panel.frame, screens: Self.visibleFrames())
        revalidateFrame()
    }

    /// Places the panel from the saved frame without saving the result, so that a display that is
    /// away for a while does not overwrite the user's choice.
    private func revalidateFrame() {
        guard !isSliding else { return }
        let frame = isHalf ? frontFrame(placement, saved: settings.panelFrame, screens: Self.visibleFrames())
                           : panelFrame(saved: settings.panelFrame, screens: Self.visibleFrames())
        guard frame != panel.frame else { return }
        isSettingFrame = true
        panel.setFrame(frame, display: true)
        isSettingFrame = false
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
        applyPlacement()
        if visibility == .front { host.showFront(settings.lastPanel) } else { host.showBackground(isVisible: visibility == .translucent) }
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
    /// The scenery in Front, for panels that join in; nil without decorations.
    var season: Season?
    /// The colors of Front's glass: those of the season shown, or else today's.
    var palette = GlassPalette.today
    /// The panels to switch between, in order.
    var panels: [PanelID] = [.calendar]
    /// Those of them that have an icon in a window this wide.
    var row = TabRow(shown: [.calendar], more: [])
    /// The slide-out panel stays while another app is used.
    var isSlidePinned = false
    /// During a work round of the focus timer, when news is out of sight.
    var isFocusing = false
    /// What the tabs say about things not read yet.
    var badges: [PanelID: TabBadge] = [:]
    /// The room the panel bar takes at the right of every panel's header.
    var barWidth: CGFloat = 0
}
