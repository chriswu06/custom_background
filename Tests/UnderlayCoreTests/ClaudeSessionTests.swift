import Foundation
import Testing
@testable import UnderlayCore

@Suite struct ClaudeSessionTests {
    func list(_ json: String) throws -> [ClaudeSession] { try ClaudeSession.list(from: Data(json.utf8)) }

    @Test func waitingOnesComeFirstThenTheNewest() throws {
        let sessions = try list("""
            [{"pid":1,"cwd":"/w/a","kind":"interactive","startedAt":1000,"sessionId":"s1","name":"a-1","status":"idle"},
             {"pid":2,"cwd":"/w/a","kind":"interactive","startedAt":2000,"sessionId":"s2","name":"a-2","status":"busy"},
             {"pid":3,"cwd":"/w/a","kind":"interactive","startedAt":3000,"sessionId":"s3","name":"a-3","status":"busy"},
             {"id":"d1","cwd":"/w/b","kind":"background","startedAt":500,"sessionId":"s4","name":"b","state":"done"},
             {"id":"d2","cwd":"/w/b","kind":"background","startedAt":100,"sessionId":"s5","name":"c","state":"blocked"},
             {"pid":6,"cwd":"/w/a","kind":"interactive","startedAt":50,"sessionId":"s6","name":"d","status":"waiting","waitingFor":"permission prompt"}]
            """)
        #expect(sessions.map(\.name) == ["c", "d", "a-3", "a-2", "a-1", "b"])
        #expect(sessions.map(\.state) == [.waiting, .waiting, .working, .working, .idle, .finished])
        #expect(sessions[2].startedAt == Date(timeIntervalSince1970: 3))
        #expect(sessions[0].folder?.path == "/w/b")
    }

    @Test func missingAndUnknownFieldsNeverLoseTheList() throws {
        let sessions = try list("""
            [{}, 7, {"pid":9}, {"sessionId":"s1","cwd":"/w/notes","kind":"new kind","state":"new state","status":4,"startedAt":"soon"},
             {"id":"--bad","sessionId":"a b"}, {"id":"d1","kind":"background","name":"a\\nb"}, {"id":"d1","kind":"background"}]
            """)
        #expect(sessions.map(\.name) == ["Session", "a b", "notes"])
        #expect(sessions.map(\.state) == [.idle, .finished, .finished])
        #expect(try list("[]").isEmpty)
        #expect(throws: (any Error).self) { try list("{}") }
        #expect(throws: (any Error).self) { try list("") }
    }

