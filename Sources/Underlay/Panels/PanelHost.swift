import AppKit
import WebKit
import SwiftUI
import UnderlayCore

/// Holds the panels and shows one at a time.
@MainActor
final class PanelHost {
    /// The overlay's whole content.
    let view: NSView
    let context: PanelContext
    let favorites: TabFavorites

    private let settings: AppSettings
    private let calendar: NSView
    /// The panels made so far.
    private var panels: [PanelID: any PanelContent] = [:]
    private let bar: NSHostingView<PanelBar>
    /// The small row of tab icons of the slide-out panel, in place of the bar.
    private let slideBar: FirstClickHostingView<SlideBar>
    /// The window is the slide-out panel at the right edge of the screen.
    private(set) var isSliding = false
    /// The slide-out panel's icons take as many rows as there are tabs for.
    private let slideHeight: NSLayoutConstraint
    private let barWidth: NSLayoutConstraint
    /// Behind the bar, over the panels.
    private let decoration: DecorationView
    /// For Match wallpaper: the glass in the wallpaper's colors instead of the season's.
    var wallpaperPalette: GlassPalette? { didSet { if wallpaperPalette != oldValue { updateDecoration() } } }
    /// Set by the window: shows the season on its top edge, or nothing.
    var showRim: ((Season?) -> Void)? { didSet { updateDecoration() } }
    /// Along the bottom edge, where no panel is.
    private let floor: DecorationView
    /// Behind the panels, only in Front: the tint and some of what falls.
    private let backdrop = FrontBackdrop()
    private let falling = FallingView(density: 45)
    /// Over everything.
    private let edge = FrontEdge()
    /// Clay, at the foot of the window, in Front and in Translucent.
    private let clay: ClayView
    /// Whether anything is on screen outside Front.
    private var isBackgroundVisible = true
    /// How far the decorations stay away from the round corners.
    private static let cornerRoom = FrontBackdrop.radius
    /// Clay stands clear of the round corner, about as tall as two rows of a list.
    private static let clayInset = cornerRoom + 10
    private static let clayHeight: CGFloat = 84
    /// Where the bar and each panel start, below the decorations.
    private let barTop: NSLayoutConstraint
    private var tops: [NSView: NSLayoutConstraint] = [:]
    private var bottoms: [NSView: NSLayoutConstraint] = [:]
    private var list: PanelList

    private var state: OverlayState { context.overlay }

