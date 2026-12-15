import AppKit
import UnderlayCore

/// The Spotify app on this Mac. Nothing here starts it but `launch`, which the player uses only to play something.
struct LocalSpotify: SpotifyAppControl {
    static let bundleID = "com.spotify.client"
    /// Every event waits for an answer, and the first one for the user's permission, so never on the main thread.
    private static let queue = DispatchQueue(label: "local.underlay.spotify")

    private static var running: NSRunningApplication? {
        NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first { !$0.isTerminated }
    }

    func status() -> SpotifyAppStatus {
        if Self.running != nil { return .running }
        return NSWorkspace.shared.urlForApplication(withBundleIdentifier: Self.bundleID) == nil ? .notInstalled : .closed
    }

    func playback(known: SpotifyItem?) async throws -> SpotifyPlayback? { try await Self.ask { try $0.playback(known: known) } }

    func perform(_ command: SpotifyCommand) async throws { try await Self.ask { try $0.perform(command) } }

    private static func ask<Answer: Sendable>(_ work: @escaping @Sendable (SpotifyAppleEvents) throws -> Answer) async throws -> Answer {
        try await withCheckedThrowingContinuation { continuation in
            queue.async {
                continuation.resume(with: Result {
                    guard let running else { throw SpotifyAppError.closed }
                    let target = NSAppleEventDescriptor(processIdentifier: running.processIdentifier)
                    try askPermission(for: target)
                    return try work(SpotifyAppleEvents(target: target))
                })
            }
        }
    }

    /// What is playing, only if the user already let Underlay ask Spotify: macOS's question is never shown for it.
    static func playbackWithoutAsking() async -> SpotifyPlayback? {
        await withCheckedContinuation { continuation in
            queue.async {
                guard let running else { return continuation.resume(returning: nil) }
                let target = NSAppleEventDescriptor(processIdentifier: running.processIdentifier)
                guard AEDeterminePermissionToAutomateTarget(target.aeDesc, typeWildCard, typeWildCard, false) == noErr else {
                    return continuation.resume(returning: nil)
                }
                continuation.resume(returning: try? SpotifyAppleEvents(target: target).playback(known: nil))
            }
        }
    }

    /// Waits as long as macOS shows its question, which it does only once. The events themselves give up sooner.
    private static func askPermission(for target: NSAppleEventDescriptor) throws {
        switch AEDeterminePermissionToAutomateTarget(target.aeDesc, typeWildCard, typeWildCard, true) {
        case OSStatus(errAEEventNotPermitted): throw SpotifyAppError.notPermitted
        case OSStatus(procNotFound): throw SpotifyAppError.closed
        default: return // the events tell what else is wrong
        }
    }

    /// What the app tells every other one when it plays something else. Its `userInfo` describes the song.
    static let playerChanged = Notification.Name("com.spotify.client.PlaybackStateChanged")

    func launch() async throws {
        guard let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: Self.bundleID) else { throw SpotifyAppError.closed }
        try await HiddenLaunch.open(app)
    }

    /// Calls back when Spotify starts, ends, or plays something else.
    @MainActor
    final class Watcher: NSObject {
        private let changed: () -> Void

        init(changed: @escaping () -> Void) {
            self.changed = changed
            super.init()
            DistributedNotificationCenter.default().addObserver(
                self, selector: #selector(playerChanged), name: LocalSpotify.playerChanged, object: nil,
                suspensionBehavior: .deliverImmediately) // Underlay is hardly ever the active app
            for name in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification] {
                NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(appsChanged), name: name, object: nil)
            }
        }

        func stop() {
            DistributedNotificationCenter.default().removeObserver(self)
            NSWorkspace.shared.notificationCenter.removeObserver(self)
        }

        @objc private func playerChanged() { changed() }

        @objc private func appsChanged(_ notification: Notification) {
            let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            if app?.bundleIdentifier == LocalSpotify.bundleID { changed() }
        }
    }
}
