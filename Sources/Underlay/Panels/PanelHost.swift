import AppKit
import SwiftUI
import UnderlayCore

/// Holds the panels and shows one at a time.
@MainActor
final class PanelHost {
    /// The overlay's whole content.
    let view = NSView()
    let context: PanelContext

    private let settings: AppSettings
    private let calendar: NSView
    /// The panels made so far.
    private var panels: [PanelID: any PanelContent] = [:]
    private let bar: NSHostingView<PanelBar>
    private let barWidth: NSLayoutConstraint
    /// Behind the bar, over the panels.
    private let decoration: DecorationView
    private let decorationWidth: NSLayoutConstraint
    /// Where the bar and each panel start, below the decorations.
    private let barTop: NSLayoutConstraint
    private var tops: [NSView: NSLayoutConstraint] = [:]
    private var list: PanelList

    private var state: OverlayState { context.overlay }

    init(settings: AppSettings, context: PanelContext, calendar: NSView, notices: NoticeFeed, select: @escaping (PanelID) -> Void) {
        self.settings = settings
        self.context = context
        self.calendar = calendar
        list = Self.list(settings)
        bar = NSHostingView(rootView: PanelBar(overlay: context.overlay, notices: notices, select: select))
        bar.sizingOptions = []
        bar.isHidden = true
        bar.translatesAutoresizingMaskIntoConstraints = false
        barWidth = bar.widthAnchor.constraint(equalToConstant: 0)
        barTop = bar.topAnchor.constraint(equalTo: view.topAnchor)
        decoration = DecorationView(choice: settings.decorations)
        decoration.translatesAutoresizingMaskIntoConstraints = false
        decorationWidth = decoration.widthAnchor.constraint(equalToConstant: 0)
        view.addSubview(decoration)
        view.addSubview(bar)
        add(calendar)
        NSLayoutConstraint.activate([
            barTop,
            bar.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            bar.heightAnchor.constraint(equalToConstant: PanelMetrics.headerHeight),
            barWidth,
            decoration.topAnchor.constraint(equalTo: view.topAnchor),
            decoration.heightAnchor.constraint(equalToConstant: DecorationView.height),
            decoration.trailingAnchor.constraint(equalTo: bar.trailingAnchor, constant: -PanelMetrics.besideIcons),
            decorationWidth,
        ])
        updateState()
        follow()
    }

    // MARK: Showing

    /// Front: the panel with its icons. Nothing has the keyboard yet.
    func showFront(_ id: PanelID?) {
        let id = list.resolve(id)
        show(id)
        bar.isHidden = false
        updateDecoration()
        settings.lastPanel = id
        view.window?.makeFirstResponder(nil)
    }

    /// The other modes: only the calendar.
    func showBackground() {
        closePopovers()
        show(.calendar)
        bar.isHidden = true
        updateDecoration()
    }

    private func show(_ id: PanelID) {
        let previous = state.panel
        guard id != previous else { return }
        closePopovers()
        let next = id == .calendar ? nil : panel(id)
        state.panel = id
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
        tops[content] = top
        NSLayoutConstraint.activate([
            content.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            content.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            top,
            content.bottomAnchor.constraint(equalTo: view.bottomAnchor),
        ])
        updateDecoration()
    }

    // MARK: Decorations

    /// Follows a change in Settings.
    func reloadDecoration() {
        decoration.choice = settings.decorations
        updateDecoration()
    }

    private func updateDecoration() {
        let strip = decoration.choice == .off || list.ids.count < 2 ? 0 : DecorationView.stripHeight
        let isFront = !bar.isHidden
        barTop.constant = strip
        for (content, top) in tops {
            // The other panels are only seen in Front, and keep their size meanwhile.
            top.constant = content === calendar && !isFront ? 0 : strip
        }
        decoration.isShown = isFront && strip > 0
    }

    // MARK: Notices

    /// Whether the user is looking at this right now.
    func isShowing(_ target: Notice.Target) -> Bool {
        guard case .panel(let id, let item) = target, state.isInteractive, state.panel == id else { return false }
        return item.map { panels[id]?.isShowing($0) ?? false } ?? true
    }

    func reveal(_ item: String, in id: PanelID) {
        if state.panel == id { panels[id]?.reveal(item) }
    }

    // MARK: The list

    private static func list(_ settings: AppSettings) -> PanelList {
        PanelList(order: settings.panelOrder, disabled: settings.disabledPanels, built: PanelRegistry.built)
    }

    /// Follows a change in Settings. A panel that was turned off ends.
    func reload() {
        list = Self.list(settings)
        if list.resolve(state.panel) != state.panel { showFront(.calendar) }
        for id in panels.keys where !list.ids.contains(id) {
            guard let panel = panels.removeValue(forKey: id) else { continue }
            panel.shutDown()
            panel.view.removeFromSuperview()
            tops[panel.view] = nil
        }
        updateState()
        follow()
    }

    private func follow() {
        for (id, type) in PanelRegistry.types { type.follow(isOn: list.ids.contains(id), context: context) }
    }

    private func updateState() {
        state.panels = list.ids
        let icons = list.ids.count > 1 ? list.ids.count : 0
        decorationWidth.constant = CGFloat(icons) * PanelMetrics.iconWidth
        state.barWidth = decorationWidth.constant + PanelMetrics.besideIcons
        barWidth.constant = state.barWidth
        updateDecoration()
    }

    // MARK: Keys

    /// Whether the focused view takes text: a field, a terminal or a web page.
    private var isTyping: Bool {
        guard let focused = view.window?.firstResponder as? NSView else { return false }
        return focused is NSTextInputClient && focused.isDescendant(of: view)
    }

    /// Handles a key pressed in the overlay. False lets it continue on its way.
    func handleKey(_ event: NSEvent) -> Bool {
        // An open popover belongs to the panel that is showing.
        let hasPopover = view.window?.childWindows?.contains(where: \.isVisible) ?? false
        let action = panelKeyAction(keyCode: event.keyCode, modifiers: .init(event.modifierFlags),
                                    isTyping: isTyping || hasPopover || (panels[state.panel]?.usesArrowKeys ?? false),
                                    shortcuts: settings.shortcuts)
        if case .switchBy(let offset) = action {
            showFront(list.id(offset, from: state.panel))
            return true
        }
        guard !isTyping, !hasPopover, let panel = panels[state.panel] else { return false }
        if panel.handleKey(event) { return true }
        guard action == .focus else { return false }
        panel.focus()
        return true
    }

    /// Esc. True if it only took the keyboard out of a text field, or belongs to a terminal or web page.
    func handleCancel() -> Bool {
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
