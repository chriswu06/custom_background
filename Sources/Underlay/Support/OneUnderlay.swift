import AppKit

/// Only one Underlay at a time. When the app is rebuilt or updated in place, macOS no longer sees the
/// running Underlay as the app that was clicked and starts a second one, with its own overlay and
/// hotkeys. That second one asks the first to come back as Translucent, as a click on a running app
/// would, and quits.
enum OneUnderlay {
    /// The other Underlay with this app's identity, if one runs; nil for a build without a bundle.
    @MainActor static func running() -> NSRunningApplication? {
        guard let id = Bundle.main.bundleIdentifier else { return nil }
        let me = ProcessInfo.processInfo.processIdentifier
        return NSRunningApplication.runningApplications(withBundleIdentifier: id)
            .first { $0.processIdentifier != me && !$0.isTerminated }
    }

    /// The name of the request to come back, which only says that; anyone may post it, as anyone may open the app.
    static var reopenName: Notification.Name? {
        Bundle.main.bundleIdentifier.map { Notification.Name("\($0).reopen") }
    }

    /// Hands over to the Underlay already running and quits; returns when there is none.
    @MainActor static func handOver() {
        guard running() != nil, let name = reopenName else { return }
        DistributedNotificationCenter.default().postNotificationName(name, object: nil, userInfo: nil, deliverImmediately: true)
        exit(0)
    }

    /// Calls `reopen` when a second Underlay hands over.
    @MainActor static func listen(_ reopen: @escaping @MainActor () -> Void) {
        guard let name = reopenName else { return }
        DistributedNotificationCenter.default().addObserver(forName: name, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { reopen() }
        }
    }
}
