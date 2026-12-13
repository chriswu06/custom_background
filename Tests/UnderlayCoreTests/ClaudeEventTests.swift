import Foundation
import Testing
@testable import UnderlayCore

/// The lines are from Claude Code 2.1.345, shortened.
@Suite struct ClaudeEventTests {
    func event(_ line: String) -> ClaudeEvent? { ClaudeEvent(line: Data(line.utf8)) }

    @Test func theStartNamesTheSessionAndItsTools() {
        #expect(event(#"{"type":"system","subtype":"init","cwd":"/x","session_id":"s1","tools":[],"mcp_servers":[],"model":"m"}"#)
            == .started(session: "s1", tools: []))
        #expect(event(#"{"type":"system","subtype":"init","session_id":"s1","tools":["Bash","Read"]}"#)
            == .started(session: "s1", tools: ["Bash", "Read"]))
    }

    /// Not knowing is not the same as none.
    @Test func aStartWithoutAToolListIsNotTakenForNoTools() {
        #expect(event(#"{"type":"system","subtype":"init","session_id":"s1"}"#) == .started(session: "s1", tools: nil))
    }

    @Test func textArrivesInPieces() {
        #expect(event(#"{"type":"stream_event","event":{"type":"message_start","message":{"id":"msg_1","content":[]}},"session_id":"s1"}"#)
            == .messageStarted(id: "msg_1"))
        #expect(event(#"{"type":"stream_event","event":{"type":"content_block_delta","index":0,"delta":{"type":"text_delta","text":"Hi! 👋 "}}}"#)
            == .text("Hi! 👋 "))
        #expect(event(#"{"type":"stream_event","event":{"type":"content_block_delta","index":0,"delta":{"type":"thinking_delta","thinking":"hm"}}}"#) == nil)
    }

    @Test func aWholeMessageHasItsTextAndWhatItReplaces() {
        #expect(event(#"{"type":"assistant","message":{"id":"msg_1","content":[{"type":"thinking","thinking":"hm"},{"type":"text","text":"Hi"}]},"uuid":"u1","supersedes":["u0"]}"#)
            == .message(.init(id: "msg_1", uuid: "u1", text: "Hi", error: nil, replaces: ["u0"])))
    }

    @Test func resultsTellSuccessStopAndFailureApart() {
        #expect(event(#"{"type":"result","subtype":"success","is_error":false,"result":"Hi","session_id":"s1","terminal_reason":"completed","api_error_status":null}"#)
            == .result(.init(session: "s1", text: "Hi")))
        #expect(event(#"{"type":"result","subtype":"error_during_execution","is_error":true,"session_id":"s1","terminal_reason":"aborted_streaming","errors":["[ede_diagnostic] result_type=user"]}"#)
            == .result(.init(session: "s1", isError: true, wasInterrupted: true, text: "[ede_diagnostic] result_type=user")))
        #expect(event(#"{"type":"result","subtype":"error_during_execution","is_error":true,"session_id":"s1","errors":["No conversation found"],"startup_failure_reason":"resume_target_not_found"}"#)
            == .result(.init(session: "s1", isError: true, text: "No conversation found", startupFailure: "resume_target_not_found")))
    }

    @Test func retriesAndLimits() {
        #expect(event(#"{"type":"system","subtype":"api_retry","attempt":2,"max_retries":10,"retry_delay_ms":1104,"error_status":null,"error":"unknown"}"#)
            == .retrying(attempt: 2, of: 10, isOffline: true))
        #expect(event(#"{"type":"system","subtype":"api_retry","attempt":1,"max_retries":10,"error_status":529,"error":"overloaded"}"#)
            == .retrying(attempt: 1, of: 10, isOffline: false))
        #expect(event(#"{"type":"rate_limit_event","rate_limit_info":{"status":"rejected","resetsAt":1797139800}}"#)
            == .limitReached(resets: Date(timeIntervalSince1970: 1_797_139_800)))
        #expect(event(#"{"type":"rate_limit_event","rate_limit_info":{"status":"allowed","resetsAt":1797139800}}"#) == nil)
    }

    @Test func anythingElseIsSkipped() {
        for line in ["", "not json", "[1]", "{}", #"{"type":"new_thing"}"#, #"{"type":"system"}"#, #"{"type":"stream_event","event":7}"#,
                     #"{"type":"control_response","response":{"subtype":"success"}}"#] {
            #expect(event(line) == nil)
        }
    }

    @Test func requestsAreOneLineEach() throws {
        let request = ClaudeRequest.message("a \"b\"\nc")
        #expect(request.last == 10 && !request.dropLast().contains(10))
        let object = try #require(try JSONSerialization.jsonObject(with: request) as? [String: Any])
        #expect(object["type"] as? String == "user")
        let message = try #require(object["message"] as? [String: String])
        #expect(message == ["role": "user", "content": "a \"b\"\nc"])
        let stop = try #require(try JSONSerialization.jsonObject(with: ClaudeRequest.interrupt(id: "x")) as? [String: Any])
        #expect(stop["type"] as? String == "control_request" && stop["request_id"] as? String == "x")
        #expect(stop["request"] as? [String: String] == ["subtype": "interrupt"])
    }
}

