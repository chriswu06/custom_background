import Foundation

/// One chat with Claude at a time, through one `claude` process that starts with the first message.
/// Claude Code keeps the conversation; here is only what is on screen.
@MainActor @Observable
public final class ClaudeChat {
    public struct Message: Identifiable, Equatable, Sendable {
        public let id: Int
        public let isFromUser: Bool
        public fileprivate(set) var text: String
        /// The user ended the answer.
        public fileprivate(set) var isStopped = false
        /// A problem ended the answer. It is replaced by the next try.
        public fileprivate(set) var isUnfinished = false
    }

    public enum Activity: Equatable, Sendable {
        case idle
        /// Sent, and nothing has come back yet.
        case waiting
        case retrying(attempt: Int, of: Int, isOffline: Bool)
        case answering
    }

    /// Starts `claude`: the model to name, if any, and the session to resume.
    public typealias Launch = @MainActor (ChatModel?, String?) throws -> any ChatConnection

    public private(set) var messages: [Message] = []
    public private(set) var activity = Activity.idle
    public private(set) var problem: ChatProblem?
    /// What is being typed. It stays until it is sent.
    public var draft = ""
    /// Applies from the next message on.
    public var model: ChatModel { didSet { memory.model = model } }
    /// The chat goes on from one that isn't on screen.
    public private(set) var isContinued = false
    public private(set) var isStopping = false

    @ObservationIgnored private let memory: ClaudeMemory
    @ObservationIgnored private let launch: Launch
    @ObservationIgnored private let idleLimit: Duration
    @ObservationIgnored private let stopGrace: Duration

    @ObservationIgnored private var connection: (any ChatConnection)?
    @ObservationIgnored private var reader: Task<Void, Never>?
    @ObservationIgnored private var timer: Task<Void, Never>?
    /// Known once something was answered. Before that Claude Code may not have kept anything.
    @ObservationIgnored private var session: String?
    @ObservationIgnored private var launchedModel: ChatModel?
    /// The answer being written. It can consist of several messages of Claude's.
    @ObservationIgnored private var parts: [Part] = []
    @ObservationIgnored private var failure: String?
    @ObservationIgnored private var limitEnds: Date?
    @ObservationIgnored private var nextID = 0

    private struct Part {
        let id: String
        var text = ""
        var uuids: Set<String> = []
    }

    public init(memory: ClaudeMemory, idleLimit: Duration = .seconds(600), stopGrace: Duration = .seconds(4),
                launch: @escaping Launch) {
        self.memory = memory
        self.idleLimit = idleLimit
        self.stopGrace = stopGrace
        self.launch = launch
        model = memory.model
    }

    // MARK: What the user does

