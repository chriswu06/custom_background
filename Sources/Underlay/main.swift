import AppKit

MainActor.assumeIsolated {
    let app = NSApplication.shared
    app.setActivationPolicy(.accessory)
    let delegate = AppDelegate(demo: CommandLine.arguments.contains("--demo"),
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