@Suite struct ChatProblemTests {
    func problem(_ text: String, error: String? = nil, apiError: String? = nil, status: Int? = nil,
                 startupFailure: String? = nil, resets: Date? = nil) -> ChatProblem {
        ChatProblem(result: .init(session: "s", isError: true, text: text, status: status, apiError: apiError,
                                  startupFailure: startupFailure), error: error, resets: resets)
    }

    @Test func signedOut() {
        #expect(problem("Not logged in · Please run /login", error: "authentication_failed", apiError: "no_credential") == .notSignedIn)
        #expect(problem("Failed to authenticate. API Error: 401 x", error: "authentication_failed", status: 401) == .notSignedIn)
        #expect(ChatProblem.notSignedIn.advice.contains("claude"))
    }

    @Test func theUsageLimitNamesItsEnd() {
        let limit = problem("You've hit your session limit · resets 3:45pm", error: "rate_limit", status: 429)
        #expect(limit == .usageLimit("You've hit your session limit", resets: "3:45pm"))
        #expect(limit.advice == "You've hit your session limit. It resets 3:45pm.")
        let date = Date(timeIntervalSince1970: 1_797_139_800)
        guard case .usageLimit(_, let resets?) = problem("You've hit your weekly limit", error: "rate_limit", resets: date) else {
            Issue.record("not a limit"); return
        }
        #expect(!resets.isEmpty)
        #expect(problem("You've hit your Opus limit · resets Mon 12:00am", error: "rate_limit").advice.contains("Another model"))
    }

    @Test func offlineAndBusy() {
        #expect(problem("API Error: Connection refused — a firewall or proxy may be blocking it (ECONNREFUSED)",
                        error: "server_error", apiError: "connection_failed") == .offline)
        #expect(problem("API Error: 529 x", error: "server_error", status: 529) == .busy)
        #expect(problem("API Error: Request rejected (429) · x", error: "rate_limit", status: 429) == .busy)
    }

    @Test func aMissingConversation() {
        #expect(problem("No conversation found with session ID: x", startupFailure: "resume_target_not_found") == .conversationGone)
    }

    @Test func anythingElseIsShownInClaudesWords() {
        #expect(problem("API Error: Credit balance is too low", error: "billing_error") == .other("Credit balance is too low"))
        #expect(problem("") == .other(""))
        #expect(!ChatProblem.other("").advice.isEmpty)
    }

    @Test func anEndWithoutAnAnswer() {
        #expect(ChatProblem(exit: 1, output: "error: unknown option '--permission-prompts'\n") == .outdated)
        #expect(ChatProblem(exit: 1, output: "x\nboom\n\n") == .ended("boom"))
        #expect(ChatProblem(exit: nil, output: "") == .ended(nil))
    }
}
