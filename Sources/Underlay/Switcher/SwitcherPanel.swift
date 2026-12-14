import AppKit
import SwiftUI

/// The window of the tab switcher and of quick capture. It takes the keyboard without making Underlay the active app.
final class SwitcherPanel: NSPanel {
    /// Over the menu bar, full-screen apps and Underlay's own windows.
    static let level = NSWindow.Level.popUpMenu
    static let everywhere: NSWindow.CollectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]

    /// Both return true if the event ends there.
    var onKey: (NSEvent) -> Bool = { _ in false }
    var onClick: () -> Bool = { false }

    init(title: String) {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        isReleasedWhenClosed = false
        hidesOnDeactivate = false
        animationBehavior = .none
        level = Self.level
        collectionBehavior = Self.everywhere
        self.title = title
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

/// Shows a `SwitcherPanel` in the middle of the screen the pointer is on. A click beside it closes it and does nothing else.
@MainActor
final class SwitcherWindow: NSObject, NSWindowDelegate {
    let panel: SwitcherPanel
    private(set) var isOpen = false
    /// Called after it has closed, however that happened.
    var onClose: () -> Void = {}

    private var shields: [NSPanel] = []
    /// Underlay's own window that had the keyboard. Other apps get it back from macOS.
    private weak var previousKey: NSWindow?

    init(title: String) {
        panel = SwitcherPanel(title: title)
        super.init()
        panel.delegate = self
    }

    /// Also changes the content while it is open. False if it can't be shown now.
    func show(_ content: some View, size: CGSize, band: CGFloat, radius: CGFloat) -> Bool {
        // Behind a question that has to be answered first, it would get no keys.
        guard NSApp.modalWindow == nil else {
            NSSound.beep()
            return false
        }
        if !isOpen {
            previousKey = NSApp.keyWindow
            shields = NSScreen.screens.map { ClickShield.window(over: $0) { [weak self] in self?.close() } }
        }
        isOpen = true
        let pointer = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { NSMouseInRect(pointer, $0.frame, false) } ?? NSScreen.main
        let area = screen?.visibleFrame ?? .zero
        panel.contentView = FrontSurface(bandHeight: band, radius: radius, content: content)
        panel.setFrame(CGRect(x: area.midX - size.width / 2, y: area.midY - size.height / 2, width: size.width, height: size.height),
                       display: true)
        // Another app may be the active one, and stays so.
        panel.orderFrontRegardless()
        panel.makeKey()
        panel.invalidateShadow()
        return true
    }

    func close(returningKeyboard: Bool = true) {
        guard isOpen else { return }
        isOpen = false
        panel.orderOut(nil)
        shields.forEach { $0.orderOut(nil) }
        shields = []
        if returningKeyboard, let previousKey, previousKey.isVisible { previousKey.makeKey() }
        previousKey = nil
        onClose()
    }

    /// The user went to another app or window.
    func windowDidResignKey(_ notification: Notification) { close(returningKeyboard: false) }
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
