import Foundation
import Testing
@testable import UnderlayCore

@Suite struct CodeCommandTests {
    let code = CodeCommand(key: "secret")

    func message(_ text: String) -> CodeCommand.Request? { code.request(in: Array(text.utf8)[...]) }

    @Test func aMessageWithTheKeyOpensTheFolder() {
        let path = Data("/tmp/a b;ü".utf8).base64EncodedString()
        #expect(message("secret;\(path)") == .open("/tmp/a b;ü"))
        #expect(message("secret;") == .show)
    }

    @Test func textFromElsewhereDoesNothing() {
        let path = Data("/tmp".utf8).base64EncodedString()
        for text in ["", ";", "secret", "other;\(path)", ";\(path)", "secret;/tmp", "secret;\(Data("tmp".utf8).base64EncodedString())",
                     "secret;\(path);x"] {
            #expect(message(text) == nil, "\(text)")
        }
    }

    @Test func everyTerminalHasItsOwnKey() {
        #expect(CodeCommand().key != CodeCommand().key)
        #expect(CodeCommand().key.count >= 32)
    }

    @Test func onlyZshIsPrepared() {
        let folder = URL(filePath: "/tmp/z", directoryHint: .isDirectory), home = URL(filePath: "/tmp", directoryHint: .isDirectory)
        let bash = TerminalCommand(executable: URL(filePath: "/bin/bash"), environment: [:], folder: home)
        #expect(code.prepare(bash, scripts: folder) == bash)
        let zsh = code.prepare(TerminalCommand(executable: URL(filePath: "/bin/zsh"), environment: ["A": "b"], folder: home), scripts: folder)
        #expect(zsh.environment == ["A": "b", "ZDOTDIR": "/tmp/z", "UNDERLAY_CODE_KEY": "secret"])
    }

    // MARK: With a real shell

    /// Types `lines` into a zsh in a terminal, with `profile` as the user's own files. Returns all it showed.
    func zsh(_ lines: [String], profile: [String: String] = [:]) throws -> (output: String, home: URL) {
        let root = FileManager.default.temporaryDirectory.appending(path: "code-\(UUID().uuidString)", directoryHint: .isDirectory)
        let home = root.appending(path: "home", directoryHint: .isDirectory), scripts = root.appending(path: "scripts", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: home.appending(path: "my project"), withIntermediateDirectories: true)
        try CodeCommand.writeScripts(to: scripts)
        for (name, text) in profile { try Data(text.utf8).write(to: home.appending(path: name)) }
        // What stands in for VS Code.
        let bin = home.appending(path: "bin", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: bin, withIntermediateDirectories: true)
        try Data("#!/bin/sh\necho \"REAL[$*]\"\n".utf8).write(to: bin.appending(path: "code"))
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: bin.appending(path: "code").path)
        let command = code.prepare(TerminalCommand(executable: URL(filePath: "/bin/zsh"),
                                                   environment: ["HOME": home.path, "PATH": "/usr/bin:/bin", "TERM": "xterm"], folder: home), scripts: scripts)
        let process = Process(), input = Pipe(), output = Pipe()
        process.executableURL = URL(filePath: "/usr/bin/script")
        process.arguments = ["-q", "/dev/null", "/bin/zsh", "-l", "-i"]
        process.environment = command.environment
        process.currentDirectoryURL = home
        (process.standardInput, process.standardOutput, process.standardError) = (input, output, output)
        try process.run()
        input.fileHandleForWriting.write(Data((["PATH=$HOME/bin:$PATH"] + lines + ["exit", ""]).joined(separator: "\n").utf8))
        let data = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        try? FileManager.default.removeItem(at: root)
        return (String(decoding: data, as: UTF8.self), home)
    }

    func sent(_ path: String) -> String { "\u{1b}]\(CodeCommand.messageNumber);secret;\(Data(path.utf8).base64EncodedString())\u{07}" }

    @Test func aFolderOpensInUnderlay() throws {
        let (output, home) = try zsh(["code .", "code 'my project'", "code"])
        // The temporary folder's path goes through a link.
        let path = "/private" + home.path
        #expect(output.contains(sent(path)) || output.contains(sent(home.path)))
        #expect(output.contains(sent(path + "/my project")) || output.contains(sent(home.path + "/my project")))
        #expect(output.contains(sent("")))
        #expect(!output.contains("REAL["))
    }

    @Test func everythingElseReachesVSCode() throws {
        let output = try zsh(["touch f.txt", "code --vscode .", "code --vscode", "code f.txt", "code -n .", "code . f.txt", "code missing",
                              "command code .", "code . | cat"]).output
        for arguments in [".", "", "f.txt", "-n .", ". f.txt", "missing"] { #expect(output.contains("REAL[\(arguments)]"), "\(arguments)") }
        #expect(!output.contains("\u{1b}]\(CodeCommand.messageNumber);"))
    }

    @Test func theUsersOwnFilesAreReadAsAlways() throws {
        let profile = [".zshenv": "echo ENV", ".zprofile": "echo PROFILE", ".zshrc": "echo RC; precmd() { : }", ".zlogin": "echo LOGIN"]
        let output = try zsh(["echo \"dir=[$ZDOTDIR] key=[$UNDERLAY_CODE_KEY]\"", "code ."], profile: profile).output
        for word in ["ENV", "PROFILE", "RC", "LOGIN"] { #expect(output.contains(word), "\(word)") }
        #expect(output.contains("dir=[] key=[]"))
        #expect(output.contains("\u{1b}]\(CodeCommand.messageNumber);secret;"))
    }

    @Test func filesInAnotherFolderAreFound() throws {
        let output = try zsh(["code ."], profile: [".zshenv": "mkdir -p ~/z; echo 'echo OTHER' > ~/z/.zshrc; export ZDOTDIR=~/z"]).output
        #expect(output.contains("OTHER"))
        #expect(output.contains("\u{1b}]\(CodeCommand.messageNumber);secret;"))
    }

    @Test func aFunctionOfTheUserWins() throws {
        let output = try zsh(["code ."], profile: [".zshrc": "code() { echo MINE }"]).output
        #expect(output.contains("MINE"))
        #expect(!output.contains("\u{1b}]\(CodeCommand.messageNumber);"))
    }
}
