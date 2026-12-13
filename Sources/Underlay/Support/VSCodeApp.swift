import AppKit
import UnderlayCore

/// The user's own VS Code.
@MainActor
enum VSCodeApp {
    static let downloadPage = URL(string: "https://code.visualstudio.com/download")!

    /// Its `code` command, also when that was never installed into the shell.
    static var command: URL? {
        let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.microsoft.VSCode")
        let inApp = app?.appending(path: "Contents/Resources/app/bin", directoryHint: .isDirectory)
        return ToolLocator.find("code", extra: inApp.map { [$0] } ?? [])
    }

    /// Opens `file` with the cursor on `line` (from 1).
    static func open(file: URL, line: Int) throws {
        try open(["--goto", "\(file.path(percentEncoded: false)):\(line)"])
    }

    /// Runs its command with these arguments.
    static func open(_ arguments: [String]) throws {
        guard let command else { throw CocoaError(.fileNoSuchFile) }
        let process = Process()
        process.executableURL = command
        // As separate arguments, so nothing in a file's name is ever run by a shell.
        process.arguments = arguments
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try process.run()
    }
}
