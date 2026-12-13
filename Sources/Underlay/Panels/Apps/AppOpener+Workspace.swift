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
                do {
                    _ = try await NSWorkspace.shared.openApplication(at: app.url, configuration: .init())
                } catch {
                    throw AppOpenError.refused((error as NSError).localizedFailureReason)
                }
            }
        })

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
