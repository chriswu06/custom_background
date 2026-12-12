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
            if visibility != .hidden { store?.startPolling() }
        }
    }
    private let panel: OverlayPanel
    /// True while the controller itself moves the panel, so those moves are not saved as user choices.
    private var isSettingFrame = false

    private static let desktopLevel = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopIconWindow)) + 1)

    var visibility: OverlayVisibility = .hidden {
        didSet { applyVisibility(from: oldValue) }
    }

    init(settings: AppSettings, rootView: AnyView) {
        self.settings = settings
        let frame = resolvePanelFrame(saved: settings.panelFrame, visibleFrame: Self.primaryVisibleFrame())
        panel = OverlayPanel(contentRect: frame)
        super.init()

        let effect = NSVisualEffectView()
        effect.material = .hudWindow
        effect.blendingMode = .behindWindow
        effect.state = .active
        effect.wantsLayer = true
        effect.layer?.cornerRadius = 12
        effect.layer?.masksToBounds = true
        let host = NSHostingView(rootView: rootView)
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
            visibility = .desktop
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

    func windowDidMove(_ notification: Notification) { saveFrame() }
    func windowDidEndLiveResize(_ notification: Notification) { saveFrame() }

    // MARK: Private

    /// The primary screen (the one with the menu bar), not `NSScreen.main`, which follows the key window.
    private static func primaryVisibleFrame() -> CGRect {
        NSScreen.screens.first?.visibleFrame ?? CGRect(x: 0, y: 0, width: 1440, height: 900)
    }

    private func saveFrame() {
        guard !isSettingFrame else { return }
        settings.panelFrame = panel.frame
    }

    private func revalidateFrame() {
        // Resolve from the saved frame and do not persist the result, so a temporarily missing
        // display does not overwrite the user's choice. Only user moves and resizes save.
        let frame = resolvePanelFrame(saved: settings.panelFrame, visibleFrame: Self.primaryVisibleFrame())
        guard frame != panel.frame else { return }
        isSettingFrame = true
        panel.setFrame(frame, display: true)
        isSettingFrame = false
    }

    private func refreshAfterWake() {
        guard visibility != .hidden else { return }
        refreshNow()
    }

    private func applyVisibility(from previous: OverlayVisibility) {
        settings.visibility = visibility
        panel.alphaValue = visibility.effectiveOpacity(userOpacity: settings.opacity)
        if previous == .front, visibility != .front, panel.isKeyWindow {
            // Give focus back to the previously active app; Desktop is "ordered front, never key".
            panel.resignKey()
            NSApp.deactivate()
        }
        switch visibility {
        case .hidden:
            panel.orderOut(nil)
            store?.stopPolling()
        case .desktop:
            panel.level = Self.desktopLevel
            panel.orderFront(nil)
            store?.startPolling()
        case .front:
            panel.level = .floating
            panel.makeKeyAndOrderFront(nil)
            NSApp.activate()
            store?.startPolling() // from Hidden this starts with a refresh
            if previous != .hidden { refreshNow() }
        }
    }
}
