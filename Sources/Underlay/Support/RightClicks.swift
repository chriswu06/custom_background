import AppKit
import SwiftUI

/// Over text that can be selected: opens the view's own `contextMenu` for a right-click or Control-click. Otherwise macOS shows
/// its menu for the text instead. Every other click goes to the text.
struct RightClicks: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView { Catcher() }
    func updateNSView(_ view: NSView, context: Context) {}

    private final class Catcher: NSView {
        override func hitTest(_ point: NSPoint) -> NSView? {
            guard let event = NSApp.currentEvent else { return nil }
            let isMenuClick = event.type == .rightMouseDown || (event.type == .leftMouseDown && event.modifierFlags.contains(.control))
            return isMenuClick ? super.hitTest(point) : nil
        }

        override func rightMouseDown(with event: NSEvent) { open(event) }
        override func mouseDown(with event: NSEvent) { open(event) }

        /// The first view around this one that has a menu for the place is SwiftUI's, with the `contextMenu`.
        private func open(_ event: NSEvent) {
            var view = superview
            while let current = view {
                if let menu = current.menu(for: event) { return NSMenu.popUpContextMenu(menu, with: event, for: current) }
                view = current.superview
            }
        }
    }
}