    init(settings: AppSettings, context: PanelContext, calendar: NSView, notices: NoticeFeed, select: @escaping (PanelID) -> Void) {
        let stack = PanelStack()
        view = stack
        self.settings = settings
        self.context = context
        self.calendar = calendar
        list = Self.list(settings)
        favorites = TabFavorites(settings: settings, row: list.ids)
        bar = NSHostingView(rootView: PanelBar(overlay: context.overlay, notices: notices, favorites: favorites, select: select))
        bar.sizingOptions = []
        bar.isHidden = true
        bar.translatesAutoresizingMaskIntoConstraints = false
        var selectInSlide: (PanelID) -> Void = { _ in }
        slideBar = FirstClickHostingView(rootView: SlideBar(overlay: context.overlay, notices: notices, select: { selectInSlide($0) }))
        slideBar.sizingOptions = []
        slideBar.isHidden = true
        slideBar.translatesAutoresizingMaskIntoConstraints = false
        barWidth = bar.widthAnchor.constraint(equalToConstant: 0)
        barTop = bar.topAnchor.constraint(equalTo: view.topAnchor)
        slideHeight = slideBar.heightAnchor.constraint(equalToConstant: SlideOut.rowHeight)
        decoration = DecorationView(choice: settings.decorations)
        floor = DecorationView(choice: settings.decorations, kind: .floor)
        clay = ClayView(style: settings.clay, decorations: settings.decorations, usesFolder: settings.clayFolder)
        clay.translatesAutoresizingMaskIntoConstraints = false
        for scene in [decoration, floor] { scene.translatesAutoresizingMaskIntoConstraints = false }
        for back in [backdrop, falling, edge] {
            back.frame = view.bounds
            back.autoresizingMask = [.width, .height]
            back.isHidden = true
        }
        falling.alphaValue = 0.4
        [backdrop, falling, decoration, floor, clay, bar, slideBar, edge].forEach(view.addSubview)
        // Over everything, panels included: they are added below the decoration.
        let callCard = NSHostingView(rootView: CallAlertCard(watch: .shared, overlay: context.overlay))
        CallAlertWatch.shared.onOpen = { [context] in context.show(.calls) }
        CallAlertWatch.shared.onAdopt = { [context] in
            context.show(.calls)
            CallMonitor.shared.follow("FaceTime", .faceTimeVideo,
                                      stage: .init(stepBack: context.stepBack, comeBack: { context.show(.calls) },
                                                   isWatching: { context.overlay.isInteractive && context.overlay.panel == .calls }))
        }
        CallAlertWatch.shared.onAnswered = { [context] call in
            context.show(.calls)
            // A phone call has no window. FaceTime's is kept out of view as for a call started here, its picture in the tab.
            guard call.app != "Phone" else { return }
            CallMonitor.shared.follow(call.caller, call.isVideo ? .faceTimeVideo : .faceTimeAudio,
                                      stage: .init(stepBack: context.stepBack, comeBack: { context.show(.calls) },
                                                   isWatching: { context.overlay.isInteractive && context.overlay.panel == .calls }))
        }
        callCard.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(callCard)
        NSLayoutConstraint.activate([
            callCard.topAnchor.constraint(equalTo: view.topAnchor, constant: PanelMetrics.headerHeight + 14),
            callCard.centerXAnchor.constraint(equalTo: view.centerXAnchor),
        ])
        let offlineCard = NSHostingView(rootView: OfflineCard(overlay: context.overlay, isDemo: context.isDemo, show: context.show))
        offlineCard.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(offlineCard)
        NSLayoutConstraint.activate([
            offlineCard.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -(DecorationView.floorHeight + 16)),
            offlineCard.centerXAnchor.constraint(equalTo: view.centerXAnchor),
        ])
        add(calendar)
        NSLayoutConstraint.activate([
            barTop,
            bar.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            bar.heightAnchor.constraint(equalToConstant: PanelMetrics.headerHeight),
            barWidth,
            slideBar.topAnchor.constraint(equalTo: view.topAnchor),
            slideBar.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            slideBar.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            slideHeight,
            decoration.topAnchor.constraint(equalTo: view.topAnchor),
            decoration.heightAnchor.constraint(equalToConstant: DecorationView.height),
            decoration.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: Self.cornerRoom),
            decoration.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -Self.cornerRoom),
            floor.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            floor.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            floor.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            floor.heightAnchor.constraint(equalToConstant: DecorationView.floorHeight),
            clay.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -Self.clayInset),
            clay.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -2),
            clay.heightAnchor.constraint(equalToConstant: Self.clayHeight),
            // The shape of the Rive artboard and of his pictures.
            clay.widthAnchor.constraint(equalTo: clay.heightAnchor, multiplier: 400.0 / 620),
        ])
        updateState()
        follow()
        stack.onResize = { [weak self] in self?.updateRow() }
        selectInSlide = { [weak self] in self?.showSlide($0) }
    }

    /// What the button beside the panel icons does.
    func setOpenWheel(_ action: @escaping () -> Void) {
        bar.rootView.openWheel = action
        slideBar.rootView.openWheel = action
    }

    /// What the slide-out panel's pin does.
    func setTogglePin(_ action: @escaping () -> Void) { slideBar.rootView.togglePin = action }

    /// What the gear beside the bell does.
    func setOpenSettings(_ action: @escaping () -> Void) {
        bar.rootView.openSettings = action
        slideBar.rootView.openSettings = action
    }

    // MARK: Showing

    /// Front: the panel with its icons. Nothing has the keyboard yet.
    func showFront(_ id: PanelID?) {
        let id = list.resolve(id)
        endSlide()
        show(id)
        bar.isHidden = false
        updateDecoration()
        settings.lastPanel = id
        beginVisit(id)
        view.window?.makeFirstResponder(nil)
    }

    /// The other modes: the calendar, or a calm tab if the user wants that. `isVisible` is false when nothing is on screen.
    func showBackground(isVisible: Bool) {
        endSlide()
        beginVisit(nil)
        closePopovers()
        show(isVisible ? list.background(after: settings.lastPanel, shows: settings.backgroundShows) : .calendar)
        bar.isHidden = true
        isBackgroundVisible = isVisible
        updateDecoration()
    }

    /// The slide-out panel: this tab, the last one used there, or Claude at first, with the small row of icons over it. A tab
    /// that is for writing gets the keyboard.
    func showSlide(_ id: PanelID? = nil) {
        let id = list.resolve(id ?? settings.slidePanel)
        isSliding = true
        show(id)
        bar.isHidden = true
        slideBar.isHidden = false
        isBackgroundVisible = true
        updateRow()
        updateDecoration()
        settings.slidePanel = id
        beginVisit(id)
        view.window?.makeFirstResponder(nil)
        if let panel = panels[id], panel.isForWriting, panel.takesLetters { Task { _ = await focusField(of: panel) } }
    }

    private func endSlide() {
        guard isSliding else { return }
        isSliding = false
        slideBar.isHidden = true
        updateRow()
    }

    /// The tab on screen in Front, until it counts as used. Passing by another one on the way doesn't.
    private var visit: (id: PanelID, counting: Task<Void, Never>)?

    private func beginVisit(_ id: PanelID?) {
        guard id != visit?.id else { return }
        visit?.counting.cancel()
        visit = id.map { id in
            (id, Task { [favorites] in
                try? await Task.sleep(for: .seconds(2))
                if !Task.isCancelled { favorites.visit(id) }
            })
        }
    }

    private func show(_ id: PanelID) {
        let previous = state.panel
        guard id != previous else { return }
        closePopovers()
        let next = id == .calendar ? nil : panel(id)
        state.panel = id
        updateRow()
        // Hidden rather than removed, so that each keeps its scroll position.
        contentView(previous)?.isHidden = true
        contentView(id)?.isHidden = false
        panels[previous]?.didHide()
        next?.didShow()
    }

    /// They are windows of their own, so they would stay over the next panel.
    private func closePopovers() {
        for window in view.window?.childWindows ?? [] {
            var responder: NSResponder? = window.contentView
            while let current = responder, !(current is NSPopover) { responder = current.nextResponder }
            (responder as? NSPopover)?.performClose(nil)
        }
    }

    private func panel(_ id: PanelID) -> (any PanelContent)? {
        if let panel = panels[id] { return panel }
        guard let panel = PanelRegistry.types[id]?.init(context: context) else { return nil }
        panels[id] = panel
        panel.view.isHidden = true
        add(panel.view)
        return panel
    }

    private func contentView(_ id: PanelID) -> NSView? { id == .calendar ? calendar : panels[id]?.view }

    private func add(_ content: NSView) {
        content.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(content, positioned: .below, relativeTo: decoration)
        let top = content.topAnchor.constraint(equalTo: view.topAnchor)
        let bottom = content.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        (tops[content], bottoms[content]) = (top, bottom)
        NSLayoutConstraint.activate([
            content.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            content.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            top,
            bottom,
        ])
        updateDecoration()
    }

    // MARK: Decorations

    /// Follows a change in Settings.
    func reloadDecoration() {
        for scene in [decoration, floor] { scene.choice = settings.decorations }
        clay.decorations = settings.decorations
        clay.style = settings.clay
        clay.usesFolder = settings.clayFolder
        updateDecoration()
    }

    private func updateDecoration() {
        let strip = decoration.choice == .off || list.ids.count < 2 ? 0 : DecorationView.stripHeight
        let floorHeight = floor.choice == .off ? 0 : DecorationView.floorHeight
        let isFront = !bar.isHidden
        barTop.constant = strip
        for (content, top) in tops {
            // What isn't on screen keeps its size meanwhile. The slide-out panel has its row of icons above, and no scenery.
            let hasRoom = isFront || content !== contentView(state.panel)
            top.constant = isSliding ? slideHeight.constant : hasRoom ? strip : 0
            bottoms[content]?.constant = isSliding ? 0 : hasRoom ? -floorHeight : 0
        }
        decoration.isShown = isFront && strip > 0
        floor.isShown = isFront
        state.season = isFront ? decoration.choice.current : nil
        let palette = wallpaperPalette ?? GlassPalette.of(decoration.choice.current ?? Decorations.date.current ?? .winter)
        if state.palette != palette { state.palette = palette }
        backdrop.palette = palette
        backdrop.bandHeight = isSliding ? slideHeight.constant + PanelMetrics.headerHeight : strip + PanelMetrics.headerHeight
        backdrop.isHidden = !isFront && !isSliding
        edge.isHidden = !isFront
        falling.season = isFront && !DecorationView.isStill ? decoration.choice.current : nil

        showRim?(isFront ? decoration.choice.current : nil)
        clay.lights = palette.lights
        clay.place = isSliding ? nil : isFront ? .front : isBackgroundVisible ? .desktop : nil
    }

    // MARK: Notices

    /// Whether the user is looking at this right now.
    func isShowing(_ target: Notice.Target) -> Bool {
        guard case .panel(let id, let item) = target, state.isInteractive, state.panel == id else { return false }
        return item.map { panels[id]?.isShowing($0) ?? false } ?? true
    }

    /// False if the user has the panel turned off.
    func has(_ id: PanelID) -> Bool { list.ids.contains(id) }

    func reveal(_ item: String, in id: PanelID) {
        if state.panel == id { panels[id]?.reveal(item) }
    }

    // MARK: The list

    private static func list(_ settings: AppSettings) -> PanelList {
        PanelList(order: settings.panelOrder, disabled: settings.disabledPanels, built: PanelRegistry.built)
    }

    /// The tabs with an icon, which the arrow keys go through.
    private var reachable: PanelList { state.isFocusing ? list.hiding([.news], except: state.panel) : list }

    /// Follows a change in Settings. A panel that was turned off ends.
    func reload() {
        list = Self.list(settings)
        if list.resolve(state.panel) != state.panel { showFront(.calendar) }
        for id in panels.keys where !list.ids.contains(id) {
            guard let panel = panels.removeValue(forKey: id) else { continue }
            panel.shutDown()
            panel.view.removeFromSuperview()
            tops[panel.view] = nil
            bottoms[panel.view] = nil
        }
        updateState()
        follow()
    }

    private func follow() {
        for (id, type) in PanelRegistry.types { type.follow(isOn: list.ids.contains(id), context: context) }
    }

    private func updateState() {
        state.panels = list.ids
        favorites.use(row: list.ids)
        updateRow()
        updateDecoration()
    }

    /// Gives the window's tabs as much of its width as the panel's title and controls leave.
    func updateRow() {
        let list = reachable
        let mold = list.ids.contains(.mold) ? PanelMetrics.iconWidth : 0
        let others = PanelMetrics.headerRoom + PanelMetrics.besideIcons + mold + PanelMetrics.iconWidth // the last for the tab wheel's button
        let row = list.row(slots: Int((view.bounds.width - others) / PanelMetrics.iconWidth), current: state.panel)
        if state.row != row { state.row = row }
        let slide = SlideOut.barHeight(tabs: list.tabs.count, width: view.bounds.width)
        if slideHeight.constant != slide {
            slideHeight.constant = slide
            if isSliding { updateDecoration() }
        }
        let icons = list.tabs.count > 1 ? row.shown.count + (row.more.isEmpty ? 0 : 1) + 1 : 0
        // The slide-out panel's headers have the whole width: its icons are in a row of their own.
        let width = isSliding ? 0 : CGFloat(icons) * PanelMetrics.iconWidth + PanelMetrics.besideIcons + mold
        guard width != state.barWidth else { return }
        state.barWidth = width
        decoration.standWidth = state.barWidth - Self.cornerRoom
        barWidth.constant = state.barWidth
    }

    // MARK: Keys

    /// An open popover belongs to the panel that is showing.
    private var hasPopover: Bool { view.window?.childWindows?.contains(where: \.isVisible) ?? false }

    /// Whether the focused view takes text: a field, a terminal or a web page.
    private var isTyping: Bool {
        guard let focused = view.window?.firstResponder as? NSView else { return false }
        return focused is NSTextInputClient && focused.isDescendant(of: view)
    }

    /// Whether ← and → belong to the focused view. A web page that says what it has in focus keeps them only for a place to type,
    /// so they switch tabs from a map or a list of mail; a page that doesn't say, like VS Code's, keeps them.
    private var keepsArrows: Bool {
        guard isTyping, let focused = view.window?.firstResponder as? NSView else { return false }
        let page = focused as? WKWebView ?? sequence(first: focused, next: \.superview).lazy.compactMap { $0 as? WKWebView }.first
        return page.flatMap(PageTyping.isTyping(in:)) ?? true
    }

    /// Letters typed before the panel's field had the keyboard.
    private var early: [NSEvent] = []

    /// Puts the keyboard into the field of the panel on screen. A panel that just opened has none yet, and SwiftUI takes
    /// a moment, so this tries for half a second. False if there is nothing to type in.
    private func focusField(of panel: any PanelContent) async -> Bool {
        let id = state.panel
        for attempt in 0..<25 {
            if attempt % 5 == 0 { panel.focus() }
            if isTyping { return true }
            try? await Task.sleep(for: .milliseconds(20))
            guard state.panel == id, state.isInteractive else { return false }
        }
        return isTyping
    }

    /// Types this letter, and those that follow meanwhile, into the panel's field.
    private func startTyping(with event: NSEvent, in panel: any PanelContent) {
        early.append(event)
        guard early.count == 1 else { return }
        Task {
            let hasField = await focusField(of: panel), events = early
            early = []
            if hasField { events.forEach { view.window?.sendEvent($0) } }
        }
    }

    /// The user clicked its icon.
    func select(_ id: PanelID) {
        showFront(id)
        if let panel = panels[id], panel.isForWriting, panel.takesLetters { Task { _ = await focusField(of: panel) } }
    }

    /// Handles a key pressed in the overlay. False lets it continue on its way.
    func handleKey(_ event: NSEvent) -> Bool {
        let action = panelKeyAction(keyCode: event.keyCode, modifiers: .init(event.modifierFlags),
                                    isTyping: keepsArrows || hasPopover || (panels[state.panel]?.usesArrowKeys ?? false),
                                    shortcuts: settings.shortcuts)
        if case .switchBy(let offset) = action {
            let id = reachable.id(offset, from: state.panel)
            if isSliding { showSlide(id) } else { showFront(id) }
            return true
        }
        if !early.isEmpty {
            early.append(event)
            return true
        }
        guard !isTyping, !hasPopover, let panel = panels[state.panel] else { return false }
        if panel.handleKey(event) { return true }
        if action == .focus {
            panel.focus()
            return true
        }
        guard panel.takesLetters, startsTyping(event.characters, modifiers: .init(event.modifierFlags)) else { return false }
        startTyping(with: event, in: panel)
        return true
    }

    /// Esc. True if it only closed a popover or took the keyboard out of a text field, or belongs to a terminal or web page.
    func handleCancel() -> Bool {
        if hasPopover {
            closePopovers()
            return true
        }
        guard isTyping else { return false }
        // A field's text is edited in a shared text view; the others use Esc themselves.
        if view.window?.firstResponder is NSText { view.window?.makeFirstResponder(nil) }
        return true
    }

    // MARK: Ending

    func runningWork(in id: PanelID) -> String? { panels[id]?.runningWork }

    /// One sentence for each panel with something to lose, in the panels' order.
    var runningWork: [String] { list.ids.compactMap(runningWork(in:)) }

    func shutDown() {
        panels.values.forEach { $0.shutDown() }
        PanelRegistry.types.values.forEach { $0.follow(isOn: false, context: context) }
    }
}

extension Shortcut.Modifiers {
    init(_ flags: NSEvent.ModifierFlags) {
        self = []
        if flags.contains(.control) { insert(.control) }
        if flags.contains(.option) { insert(.option) }
        if flags.contains(.shift) { insert(.shift) }
        if flags.contains(.command) { insert(.command) }
    }
}

/// The overlay's content: the panels on top of each other, of which one is visible.
private final class PanelStack: NSView {
    var onResize: () -> Void = {}

    override func setFrameSize(_ size: NSSize) {
        let isNew = size.width != frame.width
        super.setFrameSize(size)
        if isNew { onResize() }
    }

    /// A hidden SwiftUI view still claims clicks, so a panel left behind would take those meant for the one on screen.
    override func hitTest(_ point: NSPoint) -> NSView? {
        let inside = convert(point, from: superview)
        guard !isHidden, bounds.contains(inside) else { return nil }
        for content in subviews.reversed() where !content.isHidden {
            if let hit = content.hitTest(inside) { return hit }
        }
        return self
    }
}
