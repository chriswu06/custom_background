import AppKit

final class OverlayPanel: NSPanel {
    /// Called when Esc is pressed while the panel is key.
    var onCancel: (() -> Void)?

    init(contentRect: CGRect) {
        super.init(contentRect: contentRect,
                   styleMask: [.borderless, .nonactivatingPanel, .resizable],
                   backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        // With a Dock icon, Hide and another app's Hide Others would take the background off the desktop too.
        canHide = false
        isReleasedWhenClosed = false
        // The last one is for Front over an app in full screen.
        collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]
        minSize = CGSize(width: 740, height: 400)
    }

    override var canBecomeKey: Bool { true }

    /// After another app had the keyboard the panel is not key, and SwiftUI views ignore the click that
    /// makes a window key. Becoming key first lets that same click reach what is under it.
    override func sendEvent(_ event: NSEvent) {
        if event.type == .leftMouseDown, !isKeyWindow { makeKey() }
        super.sendEvent(event)
    }

    override func cancelOperation(_ sender: Any?) {
        onCancel?()
    }
}
