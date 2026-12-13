import AppKit
import SwiftUI
import UnderlayCore

@MainActor
final class MenuBarController: NSObject, NSMenuDelegate, NSMenuItemValidation {
    private let controller: OverlayController
    private let auxWindows: AuxWindows
    private let settings: AppSettings
    /// Nil in demo mode, which has no account.
    private let account: AccountSession?
    private let onSignIn: () -> Void
    private let accountItem = NSMenuItem(title: "Sign In…", action: #selector(showSignIn), keyEquivalent: "")
    /// Set after creation; when its registration failed the menu does not advertise the shortcut.
    var hotKey: HotKey?
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private var visibilityItems: [OverlayVisibility: NSMenuItem] = [:]

    init(controller: OverlayController, auxWindows: AuxWindows, settings: AppSettings,
         account: AccountSession?, onSignIn: @escaping () -> Void) {
        self.controller = controller
        self.auxWindows = auxWindows
        self.settings = settings
        self.account = account
        self.onSignIn = onSignIn
        super.init()
        statusItem.button?.image = NSImage(systemSymbolName: "calendar", accessibilityDescription: "Underlay")
        statusItem.menu = buildMenu()
    }

    private func buildMenu() -> NSMenu {
        let menu = NSMenu()
        menu.delegate = self
        menu.addItem(item("Open Calendar", #selector(openCalendar)))
        menu.addItem(.separator())
        for state in OverlayVisibility.allCases {
            let item = NSMenuItem(title: state.title, action: #selector(selectVisibility(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = state.rawValue
            visibilityItems[state] = item
            menu.addItem(item)
        }
        menu.addItem(.separator())
        menu.addItem(item("Reset Position", #selector(resetPosition)))
        menu.addItem(item("Refresh", #selector(refresh), key: "r"))
        menu.addItem(item("Calendars…", #selector(openCalendars)))
        menu.addItem(item("Settings…", #selector(openSettings)))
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
            if state == current.next, hotKey?.isRegistered ?? true {
                item.keyEquivalent = "k"
                item.keyEquivalentModifierMask = [.command, .option]
            } else {
                item.keyEquivalent = ""
            }
        }
    }

    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        switch menuItem.action {
        case #selector(refresh), #selector(openCalendars): controller.store != nil
        default: true
        }
    }

    // MARK: Actions

    @objc private func selectVisibility(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let state = OverlayVisibility(rawValue: raw) else { return }
        controller.visibility = state
    }

    @objc private func refresh() { controller.refreshNow() }

    @objc private func openCalendars() {
        guard let store = controller.store else { return }
        auxWindows.show(id: "calendars", title: "Calendars", size: CalendarsView.size,
                        content: CalendarsView(store: store, settings: settings, account: account))
    }

    @objc private func openSettings() {
        let view = SettingsView(opacity: settings.opacity) { [controller] in controller.setOpacity($0) }
        auxWindows.show(id: "settings", title: "Settings", size: CGSize(width: 460, height: 290), content: view)
    }

    @objc private func openCalendar() { controller.visibility = .front }

    @objc private func resetPosition() { controller.resetPosition() }

    @objc private func showSignIn() { onSignIn() }

    @objc private func signOut() {
        Task { await account?.signOut() }
    }
}
