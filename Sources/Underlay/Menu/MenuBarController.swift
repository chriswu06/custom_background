import AppKit
import SwiftUI
import UnderlayCore

@MainActor
final class MenuBarController: NSObject, NSMenuDelegate {
    private let controller: OverlayController
    private let auxWindows: AuxWindows
    private let showsSignIn: Bool
    /// Set after creation; when its registration failed the menu does not advertise the shortcut.
    var hotKey: HotKey?
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private var visibilityItems: [OverlayVisibility: NSMenuItem] = [:]

    init(controller: OverlayController, auxWindows: AuxWindows, showsSignIn: Bool) {
        self.controller = controller
        self.auxWindows = auxWindows
        self.showsSignIn = showsSignIn
        super.init()
        statusItem.button?.image = NSImage(systemSymbolName: "calendar", accessibilityDescription: "Underlay")
        statusItem.menu = buildMenu()
    }

    private func buildMenu() -> NSMenu {
        let menu = NSMenu()
        menu.delegate = self
        for (state, title) in [(OverlayVisibility.hidden, "Hidden"), (.desktop, "Desktop"), (.front, "Front")] {
            let item = NSMenuItem(title: title, action: #selector(selectVisibility(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = state.rawValue
            visibilityItems[state] = item
            menu.addItem(item)
        }
        menu.addItem(.separator())
        menu.addItem(item("Refresh", #selector(refresh), key: "r"))
        menu.addItem(item("Calendars…", #selector(openCalendars)))
        menu.addItem(item("Settings…", #selector(openSettings)))
        menu.addItem(.separator())
        if showsSignIn {
            menu.addItem(item("Sign In…", #selector(openSignIn)))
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

    /// Updates the check marks and puts the global-shortcut hint on the next state in the cycle.
    func menuNeedsUpdate(_ menu: NSMenu) {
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

    // MARK: Actions

    @objc private func selectVisibility(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let state = OverlayVisibility(rawValue: raw) else { return }
        controller.visibility = state
    }

    @objc private func refresh() { controller.refreshNow() }

    @objc private func openCalendars() {
        auxWindows.show(id: "calendars", title: "Calendars", size: CGSize(width: 320, height: 240), content: Color.clear)
    }

    @objc private func openSettings() {
        auxWindows.show(id: "settings", title: "Settings", size: CGSize(width: 360, height: 240), content: Color.clear)
    }

    @objc private func openSignIn() {
        auxWindows.show(id: "signin", title: "Sign In", size: CGSize(width: 360, height: 200), content: Color.clear)
    }
}
