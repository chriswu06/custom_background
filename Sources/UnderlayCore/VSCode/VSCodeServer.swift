import Foundation

/// Why the editor is not running, with the last lines the server printed.
public struct VSCodeFailure: Equatable, Sendable {
    public let message: String
    public let output: [String]
}

/// The user's own VS Code as a server for this Mac only (`code serve-web`), from the first question
/// about Microsoft's terms to its end.
@MainActor @Observable
public final class VSCodeServer {
    public enum Phase: Equatable, Sendable {
        case off
        /// VS Code isn't installed.
        case missing
        case needsAgreement
        case starting
        /// VS Code is getting its server part from Microsoft.
        case downloading
        case running(VSCodeAddress)
        case failed(VSCodeFailure)
    }

    public private(set) var phase = Phase.off

    @ObservationIgnored private let settings: VSCodeSettings
    @ObservationIgnored private let directory: URL
    @ObservationIgnored private let pause: Duration
    @ObservationIgnored private let findCommand: () -> URL?
    @ObservationIgnored private var process: VSCodeProcess?
    @ObservationIgnored private var run: VSCodeServerRun?
    @ObservationIgnored private var output = VSCodeServerOutput(secret: "")
    @ObservationIgnored private var probe: Task<Void, Never>?

    /// Everything VS Code keeps for this panel goes into `directory`, apart from the VS Code app's own
    /// data, so that it can be deleted as a whole. `pause` is the time between looks at a download.
    public init(settings: VSCodeSettings, directory: URL, pause: Duration = .seconds(1), findCommand: @escaping () -> URL?) {
        self.settings = settings
        self.directory = directory
        self.pause = pause
        self.findCommand = findCommand
    }

    private var runs: URL { directory.appending(path: "runs", directoryHint: .isDirectory) }

    // MARK: Starting

    /// Goes as far as the user has allowed. Does nothing while it runs.
    public func start() {
        guard process == nil else { return }
        guard let command = findCommand() else { return phase = .missing }
        guard settings.hasAgreed else { return phase = .needsAgreement }
        VSCodeServerRun.endLeftovers(in: runs)
        let port = VSCodePort.choose(saved: settings.port)
        if !port.isTemporary { settings.port = port.number }
        do {
            let run = try VSCodeServerRun(in: runs)
            self.run = run
            output = VSCodeServerOutput(secret: run.token)
            phase = .starting
            process = try VSCodeProcess(
                command: command, arguments: arguments(port: port.number, tokenFile: run.tokenFile),
                environment: Self.environment(from: ProcessInfo.processInfo.environment),
                onOutput: { [weak self] in self?.read($0, token: run.token, isTemporary: port.isTemporary) },
                onExit: { [weak self] in self?.exited() })
        } catch {
            fail("VS Code could not be started: \(error.localizedDescription)")
        }
    }

    public func agree() {
        settings.hasAgreed = true
        start()
    }

    public func decline() { phase = .off }

    private func arguments(port: Int, tokenFile: URL) -> [String] {
        func path(_ url: URL) -> String { url.path(percentEncoded: false) }
        // `start` got here only because the user agreed, which the last flag tells VS Code.
        return ["serve-web", "--host", "127.0.0.1", "--port", "\(port)",
                VSCodeServerRun.tokenFileFlag, path(tokenFile),
                "--cli-data-dir", path(directory.appending(path: "cli", directoryHint: .notDirectory)),
                "--server-data-dir", path(directory.appending(path: "server", directoryHint: .notDirectory)),
                "--accept-server-license-terms"]
    }

    /// Without what a VS Code terminal sets, in case Underlay was started from one: with those, `code`
    /// would talk to that window instead.
    nonisolated static func environment(from own: [String: String]) -> [String: String] {
        own.filter { !$0.key.hasPrefix("VSCODE_") && !$0.key.hasPrefix("ELECTRON_") }
    }

    private func read(_ data: Data, token: String, isTemporary: Bool) {
        output.add(data)
        guard probe == nil, let port = output.port else { return }
        let address = VSCodeAddress(port: port, token: token, isTemporary: isTemporary)
        probe = Task { [weak self, pause] in
            while !Task.isCancelled {
                let answer = await VSCodeProbe.ask(address)
                guard let self, !Task.isCancelled else { return }
                switch answer {
                case .ready: return phase = .running(address)
                case .failed(let message): return fail(message)
                case .downloading: phase = .downloading
                }
                try? await Task.sleep(for: pause)
            }
        }
    }

    // MARK: Ending

    /// Ends the server and waits until it is gone.
    public func stop() {
        end()
        phase = .off
    }

    /// For trouble that only the page shows.
    public func fail(_ message: String) {
        let lines = output.lastLines
        end()
        phase = .failed(VSCodeFailure(message: message, output: lines))
    }

    private func exited() {
        if case .running = phase { fail("VS Code’s server ended.") } else { fail("VS Code’s server ended before it was ready.") }
    }

    private func end() {
        probe?.cancel()
        probe = nil
        process?.stop()
        process = nil
        run?.remove()
        run = nil
    }

    /// Ends the server and deletes all it kept, the agreement included.
    public func forget() throws {
        stop()
        settings.forget()
        phase = .needsAgreement
        guard FileManager.default.fileExists(atPath: directory.path(percentEncoded: false)) else { return }
        // The server part has thousands of files, so they are only moved away here.
        let trash = FileManager.default.temporaryDirectory.appending(path: "Underlay-\(UUID().uuidString)")
        try FileManager.default.moveItem(at: directory, to: trash)
        Task.detached(priority: .utility) { try? FileManager.default.removeItem(at: trash) }
    }

    /// Whether a command is running in one of the editor's terminals.
    public var hasRunningCommand: Bool {
        guard let process else { return false }
        return VSCodeProcessTable.hasRunningCommand(below: process.id, in: VSCodeProcessTable.all())
    }
}
