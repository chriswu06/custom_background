import Foundation
import Observation

/// The conversations, the open one, and what is being written. It reads only while the panel is on screen or a text is on its way.
@MainActor @Observable
public final class MessagesModel {
    public enum Status: Equatable, Sendable { case loading, ready, unavailable(AppleDatabaseError) }

    /// A text that was handed to Messages and isn't in its database yet.
    public struct Outgoing: Identifiable, Equatable, Sendable {
        public let id = UUID()
        public let conversation: Conversation.ID
        public let text: String
        /// The newest message before it.
        let after: Int
        /// It never appeared, so nobody knows.
        public internal(set) var isUnconfirmed = false
    }

    public private(set) var status = Status.loading
    /// Newest first.
    public private(set) var conversations: [Conversation] = []
    public private(set) var openID: Conversation.ID?
    /// Of the open conversation, oldest first. Nil until they are read.
    public private(set) var messages: [ChatMessage]?
    public private(set) var hasMore = false
    public private(set) var outgoing: [Outgoing] = []
    /// Why the last text was not sent.
    public private(set) var problem: MessageSendingError?
    public var names = ContactNames.none
    public var search = ""

    private var drafts: [Conversation.ID: String] = [:]
    /// Up to when each conversation was looked at here. Messages isn't told, as there is no way to.
    private var seen: [Conversation.ID: Date] = [:]

    @ObservationIgnored private let source: any MessagesSource
    @ObservationIgnored private let sender: any MessageSending
    @ObservationIgnored private let pause: Duration
    @ObservationIgnored private let patience: Duration
    @ObservationIgnored private var limit = MessagesModel.pageSize
    @ObservationIgnored private var version: Int?
    @ObservationIgnored private var loop: Task<Void, Never>?

    static let pageSize = 80

    /// `patience` is how long a sent text may take to appear in the database.
    public init(source: any MessagesSource, sender: any MessageSending, pause: Duration = .seconds(1), patience: Duration = .seconds(30)) {
        self.source = source
        self.sender = sender
        self.pause = pause
        self.patience = patience
    }

    // MARK: Reading

    public var isRunning: Bool { loop != nil }

    public func run() {
        guard loop == nil else { return }
        loop = Task { [weak self, pause] in
            while !Task.isCancelled {
                await self?.look()
                try? await Task.sleep(for: pause, tolerance: pause / 5)
            }
        }
        markSeen()
    }

    public func stop() {
        loop?.cancel()
        loop = nil
    }

    /// Reads again if something changed.
    func look() async {
        do throws(AppleDatabaseError) {
            let now = try await source.version()
            guard now != version || status != .ready else { return }
            let found = try await source.conversations()
            if found != conversations { conversations = found }
            try await readOpen()
            version = now
            if status != .ready { status = .ready }
            markSeen()
        } catch {
            // A lock or a short trouble with the disk passes.
            guard error != .failed || status != .ready else { return }
            status = .unavailable(error)
        }
    }

    private func readOpen() async throws(AppleDatabaseError) {
        guard let conversation = open else { return }
        let asked = limit
        let page = try await source.messages(in: conversation, limit: asked)
        // Another one may have been opened meanwhile.
        guard openID == conversation.id, limit == asked else { return }
        settle(conversation.id, page.messages)
        if page.messages != messages { messages = page.messages }
        hasMore = page.hasMore
    }

    // MARK: Conversations

    public var open: Conversation? { conversations.first { $0.id == openID } }

    /// Those that fit the search.
    public var shown: [Conversation] {
        let words = search.split(separator: " ")
        guard !words.isEmpty else { return conversations }
        return conversations.filter { conversation in
            let text = ([conversation.title(names)] + conversation.people + conversation.people.compactMap(names.name)).joined(separator: " ")
            return words.allSatisfy { text.localizedStandardContains($0) }
        }
    }

    public func title(_ conversation: Conversation) -> String { conversation.title(names) }

