import AppKit
import SwiftUI
import UnderlayCore

@MainActor
final class MenuBarController: NSObject, NSMenuDelegate, NSMenuItemValidation {
    private let controller: OverlayController
    /// Nil in demo mode, which has no account.
    private let account: AccountSession?
    private let onSignIn: () -> Void
    private let onSettings: () -> Void
    private let accountItem = NSMenuItem(title: "Sign In…", action: #selector(showSignIn), keyEquivalent: "")
    /// When macOS refused its keys the menu does not show them.
    private let hotKeys: [PanelShortcuts.Role: HotKey]
    private let openWheel: () -> Void
    private let openCapture: () -> Void
    private let wheelItem = NSMenuItem(title: "Tab Wheel", action: #selector(showWheel), keyEquivalent: "")
    private let captureItem = NSMenuItem(title: "Quick Capture", action: #selector(showCapture), keyEquivalent: "")
    private let slideItem = NSMenuItem(title: "Slide-Out Panel", action: #selector(showSlide), keyEquivalent: "")
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private var visibilityItems: [OverlayVisibility: NSMenuItem] = [:]
    /// Where the choice of light or dark is kept, as in Settings → Appearance.
    private let settings: SettingsModel?
    private var themeItems: [Theme: NSMenuItem] = [:]
    private var placementItems: [FrontPlacement: NSMenuItem] = [:]
    private let wholeOrHalfItem = NSMenuItem(title: "Whole or Half Screen", action: #selector(switchWholeOrHalf), keyEquivalent: "")

    init(controller: OverlayController, settings: SettingsModel?, hotKeys: [PanelShortcuts.Role: HotKey], account: AccountSession?,
         openWheel: @escaping () -> Void,
         openCapture: @escaping () -> Void, onSignIn: @escaping () -> Void, onSettings: @escaping () -> Void) {
        self.controller = controller
        self.settings = settings
        self.hotKeys = hotKeys
        self.openWheel = openWheel
        self.openCapture = openCapture
        self.account = account
        self.onSignIn = onSignIn
        self.onSettings = onSettings
        super.init()
        showGlyph()
        // These can come from another thread.
        NotificationCenter.default.addObserver(forName: .NSCalendarDayChanged, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.showGlyph() }
        }
        statusItem.menu = buildMenu()
    }

    /// Clay in the season's outfit; the calendar symbol in a build without his pictures.
    private func showGlyph() {
        statusItem.button?.image = ClayArt.menuBarGlyph(ClayArt.season(.date))
            ?? NSImage(systemSymbolName: "calendar", accessibilityDescription: "Underlay")
    }

    private func buildMenu() -> NSMenu {
        let menu = NSMenu()
        menu.delegate = self
        menu.addItem(item("Open Calendar", #selector(openCalendar)))
        wheelItem.target = self
        menu.addItem(wheelItem)
        captureItem.target = self
        menu.addItem(captureItem)
        slideItem.target = self
        menu.addItem(slideItem)
        menu.addItem(.separator())
        for state in OverlayVisibility.allCases {
            let item = NSMenuItem(title: state.title, action: #selector(selectVisibility(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = state.rawValue
            visibilityItems[state] = item
            menu.addItem(item)
        }
        menu.addItem(.separator())
        let themes = NSMenu()
        for (theme, title) in [(Theme.system, "Match macOS"), (.wallpaper, "Match Wallpaper"), (.light, "Light"), (.dark, "Dark")] {
            let item = NSMenuItem(title: title, action: #selector(selectTheme(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = theme.rawValue
            themeItems[theme] = item
            themes.addItem(item)
        }
        let themeItem = NSMenuItem(title: "Light or Dark", action: nil, keyEquivalent: "")
        themeItem.image = NSImage(systemSymbolName: "circle.lefthalf.filled", accessibilityDescription: nil)
        themeItem.submenu = themes
        if settings != nil { menu.addItem(themeItem) }
        let places = NSMenu()
        for placement in FrontPlacement.allCases {
            let item = NSMenuItem(title: placement.title, action: #selector(selectPlacement(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = placement.rawValue
            placementItems[placement] = item
            places.addItem(item)
        }
        places.addItem(.separator())
        wholeOrHalfItem.target = self
        places.addItem(wholeOrHalfItem)
        let placementItem = NSMenuItem(title: "Front", action: nil, keyEquivalent: "")
        placementItem.image = NSImage(systemSymbolName: "rectangle.split.2x1", accessibilityDescription: nil)
        placementItem.submenu = places
        menu.addItem(placementItem)
        menu.addItem(item("Reset Position", #selector(resetPosition)))
        menu.addItem(item("Refresh", #selector(refresh), key: "r"))
        menu.addItem(item("Settings…", #selector(openSettings), key: ","))
        menu.addItem(.separator())
        if account != nil {
            accountItem.target = self
            menu.addItem(accountItem)
            menu.addItem(.separator())
        }
        menu.addItem(item("Quit Underlay", #selector(NSApplication.terminate(_:)), key: "q", target: NSApp))
        return menu
    }

    private func item(_ title: String, _ action: Selector, key: String = "", target: AnyObject? = nil) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.target = target ?? self
        return item
    }

    // MARK: NSMenuDelegate

    /// Updates the check marks and the account item, and puts the global-shortcut hint on the next state in the cycle.
    func menuNeedsUpdate(_ menu: NSMenu) {
        let isSignedIn = account?.phase == .signedIn
        accountItem.title = isSignedIn ? "Sign Out" : "Sign In…"
        accountItem.action = isSignedIn ? #selector(signOut) : #selector(showSignIn)
        let current = controller.visibility
        for (state, item) in visibilityItems {
            item.state = state == current ? .on : .off
            showKeys(of: state == current.next ? .cycle : nil, on: item)
        }
        showKeys(of: .wheel, on: wheelItem)
        for (theme, item) in themeItems { item.state = settings?.theme == theme ? .on : .off }
        for (placement, item) in placementItems { item.state = controller.placement == placement ? .on : .off }
        showKeys(of: .capture, on: captureItem)
        showKeys(of: .slide, on: slideItem)
        showKeys(of: .half, on: wholeOrHalfItem)
    }

    private func showKeys(of role: PanelShortcuts.Role?, on item: NSMenuItem) {
        if let hotKey = role.flatMap({ hotKeys[$0] }), hotKey.isRegistered, let key = hotKey.shortcut.menuKey {
            item.keyEquivalent = key
            item.keyEquivalentModifierMask = hotKey.shortcut.modifiers.eventFlags
        } else {
            item.keyEquivalent = ""
        }
    }

    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        switch menuItem.action {
        case #selector(refresh): controller.store != nil
        default: true
        }
    }

    // MARK: Actions

    @objc private func selectVisibility(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let state = OverlayVisibility(rawValue: raw) else { return }
        controller.visibility = state
    }

    @objc private func selectTheme(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let theme = Theme(rawValue: raw) else { return }
        settings?.theme = theme
    }

    /// Through Settings when there are any, so that its page shows the change.
    @objc private func selectPlacement(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let placement = FrontPlacement(rawValue: raw) else { return }
        if let settings { settings.frontPlacement = placement } else { controller.setPlacement(placement) }
        if placement.isHalf, controller.visibility != .front { controller.visibility = .front }
    }

    /// The whole screen from a half, or the half chosen in Settings from the whole screen; by the item or its shortcut, ⌥⌘\ at first.
    @objc func switchWholeOrHalf() {
        let next = controller.placement.switched(half: controller.frontHalf)
        if let settings { settings.frontPlacement = next }
        controller.showFront(next)
    }

    @objc private func refresh() { controller.refreshNow() }

    @objc private func openSettings() { onSettings() }

    @objc private func openCalendar() { controller.open(.calendar) }

    @objc private func showWheel() { openWheel() }

    @objc private func showCapture() { openCapture() }

    /// After the menu has closed, so that it can take the keyboard.
    @objc private func showSlide() { Task { controller.toggleSlide() } }

    @objc private func resetPosition() { controller.resetPosition() }

    @objc private func showSignIn() { onSignIn() }

    @objc private func signOut() {
        Task { await account?.signOut() }
    }
}

private extension Shortcut {
    /// The key as a menu item wants it; nil for the few that menus can't show.
    var menuKey: String? {
        let special = ["←": NSLeftArrowFunctionKey, "→": NSRightArrowFunctionKey, "↑": NSUpArrowFunctionKey,
                       "↓": NSDownArrowFunctionKey]
        if let code = special[keyLabel] { return UnicodeScalar(code).map { String($0) } }
        if keyLabel == "Space" { return " " }
        if keyLabel == "⇥" { return "\t" }
        if keyLabel.hasPrefix("F"), let number = Int(keyLabel.dropFirst()) {
            return UnicodeScalar(NSF1FunctionKey + number - 1).map { String($0) }
        }
        return keyLabel.count == 1 ? keyLabel.lowercased() : nil
    }
}

private extension Shortcut.Modifiers {
    var eventFlags: NSEvent.ModifierFlags {
        var flags: NSEvent.ModifierFlags = []
        if contains(.control) { flags.insert(.control) }
        if contains(.option) { flags.insert(.option) }
        if contains(.shift) { flags.insert(.shift) }
        if contains(.command) { flags.insert(.command) }
        return flags
    }
}
