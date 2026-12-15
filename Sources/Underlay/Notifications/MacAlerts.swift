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
    /// What the user chose on a ringing call's alert.
    enum CallChoice { case answer, decline, open }
    @ObservationIgnored var onCall: (CallChoice) -> Void = { _ in }

    nonisolated static let callCategory = "underlay.call"
    nonisolated static let ringingID = "underlay.ringing"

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
        center.setNotificationCategories([UNNotificationCategory(identifier: Self.callCategory, actions: [
            UNNotificationAction(identifier: "answer", title: "Answer", options: [.foreground]),
            UNNotificationAction(identifier: "decline", title: "Decline", options: [.destructive]),
        ], intentIdentifiers: [], options: [])])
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
        Task {
            await askIfNeeded()
            guard permission == .allowed else { return }
            // A song's cover, when it comes in time; the notice goes without it otherwise.
            if notice.kind == .spotify, let cover = await SongArt.attachment(for: notice, within: .seconds(2)) { content.attachments = [cover] }
            // Every other one shows Clay.
            if content.attachments.isEmpty, let face = ClayFace.attachment() { content.attachments = [face] }
            try? await center.add(UNNotificationRequest(identifier: notice.id, content: content, trigger: nil))
        }
    }

    /// Underlay's own alert for a call that rings, with its icon and Answer and Decline. The call's own alert is there as well.
    func ring(_ call: RingingCall) {
        guard let center else { return }
        let content = UNMutableNotificationContent()
        content.title = call.caller
        content.body = call.note
        content.categoryIdentifier = Self.callCategory
        content.threadIdentifier = NoticeKind.calls.rawValue
        // FaceTime rings already.
        content.sound = nil
        if let face = ClayFace.attachment() { content.attachments = [face] }
        let request = UNNotificationRequest(identifier: Self.ringingID, content: content, trigger: nil)
        Task {
            await askIfNeeded()
            if permission == .allowed { try? await center.add(request) }
        }
    }

    /// The call was answered, declined or ended somewhere.
    func stopRinging() {
        center?.removeDeliveredNotifications(withIdentifiers: [Self.ringingID])
        center?.removePendingNotificationRequests(withIdentifiers: [Self.ringingID])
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
        if response.notification.request.content.categoryIdentifier == Self.callCategory {
            let choice: CallChoice = switch response.actionIdentifier {
            case "answer": .answer
            case "decline": .decline
            default: .open
            }
            Task { @MainActor in self.onCall(choice) }
        } else if response.actionIdentifier == UNNotificationDefaultActionIdentifier,
           let target = Notice.Target(userInfo: response.notification.request.content.userInfo) {
            Task { @MainActor in self.open(target) }
        }
        completion()
    }
}