    public func open(_ id: Conversation.ID?) {
        guard id != openID else { return }
        openID = id
        messages = nil
        hasMore = false
        problem = nil
        limit = Self.pageSize
        markSeen()
        Task { try? await readOpen() }
    }

    public func move(_ offset: Int) {
        let list = shown
        guard !list.isEmpty else { return }
        let place = list.firstIndex { $0.id == openID }.map { min(max($0 + offset, 0), list.count - 1) } ?? 0
        open(list[place].id)
    }

    public func loadMore() {
        guard hasMore else { return }
        limit += Self.pageSize * 2
        Task { try? await readOpen() }
    }

    /// New texts in it that were not looked at here or in Messages.
    public func unread(_ conversation: Conversation) -> Int {
        guard let seen = seen[conversation.id], let last = conversation.last else { return conversation.unread }
        return last.date > seen ? conversation.unread : 0
    }

    private func markSeen() {
        guard isRunning, let open, let last = open.last, seen[open.id] != last.date else { return }
        seen[open.id] = last.date
    }

    // MARK: Writing

    public var draft: String {
        get { openID.flatMap { drafts[$0] } ?? "" }
        set { if let openID { drafts[openID] = newValue.isEmpty ? nil : newValue } }
    }

    public var canSend: Bool { status == .ready && open != nil && !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    /// The open conversation's texts on their way.
    public var openOutgoing: [Outgoing] { outgoing.filter { $0.conversation == openID } }

    /// What would be lost by quitting.
    public var hasDrafts: Bool { !drafts.isEmpty }

    public func send() { Task { await sendDraft() } }

    func sendDraft() async {
        guard canSend, let conversation = open else { return }
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        drafts[conversation.id] = nil
        problem = nil
        let after: Int
        do throws(AppleDatabaseError) { after = try await source.newest() } catch {
            giveBack(text, to: conversation.id)
            status = .unavailable(error)
            return
        }
        let sent = Outgoing(conversation: conversation.id, text: text, after: after)
        outgoing.append(sent)
        do throws(MessageSendingError) { try await sender.send(text, to: conversation.chatGUID) } catch {
            // Without an answer it may be on its way, and must not be sent twice.
            if error != .noAnswer {
                outgoing.removeAll { $0.id == sent.id }
                giveBack(text, to: conversation.id)
                problem = error
                return
            }
        }
        await confirm(sent, in: conversation)
    }

    private func giveBack(_ text: String, to id: Conversation.ID) {
        drafts[id] = [text, drafts[id]].compactMap(\.self).joined(separator: "\n")
    }

    private func confirm(_ sent: Outgoing, in conversation: Conversation) async {
        let end = ContinuousClock.now + patience
        while outgoing.contains(where: { $0.id == sent.id }) {
            if let page = try? await source.messages(in: conversation, limit: Self.pageSize) { settle(conversation.id, page.messages) }
            guard let place = outgoing.firstIndex(where: { $0.id == sent.id }) else { break }
            guard ContinuousClock.now < end else {
                outgoing[place].isUnconfirmed = true
                return
            }
            try? await Task.sleep(for: pause / 2)
        }
        version = nil
        await look()
    }

    /// Those that are in the database are no longer on their way. Each message there confirms one.
    private func settle(_ id: Conversation.ID, _ messages: [ChatMessage]) {
        guard outgoing.contains(where: { $0.conversation == id }) else { return }
        var mine = messages.filter { $0.sender == nil }
        outgoing.removeAll { sent in
            guard sent.conversation == id, let place = mine.firstIndex(where: { $0.row > sent.after && $0.text == sent.text }) else { return false }
            mine.remove(at: place)
            return true
        }
    }

    public func dismiss(_ id: Outgoing.ID) { outgoing.removeAll { $0.id == id && $0.isUnconfirmed } }
    public func dismissProblem() { problem = nil }
}
