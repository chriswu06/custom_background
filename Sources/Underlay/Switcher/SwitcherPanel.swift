import AppKit

/// The switcher's window. It takes the keyboard without making Underlay the active app.
final class SwitcherPanel: NSPanel {
    /// Over the menu bar, full-screen apps and Underlay's own windows.
    static let level = NSWindow.Level.popUpMenu
    static let everywhere: NSWindow.CollectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]

    /// Both return true if the event ends there.
    var onKey: (NSEvent) -> Bool = { _ in false }
    var onClick: () -> Bool = { false }

    init() {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        isReleasedWhenClosed = false
        hidesOnDeactivate = false
        animationBehavior = .none
        level = Self.level
        collectionBehavior = Self.everywhere
        title = "Switch Tab"
        // Said explicitly, it also gets the clicks on its see-through corners, which otherwise go to the app below.
        ignoresMouseEvents = false
    }

    override var canBecomeKey: Bool { true }

    override func sendEvent(_ event: NSEvent) {
        switch event.type {
        case .keyDown: if onKey(event) { return }
        case .leftMouseUp: if onClick() { return }
        default: break
        }
        super.sendEvent(event)
    }
}

/// An invisible window that keeps clicks from what is below it.
final class ClickShield: NSView {
    private let onClick: () -> Void

    private init(onClick: @escaping () -> Void) {
        self.onClick = onClick
        super.init(frame: .zero)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    static func window(over screen: NSScreen, onClick: @escaping () -> Void) -> NSPanel {
        let window = NSPanel(contentRect: screen.frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = false
        window.isReleasedWhenClosed = false
        window.hidesOnDeactivate = false
        window.animationBehavior = .none
        window.level = SwitcherPanel.level
        window.collectionBehavior = SwitcherPanel.everywhere
        window.ignoresMouseEvents = false
        window.contentView = ClickShield(onClick: onClick)
        window.setAccessibilityElement(false)
        window.orderFrontRegardless()
        return window
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    // On the way down nothing happens, so that the click's other half doesn't reach the app below.
    override func mouseDown(with event: NSEvent) {}
    override func rightMouseDown(with event: NSEvent) {}
    override func otherMouseDown(with event: NSEvent) {}
    override func mouseUp(with event: NSEvent) { onClick() }
    override func rightMouseUp(with event: NSEvent) { onClick() }
    override func otherMouseUp(with event: NSEvent) { onClick() }
}
