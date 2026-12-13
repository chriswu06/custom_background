import AppKit
import UnderlayCore

extension AppOpener {
    /// Really opens apps. One that already runs comes to the front.
    @MainActor static let workspace = AppOpener(
        progress: { action, app in action == .open ? "Opening \(app.name)…" : "Showing \(app.name) in Finder…" },
        perform: { action, app in
            guard FileManager.default.fileExists(atPath: app.url.path) else { throw AppOpenError.missing }
            switch action {
            case .reveal:
                NSWorkspace.shared.activateFileViewerSelecting([app.url])
            case .open:
                try await launch(app.url)
            }
        })

    /// Returns once macOS has started the app, or could not. Plain `await openApplication(…)` would not
    /// wait: it means the variant without a completion handler.
    private static func launch(_ app: URL) async throws {
        try await withCheckedThrowingContinuation { (done: CheckedContinuation<Void, any Error>) in
            NSWorkspace.shared.openApplication(at: app, configuration: .init()) { _, error in
                if let error {
                    done.resume(throwing: AppOpenError.refused((error as NSError).localizedFailureReason))
                } else {
                    done.resume()
                }
            }
        }
    }

    /// Only says what it would do, long enough to be read.
    @MainActor static let demo = AppOpener(
        progress: { action, app in
            action == .open ? "Demo: \(app.name) would open now." : "Demo: Finder would show \(app.name) now."
        },
        perform: { _, _ in try await Task.sleep(for: .seconds(1.2)) })
}

enum AppOpenError: LocalizedError {
    case missing
    /// With macOS's reason, if it gave one.
    case refused(String?)

    var errorDescription: String? {
        switch self {
        case .missing: "It is no longer where it was."
        case .refused(let reason): reason ?? "Try opening it in Finder to see why."
        }
    }
}
