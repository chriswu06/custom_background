import AppKit
import UnderlayCore

/// The Photos app.
enum PhotosApp {
    enum Failure: LocalizedError {
        case notFound, notPermitted, notShown

        var errorDescription: String? {
            switch self {
            case .notFound: "The Photos app couldn’t be opened."
            case .notPermitted: "Photos is open, but macOS doesn’t let Underlay show a photo there. Allow it in System Settings → Privacy & Security → Automation."
            case .notShown: "Photos is open, but it couldn’t show this photo."
            }
        }
    }

    /// Not on the main actor, because macOS answers on another thread.
    static func open() async throws {
        guard let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: PhotosAppEvents.bundleID) else { throw Failure.notFound }
        try await withCheckedThrowingContinuation { (done: CheckedContinuation<Void, any Error>) in
            NSWorkspace.shared.openApplication(at: app, configuration: .init()) { _, error in
                done.resume(with: error == nil ? .success(()) : .failure(Failure.notFound))
            }
        }
    }

    /// macOS asks the user the first time. The answer, and Photos after a start, can take a while, so this
    /// waits on a thread of its own.
    static func show(_ id: PhotoItem.ID) async throws {
        try await withCheckedThrowingContinuation { (done: CheckedContinuation<Void, any Error>) in
            DispatchQueue.global(qos: .userInitiated).async {
                done.resume(with: Result {
                    let target = NSAppleEventDescriptor(bundleIdentifier: PhotosAppEvents.bundleID)
                    let permission = AEDeterminePermissionToAutomateTarget(target.aeDesc, typeWildCard, typeWildCard, true)
                    if permission == OSStatus(errAEEventNotPermitted) { throw Failure.notPermitted }
                    do {
                        let reply = try PhotosAppEvents.show(id, target: target).sendEvent(options: [.waitForReply, .neverInteract], timeout: 60)
                        if let code = reply.paramDescriptor(forKeyword: AEKeyword(keyErrorNumber)), code.int32Value != 0 { throw Failure.notShown }
                    } catch {
                        throw Failure.notShown
                    }
                })
            }
        }
    }
}
