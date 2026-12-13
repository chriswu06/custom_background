import Foundation

/// The models a chat can ask for, by the names Claude Code gives its latest ones.
public enum ChatModel: String, CaseIterable, Identifiable, Sendable {
    case standard = "default", opus, sonnet, haiku

    public var id: Self { self }
    public var title: String { rawValue.capitalized }
}

/// The user's own `claude` command and how it is called. Arguments are always a list, never a shell line.
public struct ClaudeCommand: Equatable, Sendable {
    /// Anthropic's page on installing it.
    public static let installPage = URL(string: "https://code.claude.com/docs/en/setup")!

    public let executable: URL
    public let environment: [String: String]

    public init(executable: URL, base: [String: String] = ProcessInfo.processInfo.environment) {
        self.executable = executable
        // Without variables such as `CLAUDE…`, which would tie it to the session Underlay was started from.
        var environment = TerminalEnvironment.make(base: base)
        // No shell has completed it, and sessions start the user's own tools.
        let folders = [executable.deletingLastPathComponent()] + ToolLocator.directories(path: nil)
        environment["PATH"] = (folders.map { $0.path(percentEncoded: false).trimmingSuffix("/") }
            + [environment["PATH"] ?? "/usr/bin:/bin"]).joined(separator: ":")
        self.environment = environment
    }

    /// Nil if it isn't installed.
    public static func find() -> ClaudeCommand? { ToolLocator.find("claude").map { ClaudeCommand(executable: $0) } }

    // MARK: Chat

    /// A chat without tools. The user's settings stay, because a company's sign-in can depend on them, but
    /// safe mode leaves out everything that changes or adds to Claude: hooks, plugins, skills, memory.
    public static func chat(model: ChatModel?, resuming session: String?) -> [String] {
        var arguments = ["-p", "--input-format", "stream-json", "--output-format", "stream-json",
                         "--include-partial-messages", "--verbose",
                         "--tools", "", "--strict-mcp-config", "--permission-prompts", "none", "--no-chrome",
                         "--disable-slash-commands", "--safe-mode", "--setting-sources", "user",
                         "--system-prompt", chatPrompt]
        if let model { arguments += ["--model", model.rawValue] }
        if let session { arguments += ["--resume", session] }
        return arguments
    }

    /// Instead of the one for coding, which is about tools this chat doesn't have.
    private static let chatPrompt = """
        You are Claude, talking with the user in a small chat window on their Mac. You have no tools here: you can't \
        see files, run anything or look things up. Say so if a request needs that. Answer directly. Use simple \
        Markdown where it helps: headings, lists, bold, code blocks. No tables, images or HTML.
        """

    // MARK: Sessions

    public static let list = ["agents", "--json", "--all"]
    public static func stop(_ id: String) -> [String] { ["stop", id] }
    public static func attach(_ id: String) -> [String] { ["attach", id] }
    public static func resume(_ session: String) -> [String] { ["--resume", session] }
    /// The ID is chosen here, so that the session can be recognized in the list.
    public static func new(_ session: String) -> [String] { ["--session-id", session] }
}

private extension String {
    func trimmingSuffix(_ suffix: String) -> String { count > 1 && hasSuffix(suffix) ? String(dropLast(suffix.count)) : self }
}
