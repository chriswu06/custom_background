import Foundation

/// What `claude --output-format stream-json` reports, one JSON object per line. Only what the chat needs;
/// new kinds and fields appear between versions, so everything unknown is skipped.
public enum ClaudeEvent: Equatable, Sendable {
    /// Comes with the first message. `tools` is nil if it wasn't said.
    case started(session: String, tools: [String]?)
    case messageStarted(id: String)
    /// The next piece of the message that started last.
    case text(String)
    /// A message, or one block of it, once it is complete.
    case message(Message)
    case retrying(attempt: Int, of: Int, isOffline: Bool)
    case limitReached(resets: Date?)
    /// The end of an answer.
    case result(Result)

    public struct Message: Equatable, Sendable {
        public var id: String
        public var uuid: String
        public var text: String
        /// Claude Code writes its errors as messages with one of these.
        public var error: String?
        /// The `uuid` of earlier messages that this one stands in for.
        public var replaces: [String]
    }

    public struct Result: Equatable, Sendable {
        public var session: String
        public var isError = false
        public var wasInterrupted = false
        public var text: String
        /// The HTTP status of the request that failed.
        public var status: Int?
        public var apiError: String?
        public var startupFailure: String?
    }

    public init?(line: Data) {
        guard let object = try? JSONSerialization.jsonObject(with: line) as? [String: Any],
              let type = object["type"] as? String else { return nil }
        let event: Self? = switch type {
        case "system": Self.system(object)
        case "stream_event": (object["event"] as? [String: Any]).flatMap(Self.stream)
        case "assistant": Self.message(object)
        case "rate_limit_event": (object["rate_limit_info"] as? [String: Any]).flatMap(Self.limit)
        case "result": Self.result(object)
        default: nil
        }
        guard let event else { return nil }
        self = event
    }

    private static func system(_ object: [String: Any]) -> Self? {
        switch object["subtype"] as? String {
        case "init":
            return .started(session: object["session_id"] as? String ?? "", tools: object["tools"] as? [String])
        case "api_retry":
            // Without a status there was no answer at all.
            return .retrying(attempt: object["attempt"] as? Int ?? 1, of: object["max_retries"] as? Int ?? 1,
                             isOffline: object["error_status"] as? Int == nil)
        default: return nil
        }
    }

    private static func stream(_ event: [String: Any]) -> Self? {
        switch event["type"] as? String {
        case "message_start":
            return ((event["message"] as? [String: Any])?["id"] as? String).map { .messageStarted(id: $0) }
        case "content_block_delta":
            guard let delta = event["delta"] as? [String: Any], delta["type"] as? String == "text_delta" else { return nil }
            return (delta["text"] as? String).map { .text($0) }
        default: return nil
        }
    }

    private static func message(_ object: [String: Any]) -> Self? {
        guard let message = object["message"] as? [String: Any] else { return nil }
        let blocks = message["content"] as? [[String: Any]] ?? []
        let text = blocks.filter { $0["type"] as? String == "text" }.compactMap { $0["text"] as? String }.joined()
        return .message(Message(id: message["id"] as? String ?? "", uuid: object["uuid"] as? String ?? "", text: text,
                                error: object["error"] as? String, replaces: object["supersedes"] as? [String] ?? []))
    }

    private static func limit(_ info: [String: Any]) -> Self? {
        guard info["status"] as? String == "rejected" else { return nil }
        return .limitReached(resets: (info["resetsAt"] as? Double).map { Date(timeIntervalSince1970: $0) })
    }

    private static func result(_ object: [String: Any]) -> Self {
        let errors = (object["errors"] as? [String] ?? []).joined(separator: "\n")
        return .result(Result(session: object["session_id"] as? String ?? "", isError: object["is_error"] as? Bool ?? false,
                              wasInterrupted: (object["terminal_reason"] as? String)?.hasPrefix("aborted") ?? false,
                              text: object["result"] as? String ?? errors, status: object["api_error_status"] as? Int,
                              apiError: object["api_error"] as? String,
                              startupFailure: object["startup_failure_reason"] as? String))
    }
}

/// What the chat writes to `claude --input-format stream-json`.
public enum ClaudeRequest {
    public static func message(_ text: String) -> Data {
        line(["type": "user", "message": ["role": "user", "content": text], "parent_tool_use_id": NSNull()])
    }

    /// Ends the answer that is being written, not the chat.
    public static func interrupt(id: String) -> Data {
        line(["type": "control_request", "request_id": id, "request": ["subtype": "interrupt"]])
    }

    private static func line(_ object: [String: Any]) -> Data {
        // Only strings in fixed places, which always have a JSON form.
        ((try? JSONSerialization.data(withJSONObject: object)) ?? Data()) + [10]
    }
}
