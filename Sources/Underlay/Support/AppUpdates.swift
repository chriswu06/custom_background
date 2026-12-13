import AppKit
import Sparkle

/// Looks for a new version on GitHub, only when the user asks. Sparkle shows what it finds, checks its signature and installs it.
@MainActor
enum AppUpdates {
    private static var controller: SPUStandardUpdaterController?

    /// Only an app bundle from a release has the key that updates are checked against.
    static var isAvailable: Bool {
        Bundle.main.bundleURL.pathExtension == "app" && !(Bundle.main.object(forInfoDictionaryKey: "SUPublicEDKey") as? String ?? "").isEmpty
    }

    static func check() {
        guard isAvailable else { return }
        let controller = controller ?? SPUStandardUpdaterController(startingUpdater: true, updaterDelegate: nil, userDriverDelegate: nil)
        self.controller = controller
        controller.checkForUpdates(nil)
    }
}
