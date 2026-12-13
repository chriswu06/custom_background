import AppKit
import SwiftUI
import UnderlayCore

/// What was copied on this Mac, to copy again or delete.
final class ClipboardPanel: PanelContent {
    static let isBuilt = true

    let view: NSView
    private let history: ClipboardHistory

    init(context: PanelContext) {
        history = SharedClipboard.history(isDemo: context.isDemo)
        let hosting = NSHostingView(rootView: ClipboardView(history: history, context: context))
        hosting.sizingOptions = []
        view = hosting
    }

    func handleKey(_ event: NSEvent) -> Bool {
        let modifiers = Shortcut.Modifiers(event.modifierFlags)
        if modifiers == .command {
            switch event.charactersIgnoringModifiers {
            case "c" where !history.selection.isEmpty: history.copySelection()
            case "a": history.selectAll()
            default: return false
            }
            return true
        }
        guard modifiers.subtracting(.shift).isEmpty else { return false }
        switch event.keyCode {
        case 126: history.move(-1, extending: modifiers == .shift)
        case 125: history.move(1, extending: modifiers == .shift)
        case 51, 117: history.deleteSelection()
        case 36, 76:
            guard !history.selection.isEmpty else { return false }
            history.copySelection()
        default: return false
        }
        return true
    }

    static func follow(isOn: Bool, context: PanelContext) {
        if isOn { _ = SharedClipboard.history(isDemo: context.isDemo) } else { SharedClipboard.end() }
    }

    static func settingsView(context: PanelContext) -> AnyView? {
        AnyView(ClipboardSettings(history: SharedClipboard.history(isDemo: context.isDemo)))
    }
}

/// The one history. It records while the panel is turned on, whether or not it is on screen.
@MainActor
enum SharedClipboard {
    private static var current: ClipboardHistory?
    private static var demoFolder: URL?

    static func history(isDemo: Bool) -> ClipboardHistory {
        if let current { return current }
        let history = isDemo ? demo() : ClipboardHistory(board: SystemClipboard(), disk: ClipboardDisk(folder: ClipboardDisk.standardFolder),
                                                         defaults: .standard, source: source)
        current = history
        if !isDemo { history.run() }
        return history
    }

    static func end() {
        current?.shutDown()
        current = nil
        if let demoFolder { try? FileManager.default.removeItem(at: demoFolder) }
        demoFolder = nil
    }

    private static func demo() -> ClipboardHistory {
        let folder = FileManager.default.temporaryDirectory.appending(path: "Underlay-demo-clipboard-\(UUID().uuidString)")
        demoFolder = folder
        let disk = ClipboardDisk(folder: folder), name = folder.appending(path: "settings").path(percentEncoded: false)
        let history = ClipboardHistory(board: DemoClipboard(), disk: disk, defaults: UserDefaults(suiteName: name) ?? .standard, source: source)
        Task {
            await DemoClipboard.fill(disk, now: .now)
            history.start()
            history.run()
        }
        return history
    }

    private static func source(_ id: String?) -> ClipboardSource? {
        if let id, let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) {
            return ClipboardSource(bundleID: id, name: FileManager.default.displayName(atPath: app.path(percentEncoded: false)))
        }
        guard let app = NSWorkspace.shared.frontmostApplication, let name = app.localizedName else { return nil }
        return ClipboardSource(bundleID: app.bundleIdentifier, name: name)
    }

    static func openSystemSettings() {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Pasteboard")!)
    }
}
