import AppKit
import SwiftUI
import UnderlayCore

/// Goes to a tab from anywhere: with a wheel of the favorites, or a list of every tab that filters while typing. Both are
/// in a small window over all apps, which leaves the app in use active until a tab is chosen.
@MainActor
final class TabSwitcher {
    private enum Mode { case wheel, palette }

    private let favorites: TabFavorites
    private let shortcuts: () -> PanelShortcuts
    /// The tab on screen in Front, or nil in the other modes.
    private let current: () -> PanelID?
    private let open: (PanelID) -> Void

    private let state = SwitcherState()
    private let window = SwitcherWindow(title: "Switch Tab")
    private var panel: SwitcherPanel { window.panel }
    private var mode: Mode?
    /// While the wheel's keys are down.
    private var hold: WheelHold?
    private var tracking: Task<Void, Never>?

    init(favorites: TabFavorites, shortcuts: @escaping () -> PanelShortcuts, current: @escaping () -> PanelID?, open: @escaping (PanelID) -> Void) {
        self.favorites = favorites
        self.shortcuts = shortcuts
        self.current = current
        self.open = open
        window.onClose = { [weak self] in self?.closed() }
        panel.onKey = { [weak self] in self?.handleKey($0) ?? false }
        panel.onClick = { [weak self] in self?.handleClick() ?? false }
        state.choose = { [weak self] in self?.choose($0) }
    }

    // MARK: Opening

    /// The wheel's keys went down. Pressed again, they turn the wheel into the palette.
    func pressWheel() {
        switch mode {
        case nil:
            let pointer = NSEvent.mouseLocation
            openWheel()
            if mode == .wheel { hold = WheelHold(at: pointer, time: ProcessInfo.processInfo.systemUptime) }
        case .wheel: showPalette()
        case .palette: close()
        }
    }

    func releaseWheel() { released() }

    func pressPalette() {
        if mode == .palette { close() } else { showPalette() }
    }

    /// Always in the middle of the screen the pointer is on.
    func openWheel() {
        favorites.refresh()
        // A wheel says nothing to someone who can't see it.
        guard !favorites.wheel.tabs.isEmpty, !NSWorkspace.shared.isVoiceOverEnabled else { return showPalette() }
        state.tabs = favorites.wheel.tabs
        state.pointedAt = nil
        state.hint = "\(shortcuts()[.wheel].title) for all tabs"
        present(.wheel, TabWheelView(state: state), size: CGSize(width: TabWheelLayout.diameter, height: TabWheelLayout.diameter),
                band: 0, radius: TabWheelLayout.diameter / 2)
        guard mode == .wheel else { return }
        tracking = Task { [weak self] in
            while !Task.isCancelled {
                self?.track()
                try? await Task.sleep(for: .milliseconds(16))
            }
        }
    }

    private func showPalette() {
        state.palette = TabPalette(tabs: favorites.paletteTabs, current: current())
        present(.palette, TabPaletteView(state: state), size: TabPaletteView.size,
                band: TabPaletteView.fieldHeight, radius: FrontBackdrop.radius)
    }

    private func present(_ mode: Mode, _ content: some View, size: CGSize, band: CGFloat, radius: CGFloat) {
        tracking?.cancel()
        hold = nil
        guard window.show(content, size: size, band: band, radius: radius) else { return }
        self.mode = mode
    }

    // MARK: Closing

    private func choose(_ id: PanelID) {
        window.close(returningKeyboard: false)
        open(id)
    }

    private func close() { window.close() }

    private func closed() {
        mode = nil
        hold = nil
        tracking?.cancel()
        tracking = nil
    }

    // MARK: The pointer

    private var layout: TabWheelLayout { TabWheelLayout(count: state.tabs.count) }
    private var center: CGPoint { CGPoint(x: panel.frame.midX, y: panel.frame.midY) }

    /// What the pointer is on.
    private var slice: Int? {
        let pointer = NSEvent.mouseLocation
        return layout.slice(at: CGPoint(x: pointer.x - center.x, y: center.y - pointer.y))
    }

    /// Looks where the pointer is, also outside the window, and whether the keys are still down. Only while the wheel is open.
    private func track() {
        guard mode == .wheel else { return }
        hold?.move(to: NSEvent.mouseLocation)
        if hold != nil, !isModifierDown { released() }
        guard mode == .wheel else { return }
        let pointedAt = hold.map { $0.slice(of: layout, around: center) } ?? slice
        if state.pointedAt != pointedAt { state.pointedAt = pointedAt }
    }

    private var isModifierDown: Bool {
        Shortcut.Modifiers(NSEvent.modifierFlags).isSuperset(of: shortcuts()[.wheel].modifiers)
    }

    /// The key or its modifiers went up. Without a choice the wheel stays open, and the modifiers may still make one.
    private func released() {
        guard mode == .wheel, var hold else { return }
        hold.move(to: NSEvent.mouseLocation)
        if hold.chooses(at: ProcessInfo.processInfo.systemUptime), let index = hold.slice(of: layout, around: center) { return choose(state.tabs[index]) }
        self.hold = isModifierDown ? hold : nil
    }

    /// True for the wheel, which has no controls of its own.
    private func handleClick() -> Bool {
        guard mode == .wheel else { return false }
        let pointer = NSEvent.mouseLocation
        if let index = slice {
            choose(state.tabs[index])
        } else if hypot(pointer.x - center.x, pointer.y - center.y) > TabWheelLayout.diameter / 2 {
            close()
        }
        return true
    }

    // MARK: Keys

    private enum Key {
        static let `return`: UInt16 = 36, enter: UInt16 = 76, tab: UInt16 = 48, escape: UInt16 = 53, down: UInt16 = 125, up: UInt16 = 126
    }

    private func handleKey(_ event: NSEvent) -> Bool {
        if event.modifierFlags.contains(.command) { return false }
        // While a word is being composed, as in Japanese, these keys belong to that.
        if (panel.firstResponder as? NSTextView)?.hasMarkedText() == true { return false }
        if event.keyCode == Key.escape {
            close()
            return true
        }
        guard mode == .palette else {
            if let number = wheelNumber(keyCode: event.keyCode), number <= state.tabs.count { choose(state.tabs[number - 1]) }
            return true
        }
        switch event.keyCode {
        case Key.up: state.move(by: -1)
        case Key.down: state.move(by: 1)
        case Key.return, Key.enter: if let id = state.palette.choice { choose(id) }
        case Key.tab: break
        default: return false
        }
        return true
    }
}

/// What the switcher's views show.
@MainActor @Observable
final class SwitcherState {
    // The wheel
    var tabs: [PanelID] = []
    var pointedAt: Int?
    var hint = ""

    // The palette
    var palette = TabPalette(tabs: [], current: nil)

    @ObservationIgnored var choose: (PanelID) -> Void = { _ in }

    func move(by steps: Int) {
        palette.move(by: steps)
        // The keyboard stays in the field, so VoiceOver wouldn't say what is chosen.
        if let id = palette.choice { AccessibilityNotification.Announcement(id.title).post() }
    }
}
