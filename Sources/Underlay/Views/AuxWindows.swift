import AppKit
import SwiftUI

/// Small floating windows (editor, sign-in, Settings), one per id and reused. They are above the overlay, which
/// would cover them with the next click on it.
@MainActor
final class AuxWindows {
    static let level = NSWindow.Level(rawValue: NSWindow.Level.floating.rawValue + 1)

    private var panels: [String: NSPanel] = [:]

    func show(id: String, title: String, size: CGSize, content: some View) {
        let panel: NSPanel
        if let existing = panels[id] {
            panel = existing
            panel.title = title
            panel.contentView = NSHostingView(rootView: content)
            panel.setContentSize(size)
        } else {
            panel = NSPanel(contentRect: CGRect(origin: .zero, size: size),
                            styleMask: [.titled, .closable], backing: .buffered, defer: false)
            panel.isReleasedWhenClosed = false
            panel.level = Self.level
            panel.hidesOnDeactivate = false
            panel.title = title
            panel.contentView = NSHostingView(rootView: content)
            panel.center()
            panels[id] = panel
        }
        panel.makeKeyAndOrderFront(nil)
        NSApp.activate()
    }

    /// Brings a window that is already open to the front as it is. False if it is closed.
    func reveal(id: String) -> Bool {
        guard let panel = panels[id], panel.isVisible else { return false }
        panel.makeKeyAndOrderFront(nil)
        NSApp.activate()
        return true
    }

    func close(id: String) {
        panels[id]?.close()
    }
}
