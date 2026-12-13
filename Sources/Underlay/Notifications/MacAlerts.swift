import AppKit
import UserNotifications
import UnderlayCore

/// Shows notices through macOS, and opens what they are about when they are clicked.
@MainActor @Observable
final class MacAlerts: NSObject {
    enum Permission {
        /// Demo mode, or a build without an app around it, for which macOS has no notifications.
        case unavailable
        case notAsked, allowed, refused
    }

    private(set) var permission = Permission.unavailable

    @ObservationIgnored private let center: UNUserNotificationCenter?
    @ObservationIgnored private let open: (Notice.Target) -> Void

    /// Make it while Underlay launches: a click on an old notification may be what started it.
    init(isDemo: Bool, open: @escaping (Notice.Target) -> Void) {
        // Without an app bundle `current()` crashes.
        let isApp = Bundle.main.bundleIdentifier != nil && Bundle.main.bundleURL.pathExtension == "app"
        center = isDemo || !isApp ? nil : .current()
        self.open = open
        super.init()
        guard let center else { return }
        permission = .notAsked
        center.delegate = self
        Task { await refresh() }
    }

    /// macOS does not tell when the user changes this in System Settings.
    func refresh() async {
        guard let center else { return }
        let now: Permission = switch await center.notificationSettings().authorizationStatus {
        case .notDetermined: .notAsked
        case .denied: .refused
        default: .allowed
        }
        if now != permission { permission = now }
    }

    /// Shows macOS's question, which it does only once.
    func askIfNeeded() async {
        await refresh()
        guard let center, permission == .notAsked else { return }
        _ = try? await center.requestAuthorization(options: [.alert, .sound])
        await refresh()
    }

    func show(_ notice: Notice) {
        guard let center else { return }
        let content = UNMutableNotificationContent()
        content.title = notice.title
        content.body = notice.body
        content.userInfo = notice.target.userInfo
        content.threadIdentifier = notice.kind.rawValue
        content.sound = notice.kind == .spotify ? nil : .default // it would play into the song
        let request = UNNotificationRequest(identifier: notice.id, content: content, trigger: nil)
        Task {
            await askIfNeeded()
            if permission == .allowed { try? await center.add(request) }
        }
    }

    static func openSystemSettings() {
        let app = Bundle.main.bundleIdentifier.map { "?id=" + $0 } ?? ""
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension" + app)!)
    }
}

extension MacAlerts: UNUserNotificationCenterDelegate {
    /// Otherwise macOS shows nothing while Underlay is the active app.
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                            withCompletionHandler completion: @escaping (UNNotificationPresentationOptions) -> Void) {
        completion([.banner, .list, .sound])
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                            withCompletionHandler completion: @escaping () -> Void) {
        if response.actionIdentifier == UNNotificationDefaultActionIdentifier,
           let target = Notice.Target(userInfo: response.notification.request.content.userInfo) {
            Task { @MainActor in self.open(target) }
        }
        completion()
    }
}