    public var canSend: Bool { activity == .idle && !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    public func send() {
        guard canSend else { return }
        messages.removeAll(where: \.isUnfinished)
        add(draft.trimmingCharacters(in: .whitespacesAndNewlines), isFromUser: true)
        draft = ""
        deliver()
    }

    /// Sends again what has no answer.
    public func retry() {
        guard activity == .idle, problem != nil else { return }
        messages.removeAll(where: \.isUnfinished)
        deliver()
    }

    /// Ends the answer, and keeps what is there of it.
    public func stop() {
        guard activity != .idle, !isStopping else { return }
        isStopping = true
        connection?.send(ClaudeRequest.interrupt(id: UUID().uuidString))
        after(stopGrace) { $0.disconnect(); $0.finishStopped() }
    }

    public func newChat() {
        disconnect()
        // What was never answered would be gone.
        if problem != nil, draft.isEmpty { draft = unanswered }
        reset()
        session = nil
        isContinued = false
    }

    /// Whether an earlier chat can be picked up instead of starting a new one.
    public var canContinueLast: Bool { messages.isEmpty && !isContinued && memory.lastChat != nil }

    public func continueLast() {
        guard canContinueLast else { return }
        session = memory.lastChat
        isContinued = true
    }

    /// Ends the process for good, for when the panel does.
    public func shutDown() {
        connection?.endNow()
        disconnect()
    }

    // MARK: Sending

    private var unanswered: String {
        let last = messages.lastIndex { !$0.isFromUser && !$0.isUnfinished }
        return messages[(last.map { $0 + 1 } ?? 0)...].filter(\.isFromUser).map(\.text).joined(separator: "\n\n")
    }

    private func deliver() {
        problem = nil
        failure = nil
        limitEnds = nil
        parts = []
        timer?.cancel()
        do {
            let connection = try readyConnection()
            connection.send(ClaudeRequest.message(unanswered))
            activity = .waiting
        } catch {
            problem = .notStarted(error.localizedDescription)
        }
    }

    private func readyConnection() throws -> any ChatConnection {
        if let connection, launchedModel == model { return connection }
        disconnect()
        // Unnamed, Claude Code takes the model in the user's settings, or the one a resumed chat had.
        let isNamed = model != .standard || (launchedModel ?? .standard) != .standard
        let new = try launch(isNamed ? model : nil, session)
        launchedModel = model
        connection = new
        reader = Task { [weak self] in
            for await output in new.output {
                guard !Task.isCancelled else { return }
                self?.receive(output)
            }
        }
        return new
    }

    /// Lets go of the process. Nothing it still says is heard.
    private func disconnect() {
        reader?.cancel()
        reader = nil
        timer?.cancel()
        connection?.end()
        connection = nil
    }

    // MARK: Receiving

    private func receive(_ output: ChatOutput) {
        switch output {
        case .line(let line):
            if let event = ClaudeEvent(line: line), activity != .idle { handle(event) }
        case .ended(let code, let errors):
            disconnect()
            if isStopping { finishStopped() } else if activity != .idle { fail(ChatProblem(exit: code, output: errors)) }
        }
    }

    private func handle(_ event: ClaudeEvent) {
        switch event {
        case .started(_, let tools):
            if tools != [] { fail(.toolsOn) }
        case .messageStarted(let id):
            parts.append(Part(id: id))
        case .text(let text):
            if parts.isEmpty { parts.append(Part(id: "")) }
            parts[parts.count - 1].text += text
            show()
        case .message(let message):
            receive(message)
        case .retrying(let attempt, let count, let isOffline):
            if activity != .answering { activity = .retrying(attempt: attempt, of: count, isOffline: isOffline) }
        case .limitReached(let resets):
            limitEnds = resets
        case .result(let result):
            finish(result)
        }
    }

    private func receive(_ message: ClaudeEvent.Message) {
        // An error is reported with the result.
        if let error = message.error {
            failure = error
            return
        }
        if !message.replaces.isEmpty { parts.removeAll { !$0.uuids.isDisjoint(with: message.replaces) } }
        if let index = parts.firstIndex(where: { $0.id == message.id }) {
            parts[index].uuids.insert(message.uuid)
            // Streamed already, one way or the other.
            if parts[index].text.isEmpty { parts[index].text = message.text }
        } else {
            parts.append(Part(id: message.id, text: message.text, uuids: [message.uuid]))
        }
        show()
    }

    private func show() {
        guard !isStopping else { return }
        let text = parts.map(\.text).filter { !$0.isEmpty }.joined(separator: "\n\n")
        if activity == .answering, let last = messages.indices.last, !messages[last].isFromUser {
            messages[last].text = text
        } else if !text.isEmpty {
            add(text, isFromUser: false)
            activity = .answering
        }
    }

    private func finish(_ result: ClaudeEvent.Result) {
        if isStopping || result.wasInterrupted {
            keep(result.session)
            finishStopped()
            endWhenUnused()
        } else if result.isError {
            let problem = ChatProblem(result: result, error: failure, resets: limitEnds)
            if problem == .conversationGone {
                if memory.lastChat == session { memory.lastChat = nil }
                session = nil
                isContinued = false
            }
            fail(problem)
        } else {
            if activity != .answering { parts = [Part(id: "", text: result.text)]; show() }
            guard activity == .answering else { return fail(.other("")) }
            keep(result.session)
            activity = .idle
            endWhenUnused()
        }
    }

    private func keep(_ session: String) {
        guard !session.isEmpty else { return }
        self.session = session
        memory.lastChat = session
    }

    private func finishStopped() {
        if activity != .answering { add("", isFromUser: false) }
        messages[messages.count - 1].isStopped = true
        isStopping = false
        activity = .idle
    }

    /// A process that failed is not used again: the next one may find the user signed in.
    private func fail(_ problem: ChatProblem) {
        disconnect()
        if activity == .answering { messages[messages.count - 1].isUnfinished = true }
        self.problem = problem
        isStopping = false
        activity = .idle
    }

    private func endWhenUnused() { after(idleLimit) { $0.disconnect() } }

    private func after(_ delay: Duration, _ action: @escaping @MainActor (ClaudeChat) -> Void) {
        timer?.cancel()
        timer = Task { [weak self] in
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled, let self else { return }
            action(self)
        }
    }

    private func reset() {
        messages = []
        parts = []
        problem = nil
        isStopping = false
        activity = .idle
    }

    private func add(_ text: String, isFromUser: Bool) {
        messages.append(Message(id: nextID, isFromUser: isFromUser, text: text))
        nextID += 1
    }
}
