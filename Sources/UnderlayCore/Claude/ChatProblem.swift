import Foundation

/// Why there is no answer, in words for the user.
public enum ChatProblem: Equatable, Sendable {
    case notSignedIn
    /// What is used up, in Claude Code's words, and when it is there again.
    case usageLimit(String, resets: String?)
    case offline
    case busy
    case conversationGone
    /// Claude Code ended in the middle, with the last thing it said.
    case ended(String?)
    case outdated
    /// It came up with tools although they were turned off.
    case toolsOn
    case notStarted(String)
    case other(String)

    /// `error` is the one in the answer's last message.
    public init(result: ClaudeEvent.Result, error: String?, resets: Date?) {
        let text = result.text.trimmingPrefix("API Error: ").trimmingCharacters(in: .whitespacesAndNewlines)
        self = switch (error, result.status ?? 0) {
        case _ where result.startupFailure == "resume_target_not_found": .conversationGone
        case ("authentication_failed", _), (_, 401): .notSignedIn
        case _ where text.hasPrefix("You've hit") || resets != nil: Self.limit(text, resets: resets)
        case _ where result.apiError == "connection_failed": .offline
        case (_, 429), (_, 500...), ("overloaded", _), ("rate_limit", _): .busy
        default: .other(text)
        }
    }

    /// The process ended before its answer did.
    public init(exit code: Int32?, output: String) {
        let lines = output.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }
        let last = lines.last { !$0.isEmpty }
        self = output.contains("unknown option") ? .outdated : .ended(last)
    }

    /// "You've hit your session limit · resets 3:45pm"
    private static func limit(_ text: String, resets: Date?) -> Self {
        let parts = text.components(separatedBy: " · ")
        let written = parts.dropFirst().first { $0.hasPrefix("resets ") }?.dropFirst("resets ".count)
        let date = resets.map { $0.formatted(.dateTime.weekday().hour().minute()) }
        return .usageLimit(parts[0].isEmpty ? "The usage limit of your plan is reached" : parts[0], resets: written.map(String.init) ?? date)
    }

    public var title: String {
        switch self {
        case .notSignedIn: "Nobody is signed in to Claude Code"
        case .usageLimit: "Usage limit reached"
        case .offline: "No connection to Claude"
        case .busy: "Claude is busy"
        case .conversationGone: "This chat is gone"
        case .ended: "Claude Code ended unexpectedly"
        case .outdated: "Claude Code is too old"
        case .toolsOn: "The chat was ended"
        case .notStarted: "Claude Code didn't start"
        case .other: "Claude couldn't answer"
        }
    }

    public var advice: String {
        switch self {
        case .notSignedIn:
            "Open a session under Sessions, or a terminal, run claude and sign in there. Then try again."
        case .usageLimit(let what, let resets):
            what + "." + (resets.map { " It resets \($0)." } ?? "")
                + (what.contains("Opus") || what.contains("Sonnet") ? " Another model may still answer." : "")
        case .offline: "Check your internet connection, then try again."
        case .busy: "Its servers can't take the message right now. Try again in a moment."
        case .conversationGone: "Claude Code no longer has it on this Mac. Trying again starts a new chat."
        case .ended(let detail): detail.map { "It said: \($0)" } ?? "Your message is still here."
        case .outdated: "Run claude update in a terminal, then try again."
        case .toolsOn: "Claude Code started it with tools turned on, and Underlay's chat only allows it without them."
        case .notStarted(let reason): reason
        case .other(let text): text.isEmpty ? "It gave no reason." : text
        }
    }
}
