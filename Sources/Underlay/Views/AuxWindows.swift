import AppKit
import SwiftUI

/// Small floating windows (editor, sign-in, Settings), one per id and reused. They are above the overlay, which
/// would cover them with the next click on it.
@MainActor
final class AuxWindows {
    static let level = NSWindow.Level(rawValue: NSWindow.Level.floating.rawValue + 1)

    private var panels: [String: NSPanel] = [:]

    /// With a `band`, the window has Front's look: its content reaches to the top, and a band that high lies behind the close button.
    func show(id: String, title: String, size: CGSize, band: CGFloat? = nil, content: some View) {
        let view = band.map { FrontSurface(bandHeight: $0, content: content) } ?? NSHostingView(rootView: content)
        let panel: NSPanel
        if let existing = panels[id] {
            panel = existing
            panel.title = title
            panel.contentView = view
            panel.setContentSize(size)
        } else {
            panel = NSPanel(contentRect: CGRect(origin: .zero, size: size),
                            styleMask: [.titled, .closable], backing: .buffered, defer: false)
            panel.isReleasedWhenClosed = false
            panel.level = Self.level
            panel.hidesOnDeactivate = false
            panel.title = title
            if band != nil {
                panel.styleMask.insert(.fullSizeContentView)
                panel.titlebarAppearsTransparent = true
                panel.titleVisibility = .hidden
                panel.isOpaque = false
                panel.backgroundColor = .clear
            }
            panel.contentView = view
            panel.setContentSize(size)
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
