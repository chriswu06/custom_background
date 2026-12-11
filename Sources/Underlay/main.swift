import AppKit

MainActor.assumeIsolated {
    let app = NSApplication.shared
    app.setActivationPolicy(.accessory)
    let delegate = AppDelegate(demo: CommandLine.arguments.contains("--demo"))
    app.delegate = delegate
    withExtendedLifetime(delegate) { app.run() }
}