    @Test func knowsItsProcess() throws {
        let sessions = try list(#"[{"sessionId":"s1","pid":41,"kind":"interactive"},{"sessionId":"s2","kind":"background","state":"done"}]"#)
        #expect(Set(sessions.map(\.processID)) == [41, nil])
    }

    @Test func eachKindOpensInItsOwnWay() throws {
        func one(_ fields: String) throws -> ClaudeSession { try #require(try list("[{\"sessionId\":\"s1\",\(fields)}]").first) }
        let blocked = try one(#""id":"d1","kind":"background","state":"blocked""#)
        #expect(blocked.opening == .attach("d1") && blocked.canStop)
        // Finished, and its process still there.
        let resting = try one(#""id":"d1","kind":"background","state":"done","status":"idle","pid":5"#)
        #expect(resting.opening == .attach("d1") && resting.canStop)
        let done = try one(#""id":"d1","kind":"background","state":"done""#)
        #expect(done.opening == .resume("s1") && !done.canStop)
        let other = try one(#""kind":"interactive","pid":5,"status":"busy""#)
        #expect(other.opening == .elsewhere && !other.canStop)
    }

    @MainActor @Test func theListHidesTheChatAndKeepsTheOldOneOnAProblem() async {
        let answer = Answer(.success(Data("""
            [{"sessionId":"s1","pid":1,"cwd":"/private/tmp","kind":"interactive","name":"chat"},
             {"sessionId":"s2","pid":2,"cwd":"/w","kind":"interactive","name":"mine"}]
            """.utf8)))
        let list = ClaudeSessionList(hiding: URL(filePath: "/tmp")) { _ in try await answer.value.get() }
        #expect(list.sessions == nil)
        await list.refresh()
        #expect(list.sessions?.map(\.name) == ["mine"] && list.problem == nil)
        await answer.set(.failure(ToolRun.Failure(errorDescription: "Nope.")))
        await list.refresh()
        #expect(list.sessions?.count == 1 && list.problem == "The sessions couldn't be listed. Nope.")
    }

    actor Answer {
        var value: Result<Data, any Error>
        init(_ value: Result<Data, any Error>) { self.value = value }
        func set(_ value: Result<Data, any Error>) { self.value = value }
    }
}

/// With a real process and the made-up command of demo mode.
@MainActor @Suite(.timeLimit(.minutes(1))) struct DemoClaudeTests {
    let folder: URL
    let command: ClaudeCommand
    let memory = ClaudeMemory(nil)

    init() throws {
        folder = FileManager.default.temporaryDirectory.appending(path: "DemoClaudeTests.\(UUID())", directoryHint: .isDirectory)
        command = try DemoClaude.install(in: folder)
    }

    func chat() -> ClaudeChat {
        ClaudeChat(memory: memory) { [command, folder] model, session in
            try ChatProcess(executable: command.executable, arguments: ClaudeCommand.chat(model: model, resuming: session),
                            environment: command.environment, folder: folder)
        }
    }

    func ask(_ chat: ClaudeChat, _ text: String) async {
        chat.draft = text
        chat.send()
        await until { chat.activity == .idle }
    }

    func until(_ condition: () -> Bool) async {
        for _ in 0..<3000 where !condition() { try? await Task.sleep(for: .milliseconds(10)) }
        #expect(condition())
    }

    @Test func aWholeChat() async {
        let chat = chat()
        await ask(chat, "Hello")
        #expect(chat.problem == nil && chat.messages.last?.text.hasPrefix("## A made-up answer") == true)
        let blocks = MarkdownBlock.parse(chat.messages.last?.text ?? "")
        #expect(blocks.contains(
            .code(language: "swift", "let greeting = \"Hello\"\nfor name in [\"Ada\", \"Grace\"] {\n    print(\"\\(greeting), \\(name)!\")\n}")))
        await ask(chat, "Again")
        #expect(chat.messages.count == 4)
        chat.draft = "demo-long"
        chat.send()
        await until { chat.activity == .answering }
        chat.stop()
        await until { chat.activity == .idle }
        #expect(chat.messages.last?.isStopped == true && chat.problem == nil)
        chat.shutDown()
        try? FileManager.default.removeItem(at: folder)
    }

    @Test func itsProblems() async {
        let chat = chat()
        for (word, problem) in [("demo-signed-out", ChatProblem.notSignedIn), ("demo-offline", .offline), ("demo-tools", .toolsOn),
                                ("demo-crash", .ended("made-up crash")),
                                ("demo-limit", .usageLimit("You've hit your session limit", resets: "3:45pm"))] {
            await ask(chat, word)
            #expect(chat.problem == problem)
            chat.newChat()
            #expect(chat.draft == word)
        }
        memory.lastChat = "gone"
        chat.draft = ""
        chat.continueLast()
        await ask(chat, "Hi")
        #expect(chat.problem == .conversationGone)
        chat.retry()
        await until { chat.activity == .idle }
        #expect(chat.problem == nil)
        chat.shutDown()
        try? FileManager.default.removeItem(at: folder)
    }

    @Test func itsSessions() async throws {
        let list = ClaudeSessionList(hiding: folder.appending(path: "Chat")) { [command, folder] arguments in
            try await ToolRun.output(of: command.executable, arguments, environment: command.environment, folder: folder)
        }
        await list.refresh()
        #expect(list.problem == nil)
        #expect(list.sessions?.map(\.state) == [.waiting, .working, .idle, .finished])
        await list.stop(try #require(list.sessions?.first))
        #expect(list.problem == nil && list.sessions?.map(\.state) == [.working, .idle, .finished, .finished])
        try? FileManager.default.removeItem(at: folder)
    }

    @Test func aCommandThatFailsOrHangs() async {
        let run = { (arguments: [String], limit: Duration) in
            try await ToolRun.output(of: URL(filePath: "/bin/sh"), arguments, environment: [:], folder: URL(filePath: "/"), limit: limit)
        }
        await #expect(throws: ToolRun.Failure(errorDescription: "bad")) { try await run(["-c", "echo bad >&2; exit 3"], .seconds(10)) }
        let began = ContinuousClock.now
        await #expect(throws: ToolRun.Failure.self) { try await run(["-c", "exec sleep 30"], .milliseconds(100)) }
        #expect(began.duration(to: .now) < .seconds(10))
        await #expect(throws: (any Error).self) {
            try await ToolRun.output(of: URL(filePath: "/nothing/here"), [], environment: [:], folder: URL(filePath: "/"))
        }
        try? FileManager.default.removeItem(at: folder)
    }

    @Test func aProcessEndsWhenAskedTo() async throws {
        let stubborn = try ChatProcess(executable: URL(filePath: "/bin/sh"), arguments: ["-c", "trap '' TERM; while :; do sleep 0.1; done"],
                                       environment: [:], folder: URL(filePath: "/"))
        stubborn.end()
        var ended: ChatOutput?
        for await output in stubborn.output { ended = output }
        #expect(ended == .ended(nil, ""))
        // Writing to it now does no harm.
        stubborn.send(Data("x\n".utf8))
        try? FileManager.default.removeItem(at: folder)
    }
}

@Suite struct SessionTabTitleTests {
    @Test func onlyWhatTheSessionIsAbout() {
        #expect(sessionTabTitle("✳ Fix the import") == "Fix the import")
        #expect(sessionTabTitle("⠂ Fix the import") == "Fix the import")
        #expect(sessionTabTitle("✳ Claude Code") == nil)
        #expect(sessionTabTitle(nil) == nil && sessionTabTitle("✳") == nil)
    }
}
