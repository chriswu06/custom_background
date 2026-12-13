import Foundation
import Testing
@testable import UnderlayCore

@MainActor @Suite struct ClaudeCommandTests {
    @Test func aChatHasNoToolsAndNeverSkipsPermissions() throws {
        let arguments = ClaudeCommand.chat(model: nil, resuming: nil)
        let tools = try #require(arguments.firstIndex(of: "--tools"))
        #expect(arguments[tools + 1] == "")
        for flag in ["--strict-mcp-config", "--safe-mode", "--no-chrome", "--disable-slash-commands"] {
            #expect(arguments.contains(flag))
        }
        let prompts = try #require(arguments.firstIndex(of: "--permission-prompts"))
        #expect(arguments[prompts + 1] == "none")
        #expect(!arguments.contains { $0.contains("dangerously") || $0 == "--bare" || $0 == "--model" || $0 == "--resume" })
        #expect(ClaudeCommand.chat(model: .haiku, resuming: "s1").suffix(4) == ["--model", "haiku", "--resume", "s1"])
    }

    @Test func variablesOfAnotherSessionStayOut() {
        let command = ClaudeCommand(executable: URL(filePath: "/tools/claude"),
                                    base: ["CLAUDECODE": "1", "CLAUDE_CODE_ENTRYPOINT": "x", "ANTHROPIC_API_KEY": "k", "LANG": "de_DE.UTF-8"])
        #expect(!command.environment.keys.contains { $0.hasPrefix("CLAUDE") || $0.hasPrefix("ANTHROPIC") })
        #expect(command.environment["LANG"] == "de_DE.UTF-8")
        let path = command.environment["PATH"]?.split(separator: ":") ?? []
        #expect(path.first == "/tools" && path.contains("/opt/homebrew/bin") && path.contains("/usr/bin"))
    }

    @Test func memoryLastsAndCanBeNone() throws {
        let name = "ClaudeMemoryTests.\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let memory = ClaudeMemory(defaults)
        #expect(memory.lastChat == nil && memory.model == .standard && memory.folders.isEmpty)
        memory.lastChat = "s1"
        memory.model = .opus
        for index in 0..<10 { memory.remember(folder: URL(filePath: "/f\(index)", directoryHint: .isDirectory)) }
        memory.remember(folder: URL(filePath: "/f5"))
        let again = ClaudeMemory(defaults)
        #expect(again.lastChat == "s1" && again.model == .opus)
        #expect(again.folders.map(\.lastPathComponent) == ["f5", "f9", "f8", "f7", "f6", "f4", "f3", "f2"])
        defaults.set("--bad", forKey: "claude.lastChat")
        #expect(ClaudeMemory(defaults).lastChat == nil)
    }
}
