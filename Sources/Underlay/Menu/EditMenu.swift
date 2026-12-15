import AppKit

/// The main menu. Without a Dock icon macOS never shows it, but text fields still take ⌘X, ⌘C, ⌘V, ⌘A and ⌘Z
/// from it. With one, it is the menu bar while Underlay is the app in use, so it gets an Underlay menu first.
@MainActor
enum EditMenu {
    static func make(withAppMenu: Bool = false, openSettings: Selector? = nil, target: AnyObject? = nil) -> NSMenu {
        let main = NSMenu()
        if withAppMenu {
            let app = NSMenu(title: "Underlay")
            app.addItem(withTitle: "About Underlay", action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
            app.addItem(.separator())
            if let openSettings {
                let item = app.addItem(withTitle: "Settings…", action: openSettings, keyEquivalent: ",")
                item.target = target
            }
            app.addItem(.separator())
            app.addItem(withTitle: "Quit Underlay", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
            let item = NSMenuItem()
            item.submenu = app
            main.addItem(item)
        }
        let edit = NSMenu(title: "Edit")
        edit.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        edit.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "Z")
        edit.addItem(.separator())
        edit.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        edit.addItem(.separator())
        edit.addItem(withTitle: "Close Window", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        let item = NSMenuItem()
        item.submenu = edit
        main.addItem(item)
        return main
    }
}

/// Whether Underlay has a Dock icon. The menu bar icon stays either way.
@MainActor
enum DockIcon {
    static func policy(shows: Bool) -> NSApplication.ActivationPolicy { shows ? .regular : .accessory }

    /// The main menu to go with it.
    static func setMenu(shows: Bool) {
        NSApp.mainMenu = EditMenu.make(withAppMenu: shows, openSettings: #selector(AppDelegate.openSettingsFromMenu(_:)),
                                       target: NSApp.delegate as AnyObject?)
    }

    /// After the user changes the setting.
    static func set(shows: Bool) {
        NSApp.setActivationPolicy(policy(shows: shows))
        setMenu(shows: shows)
        // Leaving the Dock makes macOS hand the keyboard to another app, which would hide Settings behind it.
        NSApp.activate()
    }
}
