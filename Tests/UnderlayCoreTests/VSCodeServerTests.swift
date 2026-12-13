import Foundation
import Testing
@testable import UnderlayCore

@MainActor @Suite(.timeLimit(.minutes(1))) final class VSCodeServerTests {
    let folder: URL
    let settings: VSCodeSettings
    let defaults: UserDefaults
    let code: FakeCode

    init() throws {
        folder = FileManager.default.temporaryDirectory.appending(path: "vscode-\(UUID().uuidString)", directoryHint: .isDirectory)
        // A path keeps the file out of the user's Preferences folder.
        defaults = UserDefaults(suiteName: folder.appending(path: "settings").path)!
        settings = VSCodeSettings(defaults: defaults)
        code = try FakeCode(in: folder.appending(path: "bin"))
    }

    deinit { try? FileManager.default.removeItem(at: folder) }

    var data: URL { folder.appending(path: "My Data") }
    var runs: [String] { (try? FileManager.default.contentsOfDirectory(atPath: data.appending(path: "runs").path)) ?? [] }

    func server(installed: Bool = true, agreed: Bool = true) -> VSCodeServer {
        settings.hasAgreed = agreed
        return VSCodeServer(settings: settings, directory: data, pause: .milliseconds(20),
                            findCommand: { [code] in installed ? code.command : nil })
    }

    func address(_ server: VSCodeServer) async throws -> VSCodeAddress {
        while true {
            if case .running(let address) = server.phase { return address }
            if case .failed(let failure) = server.phase { throw Failed(failure: failure) }
            try await Task.sleep(for: .milliseconds(10))
        }
    }

    struct Failed: Error { let failure: VSCodeFailure }

    func failure(_ server: VSCodeServer) async throws -> VSCodeFailure {
        while true {
            if case .failed(let failure) = server.phase { return failure }
            try await Task.sleep(for: .milliseconds(10))
        }
    }

    func isAlive(_ id: pid_t) -> Bool { VSCodeProcessTable.entry(id) != nil }

    // MARK: Before it runs

    @Test func withoutVSCodeItSaysSo() {
        let server = server(installed: false)
        server.start()
        #expect(server.phase == .missing)
    }

    @Test func nothingIsStartedBeforeTheUserAgrees() async throws {
        let server = server(agreed: false)
        server.start()
        #expect(server.phase == .needsAgreement)
        server.decline()
        #expect(server.phase == .off && !settings.hasAgreed)
        server.start()
        #expect(server.phase == .needsAgreement)
        try await Task.sleep(for: .milliseconds(200))
        #expect(code.starts.isEmpty && runs.isEmpty)

        server.agree()
        #expect(settings.hasAgreed && server.phase == .starting)
        _ = try await address(server)
        #expect(try #require(code.starts.first).arguments.contains("--accept-server-license-terms"))
        server.stop()
    }

    // MARK: Running

    @Test func itRunsAndAnswersOnlyWithItsToken() async throws {
        let server = server()
        server.start()
        #expect(server.phase == .starting)
        let address = try await address(server)
        #expect(address.port == settings.port && !address.isTemporary)

        // Each with cookies of its own, as a browser without the editor's would have.
        func status(_ url: String) async throws -> Int {
            try await URLSession(configuration: .ephemeral).send(URLRequest(url: URL(string: url)!)).1.statusCode
        }
        #expect(try await status(address.url(opening: "/a b").absoluteString) == 200)
        #expect(try await status("http://127.0.0.1:\(address.port)/") == 403)
        #expect(try await status("http://127.0.0.1:\(address.port)/?tkn=wrong") == 403)
        server.stop()
    }

    @Test func theServerGetsItsOwnFoldersAndNoSecretInItsArguments() async throws {
        let server = server()
        server.start()
        let address = try await address(server)
        let start = try #require(code.starts.first)
        #expect(start.arguments.first == "serve-web")
        #expect(start.value(of: "--host") == "127.0.0.1")
        #expect(start.value(of: "--port") == "\(address.port)")
        #expect(start.value(of: "--cli-data-dir") == data.appending(path: "cli").path)
        #expect(start.value(of: "--server-data-dir") == data.appending(path: "server").path)
        #expect(start.token == address.token && !start.arguments.joined().contains(address.token))
        // VS Code reads the file again for each part it starts later.
        #expect(try FileManager.default.fileExists(atPath: #require(start.value(of: "--connection-token-file"))))
        server.stop()
        #expect(runs.isEmpty)
    }

    @Test func variablesOfAVSCodeThatStartedUnderlayAreLeftOut() {
        let environment = VSCodeServer.environment(from: ["PATH": "/bin", "VSCODE_IPC_HOOK_CLI": "x", "ELECTRON_RUN_AS_NODE": "1", "HOME": "/h"])
        #expect(environment == ["PATH": "/bin", "HOME": "/h"])
    }

    @Test func stoppingEndsTheWholeServer() async throws {
        let server = server()
        server.start()
        _ = try await address(server)
        let start = try #require(code.starts.first)
        #expect(isAlive(start.pid) && isAlive(start.child))
        server.stop()
        #expect(server.phase == .off)
        #expect(!isAlive(start.pid) && !isAlive(start.child))
    }

    @Test func itCanBeStoppedWhileStarting() async throws {
        try code.use(.init(hangs: true))
        let server = server()
        server.start()
        try await wait { !code.starts.isEmpty }
        let start = try #require(code.starts.first)
        #expect(server.phase == .starting)
        server.stop()
        #expect(server.phase == .off && runs.isEmpty)
        #expect(!isAlive(start.pid) && !isAlive(start.child))
    }

    @Test func downloadingIsShownUntilItIsDone() async throws {
        try code.use(.init(downloads: 3))
        let server = server()
        server.start()
        try await wait { server.phase == .downloading }
        _ = try await address(server)
        server.stop()
    }

    @Test func itCanBeStoppedWhileDownloading() async throws {
        try code.use(.init(downloads: 1_000_000))
        let server = server()
        server.start()
        try await wait { server.phase == .downloading }
        server.stop()
        try await Task.sleep(for: .milliseconds(200))
        #expect(server.phase == .off)
    }

    @Test func startingTwiceStartsOne() async throws {
        let server = server()
        server.start()
        server.start()
        _ = try await address(server)
        server.start()
        #expect(code.starts.count == 1)
        server.stop()
    }

    // MARK: Failing

    @Test func aServerThatEndsWhileStartingSaysWhy() async throws {
        try code.use(.init(exit: "could not start server on the given host/port: in use"))
        let server = server()
        server.start()
        let failure = try await failure(server)
        #expect(failure.message == "VS Code’s server ended before it was ready.")
        #expect(failure.output.last == "could not start server on the given host/port: in use")
        #expect(runs.isEmpty)

        try code.use(.init())
        server.start()
        _ = try await address(server)
        server.stop()
    }

    @Test func aServerThatEndsLaterSaysSo() async throws {
        let server = server()
        server.start()
        let token = try await address(server).token
        kill(try #require(code.starts.first).pid, SIGKILL)
        let failure = try await failure(server)
        #expect(failure.message == "VS Code’s server ended.")
        #expect(!failure.output.joined().contains(token))
        #expect(try !isAlive(#require(code.starts.first).child))
    }

    @Test func anErrorTheServerReportsIsShownAndEndsIt() async throws {
        try code.use(.init(error: "Could not check for update: offline"))
        let server = server()
        server.start()
        let failure = try await failure(server)
        #expect(failure.message == "Error serving request: Could not check for update: offline")
        #expect(try !isAlive(#require(code.starts.first).pid))
    }

    @Test func aCommandThatCannotRunFails() async throws {
        let broken = folder.appending(path: "broken")
        try Data("not a program".utf8).write(to: broken)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: broken.path)
        settings.hasAgreed = true
        let server = VSCodeServer(settings: settings, directory: data, findCommand: { broken })
        server.start()
        #expect(try await failure(server).message.hasPrefix("VS Code could not be started"))
        #expect(runs.isEmpty)
    }

    // MARK: Port

    @Test func thePortStaysTheSameBetweenStarts() async throws {
        let server = server()
        server.start()
        let first = try await address(server)
        server.stop()
        server.start()
        let second = try await address(server)
        #expect(first.port == second.port)
        #expect(first.token != second.token)
        server.stop()
    }

    @Test func aTakenPortIsReplacedForNowOnly() async throws {
        let server = server()
        server.start()
        let usual = try await address(server).port
        server.stop()

        // Another program on the same port.
        let other = try VSCodeProcess(command: code.command, arguments: ["serve-web", "--host", "127.0.0.1", "--port", "\(usual)",
                                                                         "--accept-server-license-terms"],
                                      environment: [:], onOutput: { _ in }, onExit: {})
        try await wait { !VSCodePort.isFree(usual) }
        server.start()
        let now = try await address(server)
        #expect(now.port != usual && now.isTemporary)
        #expect(settings.port == usual)
        server.stop()
        other.stop()
    }

    // MARK: Settings

    @Test func theEditorStartsWithTheLastFolderOrTheChosenOne() {
        #expect(settings.folderAtStart == nil)
        settings.lastFolder = "/a"
        #expect(settings.folderAtStart == "/a")
        settings.chosenFolder = "/b"
        #expect(settings.folderAtStart == "/b")
        settings.chosenFolder = nil
        #expect(settings.folderAtStart == "/a")
    }

    @Test func forgettingRemovesTheAgreementTheSettingsAndTheFiles() async throws {
        settings.lastFolder = "/a"
        settings.chosenFolder = "/b"
        let server = server()
        server.start()
        _ = try await address(server)
        try server.forget()
        #expect(server.phase == .needsAgreement)
        #expect(!settings.hasAgreed && settings.port == nil && settings.folderAtStart == nil)
        #expect(!FileManager.default.fileExists(atPath: data.path))
        #expect(defaults.dictionaryRepresentation().keys.allSatisfy { !$0.hasPrefix("vscode.") })
    }
}
