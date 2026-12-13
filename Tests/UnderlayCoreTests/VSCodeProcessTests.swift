import Foundation
import Testing
@testable import UnderlayCore

@MainActor @Suite(.timeLimit(.minutes(1))) final class VSCodeProcessTests {
    let folder: URL

    init() throws {
        folder = FileManager.default.temporaryDirectory.appending(path: "vscode-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    deinit { try? FileManager.default.removeItem(at: folder) }

    func script(_ text: String) throws -> URL {
        let file = folder.appending(path: "script-\(UUID().uuidString)")
        try Data("#!/bin/bash\n\(text)\n".utf8).write(to: file)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: file.path)
        return file
    }

    @MainActor final class Log {
        var text = ""
        var exits = 0
    }

    func start(_ text: String, _ arguments: [String] = [], log: Log = Log()) throws -> VSCodeProcess {
        try VSCodeProcess(command: script(text), arguments: arguments, environment: ["A": "b c", "PATH": "/usr/bin:/bin"],
                          onOutput: { log.text += String(decoding: $0, as: UTF8.self) }, onExit: { log.exits += 1 })
    }

    func isAlive(_ id: pid_t) -> Bool { VSCodeProcessTable.entry(id) != nil }

    // MARK: Running

    @Test func argumentsAndOutputArriveAsTheyAre() async throws {
        let log = Log()
        let process = try start(#"echo "[$1][$A]"; echo oops >&2; [ -t 0 ] || echo quiet"#, ["a 'b' $HOME"], log: log)
        try await wait { log.exits == 1 }
        #expect(log.text == "[a 'b' $HOME][b c]\noops\nquiet\n")
        #expect(!isAlive(process.id))
    }

    @Test func aMissingProgramThrows() {
        #expect(throws: POSIXError.self) {
            try VSCodeProcess(command: folder.appending(path: "none"), arguments: [], environment: [:], onOutput: { _ in }, onExit: {})
        }
    }

    @Test func stoppingEndsEverythingItStartedAndTellsNobody() async throws {
        let log = Log()
        let process = try start("sleep 100 & echo $!; bash -c 'sleep 100 & echo $!; wait' & wait", log: log)
        try await wait { log.text.split(separator: "\n").count == 2 }
        let children = log.text.split(separator: "\n").compactMap { pid_t($0) }
        #expect(children.allSatisfy(isAlive))
        let time = ContinuousClock().measure { process.stop() }
        #expect(time < .milliseconds(500), "the app's quitting waits for this")
        #expect(!(children + [process.id]).contains(where: isAlive))
        process.stop()
        try await Task.sleep(for: .milliseconds(100))
        #expect(log.exits == 0)
    }

    @Test func aProgramThatIgnoresThePoliteSignalIsKilled() async throws {
        let log = Log()
        let process = try start("trap '' TERM; echo ready; while :; do sleep 1; done", log: log)
        try await wait { log.text == "ready\n" }
        process.stop(grace: 0.1)
        #expect(!isAlive(process.id))
    }

    @Test func whatIsLeftAfterTheProgramEndsIsEndedToo() async throws {
        let log = Log()
        let process = try start("sleep 100 & echo $!", log: log)
        try await wait { log.exits == 1 }
        #expect(!isAlive(process.id))
        #expect(try !isAlive(#require(pid_t(log.text.trimmingCharacters(in: .newlines)))))
    }

    // MARK: Leftovers of a crash

    @Test func theTokenFileIsOnlyForTheUserAndGoesAway() throws {
        let run = try VSCodeServerRun(in: folder)
        func permissions(_ url: URL) throws -> Int? {
            try FileManager.default.attributesOfItem(atPath: url.path)[.posixPermissions] as? Int
        }
        #expect(try String(contentsOf: run.tokenFile, encoding: .utf8) == run.token)
        #expect(try permissions(run.tokenFile) == 0o600)
        #expect(try permissions(run.folder) == 0o700)
        // 256 bits, in the characters VS Code takes.
        #expect(run.token.wholeMatch(of: /[A-Za-z0-9_-]{43}/) != nil)
        #expect(try VSCodeServerRun(in: folder).token != run.token)
        run.remove()
        #expect(!FileManager.default.fileExists(atPath: run.folder.path))
    }

    @Test func aServerWhoseAppIsGoneIsEnded() async throws {
        let log = Log()
        let runs = folder.appending(path: "runs")
        // An owner that is no more: this process id with another start time.
        let run = try VSCodeServerRun(in: runs, owner: .init(id: getpid(), started: 1))
        let process = try start("sleep 100 & echo $!; wait", ["--connection-token-file", run.tokenFile.path], log: log)
        try await wait { !log.text.isEmpty }
        VSCodeServerRun.endLeftovers(in: runs)
        try await wait { log.exits == 1 }
        #expect(!isAlive(process.id))
        #expect(!FileManager.default.fileExists(atPath: run.folder.path))
    }

    @Test func aServerInUseAndOtherProgramsAreLeftAlone() async throws {
        let runs = folder.appending(path: "runs")
        let mine = try VSCodeServerRun(in: runs)
        let gone = try VSCodeServerRun(in: runs, owner: .init(id: getpid(), started: 1))
        let server = try start("sleep 100", ["--connection-token-file", mine.tokenFile.path])
        let bystander = try start("sleep 100", ["--open", gone.tokenFile.path])
        VSCodeServerRun.endLeftovers(in: runs)
        #expect(isAlive(server.id) && isAlive(bystander.id))
        #expect(FileManager.default.fileExists(atPath: mine.tokenFile.path))
        server.stop()
        bystander.stop()
    }

    // MARK: Terminals

    typealias Entry = VSCodeProcessTable.Entry

    /// A server with a terminal whose shell is process 10.
    func table(shell: String = "zsh", foreground: pid_t = 10, _ others: [Entry] = []) -> [Entry] {
        [Entry(id: 1, parent: 0, group: 1, terminal: nil, foreground: 0, name: "code", started: 0),
         Entry(id: 2, parent: 1, group: 1, terminal: nil, foreground: 0, name: "node", started: 0),
         Entry(id: 10, parent: 2, group: 10, terminal: 7, foreground: foreground, name: shell, started: 0)] + others
    }

    func child(_ id: pid_t, of parent: pid_t = 10, group: pid_t, foreground: pid_t) -> Entry {
        Entry(id: id, parent: parent, group: group, terminal: 7, foreground: foreground, name: "make", started: 0)
    }

    @Test func aWaitingShellIsNotWork() {
        #expect(!VSCodeProcessTable.hasRunningCommand(below: 1, in: table()))
        // Such as the helper that some shell prompts keep in the background.
        #expect(!VSCodeProcessTable.hasRunningCommand(below: 1, in: table([child(11, group: 11, foreground: 10)])))
    }

    @Test func aCommandInATerminalIsWork() {
        #expect(VSCodeProcessTable.hasRunningCommand(below: 1, in: table(foreground: 11, [child(11, group: 11, foreground: 11)])))
        // A task: the program itself, or a shell that only runs it.
        #expect(VSCodeProcessTable.hasRunningCommand(below: 1, in: table(shell: "npm")))
        #expect(VSCodeProcessTable.hasRunningCommand(below: 1, in: table([child(11, group: 10, foreground: 10)])))
        #expect(!VSCodeProcessTable.hasRunningCommand(below: 99, in: table(shell: "npm")))
    }

    /// The same with a real terminal, which `script` makes.
    @Test func aRealTerminalIsRecognized() async throws {
        let process = try start("exec /usr/bin/script -q /dev/null /bin/sh -c 'sleep 100; true'")
        try await wait { VSCodeProcessTable.hasRunningCommand(below: process.id, in: VSCodeProcessTable.all()) }
        process.stop()
    }
}

/// Waits until `condition` holds; the suite's time limit ends a wait for something that never comes.
@MainActor func wait(_ condition: () -> Bool) async throws {
    while !condition() { try await Task.sleep(for: .milliseconds(10)) }
}
