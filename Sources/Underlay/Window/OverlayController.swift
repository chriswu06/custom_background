import AppKit
import SwiftUI
import UnderlayCore

@MainActor
final class OverlayController: NSObject, NSWindowDelegate {
    private let settings: AppSettings
    /// The calendar to keep in sync while the overlay is visible; nil while signed out.
    var store: CalendarStore? {
        didSet {
            guard store !== oldValue else { return }
            oldValue?.stopPolling()
            if visibility != .invisible { store?.startPolling() }
        }
    }
    private let panel: OverlayPanel
    /// True while the controller itself moves the panel, so those moves are not saved as user choices.
    private var isSettingFrame = false

    private var dropCheck: Task<Void, Never>?

    /// Right below the desktop icons, so only the wallpaper is behind it. (The Dock and wallpaper
    /// apps have windows on the layers just above `desktopWindow`.)
    private static let backgroundLevel = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopIconWindow)) - 1)

    let state = OverlayState()

    var visibility: OverlayVisibility = .invisible {
        didSet { applyVisibility(from: oldValue) }
    }

    init(settings: AppSettings, rootView: (OverlayState) -> AnyView) {
        self.settings = settings
        panel = OverlayPanel(contentRect: panelFrame(saved: settings.panelFrame, screens: Self.visibleFrames()))
        super.init()

        let effect = NSVisualEffectView()
        effect.material = .hudWindow
        effect.blendingMode = .behindWindow
        effect.state = .active
        effect.wantsLayer = true
        effect.layer?.cornerRadius = 12
        effect.layer?.masksToBounds = true
        let host = NSHostingView(rootView: rootView(state))
        host.sizingOptions = [] // the panel's size is the user's, never the content's
        host.translatesAutoresizingMaskIntoConstraints = false
        effect.addSubview(host)
        NSLayoutConstraint.activate([
            host.leadingAnchor.constraint(equalTo: effect.leadingAnchor),
            host.trailingAnchor.constraint(equalTo: effect.trailingAnchor),
            host.topAnchor.constraint(equalTo: effect.topAnchor),
            host.bottomAnchor.constraint(equalTo: effect.bottomAnchor),
        ])
        panel.contentView = effect
        panel.delegate = self
        panel.onCancel = { [weak self] in
            guard let self, visibility == .front else { return }
            visibility = .translucent
        }

        // Observers capture self weakly and the controller lives for the whole app run, so the
        // tokens are not kept.
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification,
                                            object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.revalidateFrame() }
        }
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.refreshAfterWake() }
        }
    }

    func cycle() { visibility = visibility.next }

    func setOpacity(_ value: Double) {
        settings.opacity = value
        panel.alphaValue = visibility.effectiveOpacity(userOpacity: settings.opacity)
    }

    func refreshNow() {
        Task { await store?.refresh() }
    }

    // MARK: Window delegate

    /// Saves only what the user drags. macOS also moves windows itself when a display goes away.
    func windowDidMove(_ notification: Notification) {
        guard !isSettingFrame, visibility == .front, Self.isMouseDown else { return }
        dropCheck?.cancel()
        dropCheck = Task { [weak self] in
            // A window drag sends no mouse-up, so wait for the button.
            repeat { try? await Task.sleep(for: .milliseconds(50)) } while Self.isMouseDown && !Task.isCancelled
            guard !Task.isCancelled else { return }
            self?.settle()
        }
    }

    func windowDidEndLiveResize(_ notification: Notification) { settle() }

    /// Forgets the user's position and size.
    func resetPosition() {
        dropCheck?.cancel()
        settings.panelFrame = nil
        revalidateFrame()
    }

    // MARK: Private

    private static var isMouseDown: Bool { NSEvent.pressedMouseButtons & 1 != 0 }

    /// Every screen's area without the menu bar and Dock, the primary screen first.
    private static func visibleFrames() -> [CGRect] { NSScreen.screens.map(\.visibleFrame) }

    /// Brings the panel fully on screen where it was dropped, and remembers that.
    private func settle() {
        settings.panelFrame = panelFrame(saved: panel.frame, screens: Self.visibleFrames())
        revalidateFrame()
    }

    /// Places the panel from the saved frame without saving the result, so that a display that is
    /// away for a while does not overwrite the user's choice.
    private func revalidateFrame() {
        let frame = panelFrame(saved: settings.panelFrame, screens: Self.visibleFrames())
        guard frame != panel.frame else { return }
        isSettingFrame = true
        panel.setFrame(frame, display: true)
        isSettingFrame = false
    }

    private func refreshAfterWake() {
        guard visibility != .invisible else { return }
        refreshNow()
    }

    private func applyVisibility(from previous: OverlayVisibility) {
        settings.visibility = visibility
        panel.alphaValue = visibility.effectiveOpacity(userOpacity: settings.opacity)
        if previous == .front, visibility != .front, panel.isKeyWindow {
            // Give focus back to the previously active app; the background is never key.
            panel.resignKey()
            NSApp.deactivate()
        }
        state.isInteractive = visibility == .front
        panel.ignoresMouseEvents = visibility != .front
        switch visibility {
        case .invisible:
            panel.orderOut(nil)
            store?.stopPolling()
        case .translucent:
            panel.level = Self.backgroundLevel
            panel.orderFront(nil)
            store?.startPolling()
        case .front:
            panel.level = .floating
            panel.makeKeyAndOrderFront(nil)
            NSApp.activate()
            store?.startPolling() // from Hidden this starts with a refresh
            if previous != .invisible { refreshNow() }
        }
    }
}

/// What the overlay's views need to know about its mode.
@MainActor @Observable
final class OverlayState {
    /// False in the click-through background, where controls would be dead.
    var isInteractive = false
}
