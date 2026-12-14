import Foundation
import OwnResponsibility
import Testing
@testable import UnderlayCore

@Suite(.timeLimit(.minutes(1))) struct ChildProgramTests {
    private let shell = URL(filePath: "/bin/sh")

    /// Runs it to its end and returns what it wrote.
    private func run(_ arguments: [String], environment: [String: String] = [:], folder: URL? = nil) throws -> (ChildProgram, String) {
        let pipe = Pipe()
        let child = ChildProgram(shell, arguments, environment: environment, folder: folder, output: pipe)
        try child.run()
        let text = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        child.waitUntilExit()
        return (child, text)
    }

    @Test func itAnswersForItself() throws {
        let child = ChildProgram(shell, ["-c", "sleep 30"])
        try child.run()
        defer { child.terminate() }
        #expect(responsible_process(child.id) == child.id)
        #expect(responsible_process(getpid()) != child.id)
    }

    @Test func vsCodesServerAnswersForItselfToo() async throws {
        try await MainActor.run {
            let process = try VSCodeProcess(command: shell, arguments: ["-c", "sleep 30"], environment: [:], onOutput: { _ in }, onExit: {})
            defer { process.stop() }
            #expect(responsible_process(process.id) == process.id)
        }
    }

    @Test func argumentsVariablesAndFolderArriveAsTheyAre() throws {
        let (child, text) = try run(["-c", #"echo "[$0][$A]"; pwd"#, "a 'b' $HOME"], environment: ["A": "b c"], folder: URL(filePath: "/usr/share"))
        #expect(text == "[a 'b' $HOME][b c]\n/usr/share\n")
        #expect(child.exit == .code(0) && !child.isRunning)
    }

    @Test func theEndIsToldWithItsCodeOrSignal() async throws {
        #expect(try run(["-c", "exit 7"]).0.exit == .code(7))
        let child = ChildProgram(shell, ["-c", "sleep 30"])
        await withCheckedContinuation { done in
            child.onExit = { done.resume() }
            do { try child.run() } catch { Issue.record(error) }
            #expect(child.isRunning)
            child.terminate()
        }
        #expect(child.exit == .signal(SIGTERM) && !child.isRunning)
        child.terminate() // must not reach anyone else
    }

    @Test func itGetsNoOtherOpenFiles() throws {
        let secret = open("/etc/hosts", O_RDONLY) // without close-on-exec
        defer { close(secret) }
        #expect(try run(["-c", "[ -e /dev/fd/\(secret) ] && echo open || echo closed"]).1 == "closed\n")
    }

    @Test func aMissingProgramThrows() {
        #expect(throws: POSIXError.self) { try ChildProgram(URL(filePath: "/none"), []).run() }
    }
}
