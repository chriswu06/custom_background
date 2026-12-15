import AppKit
import UnderlayCore

MainActor.assumeIsolated {
    let app = NSApplication.shared
    let demo = CommandLine.arguments.contains("--demo")
    // A picture of the demo is taken beside a running Underlay; anything else hands over to it.
    if snapshotPath(CommandLine.arguments) == nil { OneUnderlay.handOver() }
    // Info.plist starts Underlay without a Dock icon, so turning it off shows none even for a moment.
    app.setActivationPolicy(DockIcon.policy(shows: !demo && AppSettings().showsInDock))
    let delegate = AppDelegate(demo: demo,
                           snapshotPath: snapshotPath(CommandLine.arguments))
    app.delegate = delegate
    withExtendedLifetime(delegate) { app.run() }
}

/// The value after `--snapshot`, honored only together with `--demo`.
func snapshotPath(_ arguments: [String]) -> String? {
    guard arguments.contains("--demo"), let index = arguments.firstIndex(of: "--snapshot"),
          arguments.indices.contains(index + 1) else { return nil }
    return arguments[index + 1]
}
