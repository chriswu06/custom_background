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
        /// Or the file's name.
        public let text: String
        public var file: URL?
        /// The text it answers, if it is a reply.
        public internal(set) var reply: ChatMessage.Reply?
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
    /// The text that Messages is changing.
    public private(set) var changing: ChatMessage.ID?
    /// Why the last reaction or edit didn't work.
    public private(set) var changeProblem: MessageChangeError?
    /// The conversation whose alerts are being hidden or shown in Messages.
    public private(set) var muting: Conversation.ID?
    /// The text being edited.
    public private(set) var editing: ChatMessage.ID?
    /// The text that what is written now answers, in its thread.
    public private(set) var replyingTo: ChatMessage.ID?
    public var editedText = ""
    public var names = ContactNames.none
    public var search = ""

    private var drafts: [Conversation.ID: String] = [:]
    private var files: [Conversation.ID: [URL]] = [:]
    /// Why a file wasn't attached.
    public private(set) var fileProblem: String?
    /// Up to when each conversation was looked at here. Messages isn't told, as there is no way to.
    private var seen: [Conversation.ID: Date] = [:]

    @ObservationIgnored private let source: any MessagesSource
    @ObservationIgnored private let sender: any MessageSending
    @ObservationIgnored private let changer: (any MessageChanging)?
    @ObservationIgnored private let pause: Duration
    @ObservationIgnored private let patience: Duration
    @ObservationIgnored private var limit = MessagesModel.pageSize
    @ObservationIgnored private var version: Int?
    @ObservationIgnored private var loop: Task<Void, Never>?

    static let pageSize = 80

    /// `patience` is how long a sent text may take to appear in the database.
    public init(source: any MessagesSource, sender: any MessageSending, changer: (any MessageChanging)? = nil, pause: Duration = .seconds(1), patience: Duration = .seconds(30)) {
        self.source = source
        self.sender = sender
        self.changer = changer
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

    /// Those that fit the search, in the order they are on screen.
    public var shown: [Conversation] { pinned + unpinned }

    /// As in Messages.
    public var pinned: [Conversation] { found.filter { $0.pin != nil }.sorted { $0.pin! < $1.pin! } }
    public var unpinned: [Conversation] { found.filter { $0.pin == nil } }

    private var found: [Conversation] {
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
        fileProblem = nil
        changeProblem = nil
        editing = nil
        replyingTo = nil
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

    /// What is sent together with the draft, each as a message of its own.
    public var draftFiles: [URL] { openID.flatMap { files[$0] } ?? [] }

    public func attach(_ new: [URL]) {
        guard let openID else { return }
        let problems = new.compactMap(MessageFile.problem)
        fileProblem = problems.isEmpty ? nil : problems.joined(separator: " ")
        for file in new where MessageFile.problem(file) == nil && !draftFiles.contains(file) { files[openID, default: []].append(file) }
    }

    public func detach(_ file: URL) {
        guard let openID else { return }
        files[openID]?.removeAll { $0 == file }
        if files[openID]?.isEmpty == true { files[openID] = nil }
    }

    public var canSend: Bool {
        guard status == .ready, open != nil else { return false }
        let hasText = !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        // A reply is only text. Attached files wait for the next text.
        if replyingTo != nil { return hasText && changing == nil && muting == nil }
        return !draftFiles.isEmpty || hasText
    }

    /// The open conversation's texts on their way.
    public var openOutgoing: [Outgoing] { outgoing.filter { $0.conversation == openID } }

    /// What would be lost by quitting.
    public var hasDrafts: Bool { !drafts.isEmpty || !files.isEmpty }

    public func send() { Task { await sendDraft() } }

    func sendDraft() async {
        guard canSend, let conversation = open else { return }
        if let replyingTo { return await sendReply(to: replyingTo, in: conversation) }
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines), attached = draftFiles
        drafts[conversation.id] = nil
        files[conversation.id] = nil
        problem = nil
        fileProblem = nil
        for (index, file) in attached.enumerated() {
            guard await send(file.lastPathComponent, file, in: conversation) else {
                // This one and what comes after it.
                files[conversation.id] = attached[index...] + (files[conversation.id] ?? [])
                if !text.isEmpty { giveBack(text, to: conversation.id) }
                return
            }
        }
        if !text.isEmpty, await !send(text, nil, in: conversation) { giveBack(text, to: conversation.id) }
    }

    /// False if it was certainly not sent.
    private func send(_ text: String, _ file: URL?, in conversation: Conversation) async -> Bool {
        let after: Int
        do throws(AppleDatabaseError) { after = try await source.newest() } catch {
            status = .unavailable(error)
            return false
        }
        let sent = Outgoing(conversation: conversation.id, text: text, file: file, after: after)
        outgoing.append(sent)
        do throws(MessageSendingError) {
            if let file { try await sender.send(file, to: conversation.chatGUID) } else { try await sender.send(text, to: conversation.chatGUID) }
        } catch {
            // Without an answer it may be on its way, and must not be sent twice.
            if error != .noAnswer {
                outgoing.removeAll { $0.id == sent.id }
                problem = error
                return false
            }
        }
        await confirm(sent, in: conversation)
        return true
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
            guard sent.conversation == id, let place = mine.firstIndex(where: { $0.row > sent.after && (sent.file == nil ? $0.text == sent.text : !$0.attachments.isEmpty) }) else { return false }
            mine.remove(at: place)
            return true
        }
    }

    public func dismiss(_ id: Outgoing.ID) { outgoing.removeAll { $0.id == id && $0.isUnconfirmed } }
    public func dismissProblem() {
        problem = nil
        fileProblem = nil
        changeProblem = nil
    }

    // MARK: Replies

    /// As in Messages, in iMessage only. It has to be told apart in the window of Messages, like a text that is reacted to.
    public func canReply(to message: ChatMessage) -> Bool { canReact(to: message) }

    /// The text that is being answered, while it is in the open conversation.
    public var replyTarget: ChatMessage? { replyingTo.flatMap { id in messages?.first { $0.id == id } } }

    /// What is written next answers this text, or nil for a text of its own again. The draft stays.
    public func reply(to id: ChatMessage.ID?) {
        guard let id else { return replyingTo = nil }
        guard let message = messages?.first(where: { $0.id == id }), canReply(to: message) else { return }
        replyingTo = id
        editing = nil
    }

    /// Messages types it into its own field for replies and sends it, so it shows in the thread on every device.
    private func sendReply(to id: ChatMessage.ID, in conversation: Conversation) async {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let changer, changing == nil, muting == nil, !text.isEmpty, let messages, let target = messages.first(where: { $0.id == id }), canReply(to: target),
              let place = MessagePlace(id, in: messages) else { return }
        let after: Int
        do throws(AppleDatabaseError) { after = try await source.newest() } catch { return status = .unavailable(error) }
        drafts[conversation.id] = nil
        replyingTo = nil
        problem = nil
        changeProblem = nil
        var sent = Outgoing(conversation: conversation.id, text: text, file: nil, after: after)
        sent.reply = .init(id: target.id, text: target.summary, sender: target.sender)
        outgoing.append(sent)
        changing = id
        do throws(MessageChangeError) { try await changer.reply(text, to: place) } catch {
            changing = nil
            // Without an answer it may be on its way, and must not be sent twice.
            if error != .unconfirmed {
                outgoing.removeAll { $0.id == sent.id }
                giveBack(text, to: conversation.id)
                if openID == conversation.id {
                    changeProblem = error
                    replyingTo = id
                }
                return
            }
        }
        changing = nil
        await confirm(sent, in: conversation)
        // Messages may have sent it as a text of its own.
        guard let page = try? await source.messages(in: conversation, limit: Self.pageSize),
              let mine = page.messages.last(where: { $0.sender == nil && $0.row > after && $0.text == text }) else { return }
        if mine.reply?.id != id, openID == conversation.id { changeProblem = .notThreaded }
    }

    // MARK: Reactions and edits

    /// A reaction to an SMS would go out as a text of its own, so there is none for those.
    public func canReact(to message: ChatMessage) -> Bool {
        changer != nil && message.content == .text && !message.text.isEmpty && message.isIMessage && message.state != .sending && message.state != .failed
    }

    /// Messages allows it for a quarter of an hour.
    public func canEdit(_ message: ChatMessage, now: Date = .now) -> Bool {
        canReact(to: message) && message.sender == nil && now.timeIntervalSince(message.date) < 15 * 60
    }

    /// The same reaction again takes it back.
    public func react(_ kind: MessageReaction.Kind, to id: ChatMessage.ID) { Task { await change(to: kind, id) } }

    func change(to kind: MessageReaction.Kind, _ id: ChatMessage.ID) async {
        guard let message = messages?.first(where: { $0.id == id }), canReact(to: message) else { return }
        let wanted = message.myReaction == kind ? nil : kind
        await change(id, { changer, place throws(MessageChangeError) in try await changer.react(kind, to: place) }, isDone: { $0.myReaction == wanted })
    }

    public func edit(_ id: ChatMessage.ID?) {
        guard changing == nil else { return }
        editing = id
        if id != nil { replyingTo = nil }
        editedText = messages?.first { $0.id == id }?.text ?? ""
    }

    public func saveEdit() { Task { await sendEdit() } }

    func sendEdit() async {
        guard changing == nil, let id = editing else { return }
        let text = editedText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let message = messages?.first(where: { $0.id == id }), !text.isEmpty, text != message.text else {
            editing = nil
            return
        }
        if await change(id, { changer, place throws(MessageChangeError) in try await changer.edit(place, to: text) }, isDone: { $0.text == text }), editing == id { editing = nil }
    }

    /// One at a time, and it counts only once it shows up in the database.
    @discardableResult
    private func change(_ id: ChatMessage.ID, _ work: (any MessageChanging, MessagePlace) async throws(MessageChangeError) -> Void,
                        isDone: (ChatMessage) -> Bool) async -> Bool {
        guard changing == nil, muting == nil, let changer, let conversation = open, let messages, let place = MessagePlace(id, in: messages) else { return false }
        changing = id
        changeProblem = nil
        defer { changing = nil }
        do throws(MessageChangeError) {
            try await work(changer, place)
            let end = ContinuousClock.now + min(patience, .seconds(10)), asked = limit
            while true {
                if let page = try? await source.messages(in: conversation, limit: asked), page.messages.first(where: { $0.id == id }).map(isDone) == true { break }
                guard ContinuousClock.now < end else { throw .unconfirmed }
                try? await Task.sleep(for: pause / 2)
            }
        } catch {
            if openID == conversation.id { changeProblem = error }
            return false
        }
        version = nil
        await look()
        return true
    }

    // MARK: Alerts

    /// Muting happens in Messages itself, so it holds on the user's other devices too.
    public var canMute: Bool { changer != nil }

    public func setAlerts(hidden: Bool, for id: Conversation.ID) { Task { await changeAlerts(hidden: hidden, id) } }

    /// Counts only once Messages' list of muted conversations says so. If another one changed instead, that is put back.
    func changeAlerts(hidden: Bool, _ id: Conversation.ID) async {
        guard muting == nil, changing == nil, let changer, let conversation = conversations.first(where: { $0.id == id }), conversation.isMuted != hidden else { return }
        if openID != id { open(id) }
        muting = id
        changeProblem = nil
        defer { muting = nil }
        do throws(MessageChangeError) {
            guard let place = await newestPlace(in: conversation), let before = try? await source.conversations() else { throw .notFound }
            try await changer.setAlerts(hidden: hidden, showing: place)
            let end = ContinuousClock.now + min(patience, .seconds(10))
            while true {
                if let now = try? await source.conversations() {
                    let wrong = now.filter { found in found.id != id && before.first { $0.id == found.id }.map { $0.isMuted != found.isMuted } == true }
                    if !wrong.isEmpty {
                        for other in wrong { if let place = await newestPlace(in: other) { try? await changer.setAlerts(hidden: !other.isMuted, showing: place) } }
                        throw .notFound
                    }
                    if now.first(where: { $0.id == id })?.isMuted == hidden { break }
                }
                guard ContinuousClock.now < end else { throw .unconfirmed }
                try? await Task.sleep(for: pause / 2)
            }
        } catch {
            if openID == id { changeProblem = error }
        }
        version = nil
        await look()
    }

    /// The newest text there, which Messages shows when the conversation is opened.
    private func newestPlace(in conversation: Conversation) async -> MessagePlace? {
        guard let page = try? await source.messages(in: conversation, limit: Self.pageSize),
              let newest = page.messages.last(where: { $0.content == .text && !$0.text.isEmpty }) else { return nil }
        return MessagePlace(newest.id, in: page.messages)
    }
}
