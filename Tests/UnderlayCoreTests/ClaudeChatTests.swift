import Foundation
import Testing
@testable import UnderlayCore

final class FakeConnection: ChatConnection, @unchecked Sendable {
    let output: AsyncStream<ChatOutput>
    private let continuation: AsyncStream<ChatOutput>.Continuation
    private(set) var sent: [[String: Any]] = []
    private(set) var isEnded = false

    init() { (output, continuation) = AsyncStream.makeStream() }

    func send(_ line: Data) { sent.append((try? JSONSerialization.jsonObject(with: line)) as? [String: Any] ?? [:]) }
    func end() { isEnded = true }
    func endNow() { isEnded = true }

    var texts: [String] { sent.compactMap { ($0["message"] as? [String: String])?["content"] } }
    var interrupts: Int { sent.count { $0["type"] as? String == "control_request" } }

    func say(_ lines: String...) { lines.forEach { continuation.yield(.line(Data($0.utf8))) } }
    func exit(_ code: Int32?, _ errors: String = "") {
        continuation.yield(.ended(code, errors))
        continuation.finish()
    }

    func start(tools: String = "[]", session: String = "s1") {
        say(#"{"type":"system","subtype":"init","session_id":"\#(session)","tools":\#(tools)}"#)
    }
    func begin(_ id: String = "m1") { say(#"{"type":"stream_event","event":{"type":"message_start","message":{"id":"\#(id)"}}}"#) }
    func write(_ text: String) {
        say(#"{"type":"stream_event","event":{"type":"content_block_delta","delta":{"type":"text_delta","text":"\#(text)"}}}"#)
    }
    func finish(session: String = "s1", result: String = "") {
        say(#"{"type":"result","is_error":false,"result":"\#(result)","session_id":"\#(session)","terminal_reason":"completed"}"#)
    }
    func fail(_ text: String, error: String) {
        say(#"{"type":"assistant","message":{"id":"e1","content":[{"type":"text","text":"\#(text)"}]},"uuid":"u9","error":"\#(error)"}"#,
            #"{"type":"result","is_error":true,"result":"\#(text)","session_id":"s1"}"#)
    }
}

@MainActor @Suite struct ClaudeChatTests {
    @MainActor final class Lab {
        let memory = ClaudeMemory(nil)
        var connections: [FakeConnection] = []
        var launches: [(ChatModel?, String?)] = []
        var refusal: (any Error)?
        private(set) var chat: ClaudeChat!
        var last: FakeConnection { connections.last! }

        init(idleLimit: Duration = .seconds(60), stopGrace: Duration = .seconds(60)) {
            chat = ClaudeChat(memory: memory, idleLimit: idleLimit, stopGrace: stopGrace) { [unowned self] model, session in
                if let refusal { throw refusal }
                launches.append((model, session))
                connections.append(FakeConnection())
                return last
            }
        }

        func send(_ text: String) {
            chat.draft = text
            chat.send()
        }

        func until(_ what: String = "", _ condition: () -> Bool) async {
            for _ in 0..<400 where !condition() { try? await Task.sleep(for: .milliseconds(5)) }
            #expect(condition(), "\(what) \(chat.messages) \(chat.activity) \(String(describing: chat.problem))")
        }

        func answered(_ question: String, _ answer: String) async {
            send(question)
            last.start(); last.begin("m\(connections.count)-\(last.texts.count)"); last.write(answer); last.finish()
            await until { self.chat.activity == .idle }
        }
    }

    func shown(_ chat: ClaudeChat) -> [String] { chat.messages.map { ($0.isFromUser ? "U:" : "C:") + $0.text } }

    @Test func nothingRunsBeforeTheFirstMessage() {
        let lab = Lab()
        lab.chat.draft = "  \n"
        lab.chat.send()
        #expect(lab.connections.isEmpty && lab.chat.messages.isEmpty)
    }

    @Test func anAnswerStreamsIn() async {
        let lab = Lab()
        lab.send(" Hi\n")
        #expect(lab.chat.draft.isEmpty && lab.chat.activity == .waiting && shown(lab.chat) == ["U:Hi"])
        #expect(lab.last.texts == ["Hi"])
        lab.last.start(); lab.last.begin(); lab.last.write("Hel")
        await lab.until { lab.chat.activity == .answering && self.shown(lab.chat) == ["U:Hi", "C:Hel"] }
        #expect(lab.memory.lastChat == nil)
        lab.last.write("lo"); lab.last.finish()
        await lab.until { lab.chat.activity == .idle }
        #expect(shown(lab.chat) == ["U:Hi", "C:Hello"])
        #expect(lab.memory.lastChat == "s1")
        // The same process answers the next one.
        await lab.answered("More", "Sure")
        #expect(lab.connections.count == 1 && shown(lab.chat).last == "C:Sure")
    }

    @Test func aMessageWaitsWhileAnotherIsAnswered() async {
        let lab = Lab()
        lab.send("One")
        lab.send("Two")
        #expect(lab.chat.draft == "Two" && lab.last.texts == ["One"])
    }

    /// Claude Code repeats each message in full after streaming it.
    @Test func theWholeMessageIsNotShownTwice() async {
        let lab = Lab()
        lab.send("Hi")
        lab.last.start(); lab.last.begin("m1"); lab.last.write("Hello")
        lab.last.say(#"{"type":"assistant","message":{"id":"m1","content":[{"type":"text","text":"Hello"}]},"uuid":"u1"}"#)
        lab.last.finish()
        await lab.until { lab.chat.activity == .idle }
        #expect(shown(lab.chat) == ["U:Hi", "C:Hello"])
    }

    @Test func aReplacedMessageDisappears() async {
        let lab = Lab()
        lab.send("Hi")
        lab.last.start(); lab.last.begin("m1"); lab.last.write("Half")
        lab.last.say(#"{"type":"assistant","message":{"id":"m1","content":[{"type":"text","text":"Half"}]},"uuid":"u1"}"#)
        lab.last.begin("m2"); lab.last.write("Whole")
        lab.last.say(#"{"type":"assistant","message":{"id":"m2","content":[{"type":"text","text":"Whole"}]},"uuid":"u2","supersedes":["u1"]}"#)
        lab.last.finish()
        await lab.until { lab.chat.activity == .idle }
        #expect(shown(lab.chat) == ["U:Hi", "C:Whole"])
    }

    @Test func stoppingKeepsWhatIsThereAndTheProcess() async {
        let lab = Lab()
        lab.send("Count")
        lab.last.start(); lab.last.begin(); lab.last.write("1 2")
        await lab.until { lab.chat.activity == .answering }
        lab.chat.stop()
        lab.chat.stop()
        #expect(lab.last.interrupts == 1)
        lab.last.write(" 3")
        lab.last.say(#"{"type":"result","is_error":true,"session_id":"s1","terminal_reason":"aborted_streaming","errors":["x"]}"#)
        await lab.until { lab.chat.activity == .idle }
        #expect(shown(lab.chat) == ["U:Count", "C:1 2"] && lab.chat.messages.last?.isStopped == true)
        #expect(lab.chat.problem == nil && !lab.last.isEnded && lab.memory.lastChat == "s1")
    }

    @Test func stoppingWorksWithoutAReply() async {
        let lab = Lab(stopGrace: .milliseconds(30))
        lab.send("Count")
        lab.chat.stop()
        await lab.until { lab.chat.activity == .idle }
        #expect(lab.last.isEnded && lab.chat.problem == nil && lab.chat.messages.last?.isStopped == true)
        // A stopped message is done with: it isn't sent again.
        lab.send("Next")
        #expect(lab.connections.count == 2 && lab.last.texts == ["Next"])
    }

    @Test func aFailureKeepsTheMessageForAnotherTry() async {
        let lab = Lab()
        lab.send("Hi")
        lab.last.start(); lab.last.fail("Not logged in · Please run /login", error: "authentication_failed")
        await lab.until { lab.chat.problem == .notSignedIn }
        #expect(shown(lab.chat) == ["U:Hi"] && lab.chat.activity == .idle)
        #expect(lab.last.isEnded && lab.memory.lastChat == nil)
        lab.chat.retry()
        #expect(lab.chat.problem == nil && lab.connections.count == 2 && lab.last.texts == ["Hi"])
        // Nothing was answered yet, so there is nothing to resume.
        #expect(lab.launches.last?.1 == nil)
    }

    @Test func aNewMessageTakesTheUnansweredOneAlong() async {
        let lab = Lab()
        lab.send("One")
        lab.last.fail("API Error: x", error: "server_error")
        await lab.until { lab.chat.problem != nil }
        lab.send("Two")
        #expect(lab.last.texts == ["One\n\nTwo"] && shown(lab.chat) == ["U:One", "U:Two"])
    }

    @Test func aProcessThatEndsInTheMiddleIsAProblem() async {
        let lab = Lab()
        await lab.answered("A", "B")
        lab.send("C")
        lab.last.begin("m9"); lab.last.write("Half")
        lab.last.exit(nil, "boom")
        await lab.until { lab.chat.problem == .ended("boom") }
        #expect(shown(lab.chat) == ["U:A", "C:B", "U:C", "C:Half"] && lab.chat.messages.last?.isUnfinished == true)
        lab.chat.retry()
        #expect(shown(lab.chat) == ["U:A", "C:B", "U:C"])
        #expect(lab.last.texts == ["C"] && lab.launches.last?.1 == "s1")
    }

    @Test func aProcessThatEndsWhileIdleIsStartedAgain() async {
        let lab = Lab()
        await lab.answered("A", "B")
        let first = lab.last
        first.exit(0)
        try? await Task.sleep(for: .milliseconds(30))
        #expect(lab.chat.problem == nil)
        lab.send("C")
        #expect(lab.connections.count == 2 && lab.launches.last?.1 == "s1")
    }

    @Test func itEndsAfterAWhileWithoutUse() async {
        let lab = Lab(idleLimit: .milliseconds(40))
        await lab.answered("A", "B")
        await lab.until { lab.last.isEnded }
        lab.send("C")
        #expect(lab.connections.count == 2 && lab.launches.last?.1 == "s1")
    }

    @Test func toolsEndTheChat() async {
        for tools in [#"["Bash"]"#, "null"] {
            let lab = Lab()
            lab.send("Hi")
            lab.last.start(tools: tools)
            await lab.until { lab.chat.problem == .toolsOn }
            #expect(lab.last.isEnded)
        }
    }

    @Test func retriesAreShown() async {
        let lab = Lab()
        lab.send("Hi")
        lab.last.say(#"{"type":"system","subtype":"api_retry","attempt":3,"max_retries":10,"error_status":null,"error":"unknown"}"#)
        await lab.until { lab.chat.activity == .retrying(attempt: 3, of: 10, isOffline: true) }
        lab.last.begin(); lab.last.write("Hi")
        await lab.until { lab.chat.activity == .answering }
    }

    @Test func theLimitsEndComesAlong() async {
        let lab = Lab()
        lab.send("Hi")
        lab.last.say(#"{"type":"rate_limit_event","rate_limit_info":{"status":"rejected","resetsAt":1797139800}}"#)
        lab.last.fail("You've hit your session limit · resets 3:45pm", error: "rate_limit")
        await lab.until { lab.chat.problem == .usageLimit("You've hit your session limit", resets: "3:45pm") }
    }

    @Test func theModelChangesWithTheNextMessage() async {
        let lab = Lab()
        await lab.answered("A", "B")
        #expect(lab.launches.last?.0 == nil)
        lab.chat.model = .haiku
        #expect(lab.memory.model == .haiku && lab.connections.count == 1)
        let first = lab.last
        await lab.answered("C", "D")
        #expect(first.isEnded && lab.launches.last?.0 == .haiku && lab.launches.last?.1 == "s1")
        // A resumed chat stays on its model unless another is named.
        lab.chat.model = .standard
        lab.send("E")
        #expect(lab.launches.last?.0 == .standard)
    }

    @Test func aNewChatStartsFreshAndGivesBackWhatWasNotAnswered() async {
        let lab = Lab()
        await lab.answered("A", "B")
        let first = lab.last
        lab.send("C")
        first.fail("API Error: x", error: "server_error")
        await lab.until { lab.chat.problem != nil }
        lab.chat.newChat()
        #expect(lab.chat.messages.isEmpty && lab.chat.problem == nil && lab.chat.draft == "C")
        lab.chat.send()
        #expect(lab.launches.last?.1 == nil)
    }

    @Test func theOldChatCanNotWriteIntoANewOne() async {
        let lab = Lab()
        lab.send("A")
        let first = lab.last
        lab.chat.newChat()
        #expect(first.isEnded && lab.chat.activity == .idle)
        first.begin(); first.write("late")
        try? await Task.sleep(for: .milliseconds(30))
        #expect(lab.chat.messages.isEmpty)
    }

    @Test func theLastChatGoesOnIfAsked() async {
        let lab = Lab()
        #expect(!lab.chat.canContinueLast)
        lab.memory.lastChat = "old"
        #expect(lab.chat.canContinueLast)
        lab.chat.continueLast()
        #expect(lab.chat.isContinued && !lab.chat.canContinueLast)
        lab.send("Hi")
        #expect(lab.launches.last?.1 == "old")
        lab.last.say(#"{"type":"result","is_error":true,"errors":["No conversation found"],"session_id":"old","startup_failure_reason":"resume_target_not_found"}"#)
        await lab.until { lab.chat.problem == .conversationGone }
        #expect(lab.memory.lastChat == nil && !lab.chat.isContinued)
        lab.chat.retry()
        #expect(lab.launches.last?.1 == nil && lab.last.texts == ["Hi"])
    }

    @Test func aFailedStartIsAProblem() {
        let lab = Lab()
        lab.refusal = CocoaError(.fileNoSuchFile)
        lab.send("Hi")
        guard case .notStarted = lab.chat.problem else { Issue.record("no problem"); return }
        #expect(lab.chat.activity == .idle && shown(lab.chat) == ["U:Hi"])
    }

    @Test func aResultWithoutASessionChangesNothingKept() async {
        let lab = Lab()
        await lab.answered("A", "B")
        lab.send("C")
        lab.last.begin("m9"); lab.last.write("D"); lab.last.finish(session: "")
        await lab.until { lab.chat.activity == .idle }
        #expect(lab.memory.lastChat == "s1")
    }

    @Test func aResultWithoutStreamedTextIsShown() async {
        let lab = Lab()
        lab.send("Hi")
        lab.last.start(); lab.last.finish(result: "Hello")
        await lab.until { lab.chat.activity == .idle }
        #expect(shown(lab.chat) == ["U:Hi", "C:Hello"])
    }
}
