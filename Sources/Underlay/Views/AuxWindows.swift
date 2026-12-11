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

    func close(id: String) {
        panels[id]?.close()
    }
}
