import AppKit
import ApplicationServices
import UnderlayCore

/// Watches the alert macOS shows for a call, FaceTime's or the iPhone's, so that Front can offer the same buttons. It reads the alert
/// through Accessibility once a second, only while the Calls tab is turned on, and presses the alert's own buttons: the call itself
/// stays with FaceTime or Phone. Nothing of it is kept or logged.
@MainActor @Observable
final class CallAlertWatch {
    static let shared = CallAlertWatch()

    private(set) var call: RingingCall?
    /// Set after a press that changed nothing, so the card can say to use the alert itself.
    private(set) var problem: String?
    /// A made-up call for the demo and for pictures of the card.
    var demoCall: RingingCall? { didSet { call = demoCall } }

    /// For Underlay's own alert while a call rings.
    weak var alerts: MacAlerts?
    /// After Answer took, here or on Underlay's alert: the Calls tab in Front.
    var onAnswered: (RingingCall) -> Void = { _ in }
    /// A click on Underlay's alert itself.
    var onOpen: () -> Void = {}
    /// Bring a FaceTime call that was started in FaceTime into the Calls tab.
    var onAdopt: () -> Void = {}

    private var task: Task<Void, Never>?

    func run(_ isOn: Bool) {
        task?.cancel()
        task = nil
        guard isOn else {
            call = demoCall
            return
        }
        task = Task { [weak self] in
            while !Task.isCancelled {
                let found = await Task.detached { CallAlert.read() }.value
                guard let self else { return }
                if self.demoCall == nil, self.call != found {
                    if found?.stage != self.call?.stage { self.problem = nil }
                    self.announce(found, after: self.call)
                    self.call = found
                }
                try? await Task.sleep(for: .seconds(found == nil ? 1 : 0.5))
            }
        }
    }

    /// Underlay's own alert, with its icon, while the call rings, if the user wants alerts for calls.
    private func announce(_ now: RingingCall?, after before: RingingCall?) {
        let rings = now?.stage == .ringing, rang = before?.stage == .ringing
        if rings, !rang, let now, AppSettings().noticePreferences(.calls).isOn, AppSettings().noticePreferences(.calls).asAlert {
            alerts?.ring(now)
        } else if !rings, rang {
            alerts?.stopRinging()
        }
    }

    /// From Underlay's alert.
    func choose(_ choice: MacAlerts.CallChoice) {
        switch choice {
        case .answer: press(.answer)
        case .decline: press(.decline)
        case .open: onOpen()
        }
    }

    /// Presses the alert's button, then looks whether the call went on. `then` is told whether it did.
    func press(_ button: RingingCall.Button, then: @escaping (Bool) -> Void = { _ in }) {
        guard let before = call else { return }
        problem = nil
        if demoCall != nil {
            demoCall = button == .answer && !before.isVideo
                ? RingingCall(app: before.app, summary: before.summary, buttonNames: ["Mute", "End"]) : nil
            if button == .answer { onAnswered(before) }
            then(true)
            return
        }
        Task {
            let pressed = await Task.detached { CallAlert.press(button) }.value
            try? await Task.sleep(for: .seconds(1))
            let after = await Task.detached { CallAlert.read() }.value
            let changed = after != before
            if !changed { await Task.detached { CallAlert.closeMenus() }.value }
            call = after
            problem = pressed && changed ? nil : "macOS didn’t take that from Underlay. Use the call’s own alert at the top right."
            if before.stage == .ringing, after?.stage != .ringing { alerts?.stopRinging() }
            if pressed && changed && button == .answer { onAnswered(before) }
            then(pressed && changed)
        }
    }
}

/// The alert in Notification Center, through Accessibility. Each call waits for Notification Center, so never on the main thread.
private enum CallAlert {
    static let identifier = "FACETIME_NOTIFICATION"

    static func read() -> RingingCall? {
        guard let banner = banner() else { return nil }
        var app = "", summary = "", buttons: [String] = []
        walk(banner) { element in
            let role = string(element, kAXRoleAttribute)
            let text = string(element, kAXDescriptionAttribute)
            if string(element, kAXIdentifierAttribute) == "AvatarView" {
                app = text
            } else if role == "AXGenericElement", summary.isEmpty {
                summary = text
            } else if role == kAXButtonRole || role == kAXPopUpButtonRole {
                buttons.append(text)
            }
        }
        return RingingCall(app: app, summary: summary, buttonNames: buttons)
    }

    /// False if the alert or the button is gone, or macOS refused.
    static func press(_ button: RingingCall.Button) -> Bool {
        guard let banner = banner() else { return false }
        var target: AXUIElement?
        walk(banner) { element in
            let role = string(element, kAXRoleAttribute)
            if target == nil, role == kAXButtonRole || role == kAXPopUpButtonRole, string(element, kAXDescriptionAttribute) == button.rawValue {
                target = element
            }
        }
        guard let target else { return false }
        return AXUIElementPerformAction(target, kAXPressAction as CFString) == .success
    }

    /// FaceTime's Answer and Decline have menus. If a press opened one instead of answering, it is closed again.
    static func closeMenus() {
        guard let banner = banner() else { return }
        walk(banner) { element in
            if string(element, kAXRoleAttribute) == kAXMenuRole { AXUIElementPerformAction(element, kAXCancelAction as CFString) }
        }
    }

    private static func banner() -> AXUIElement? {
        guard AXIsProcessTrusted(),
              let center = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.notificationcenterui").first else { return nil }
        let app = AXUIElementCreateApplication(center.processIdentifier)
        AXUIElementSetMessagingTimeout(app, 0.5)
        for window in children(app, kAXWindowsAttribute) {
            var found: AXUIElement?
            walk(window, depth: 0, limit: 7) { element in
                if found == nil, string(element, kAXIdentifierAttribute) == identifier { found = element }
            }
            if let found { return found }
        }
        return nil
    }

    private static func walk(_ element: AXUIElement, depth: Int = 0, limit: Int = 8, _ visit: (AXUIElement) -> Void) {
        visit(element)
        guard depth < limit else { return }
        for child in children(element, kAXChildrenAttribute) { walk(child, depth: depth + 1, limit: limit, visit) }
    }

    private static func children(_ element: AXUIElement, _ name: String) -> [AXUIElement] {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success else { return [] }
        return value as? [AXUIElement] ?? []
    }

    private static func string(_ element: AXUIElement, _ name: String) -> String {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success else { return "" }
        return value as? String ?? ""
    }
}
