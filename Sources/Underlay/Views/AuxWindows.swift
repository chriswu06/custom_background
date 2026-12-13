import AppKit
import SwiftUI

/// Small floating windows (editor, Calendars, Settings), one per id and reused, so they never
/// end up behind other windows.
@MainActor
final class AuxWindows {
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
            panel.level = .floating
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
