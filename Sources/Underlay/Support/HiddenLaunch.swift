import AppKit

/// Starts an app that should stay out of sight.
@MainActor
enum HiddenLaunch {
    /// Some apps show their window, or come to the front, a moment after they started, even if told not to.
    private static let watchTime = Duration.seconds(8)

    /// Returns when the app runs. For some seconds more it is hidden again if it shows itself, and the keyboard goes back to where it was.
    static func open(_ url: URL) async throws {
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = false
        configuration.hides = true
        configuration.addsToRecentItems = false
        let before = NSWorkspace.shared.frontmostApplication
        let app = try await NSWorkspace.shared.openApplication(at: url, configuration: configuration)
        Task { await keepHidden(app, before: before) }
    }

    private static func keepHidden(_ app: NSRunningApplication, before: NSRunningApplication?) async {
        let clock = ContinuousClock(), end = clock.now + watchTime
        while clock.now < end, !app.isTerminated {
            let tookOver = app.isActive
            if tookOver || !app.isHidden { app.hide() }
            if tookOver, let before, !before.isTerminated { before.activate() }
            try? await Task.sleep(for: .milliseconds(60))
        }
    }
}
