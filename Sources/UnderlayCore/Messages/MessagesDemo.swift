import Foundation
import UniformTypeIdentifiers

/// Made-up conversations. Nothing is sent, and Messages and Contacts are left alone. Who is written to answers after a moment.
public actor DemoMessages: MessagesSource, MessageSending, MessageChanging {
    private typealias Chat = (conversation: Conversation, messages: [ChatMessage])

    private var changes = 1
    private var chats: [Chat]
    private var next: Int
    /// For trying out what happens when something fails.
    private var sendingError: MessageSendingError?
    private var readingError: AppleDatabaseError?

    private static let sam = "+15550100123", lena = "+491512345678", ola = "ola@example.com", tom = "+15550100177"

    public static let names = ContactNames([
        .init(name: "Sam Reed", addresses: [sam]), .init(name: "Lena Vogt", addresses: [lena]), .init(name: "Ola Berg", addresses: [ola]),
    ])

    public init(now: Date) { (chats, next) = Self.examples(now: now) }

    private static func examples(now: Date) -> ([Chat], Int) {
        var chats: [Chat] = [], next = 1
        func chat(_ id: String, _ people: [String], name: String? = nil, unread: Int = 0, isMuted: Bool = false, pin: Int? = nil) -> Conversation {
            Conversation(id: id, chats: [], chatGUID: id, isGroup: people.count > 1, name: name, people: people, last: nil, unread: unread, isMuted: isMuted, pin: pin, groupIDs: [])
        }
        func add(_ conversation: Conversation, _ texts: [(minutes: Double, sender: String?, text: String, change: (inout ChatMessage) -> Void)]) {
            var messages: [ChatMessage] = []
            for text in texts {
                var message = Self.message(next, text.text, from: text.sender, at: now.addingTimeInterval(-60 * text.minutes))
                text.change(&message)
                messages.append(message)
                next += 1
            }
            chats.append((conversation, messages))
        }
        add(chat("demo/boat", [Self.sam, Self.lena, Self.ola], name: "Boat Weekend", unread: 2, pin: 1), [
            (3000, Self.lena, "", { $0 = Self.message($0.row, "", from: Self.lena, at: $0.date, content: .renamed("Boat Weekend")) }),
            (2990, Self.lena, "Harbor at nine on Saturday?", { $0.reactions = [.init(kind: .like, sender: Self.sam), .init(kind: .love, sender: nil)] }),
            (2985, nil, "Fine with me. I’ll bring coffee", { $0.reactions = [.init(kind: .emoji("🎉"), sender: Self.ola)] }),
            (42, Self.ola, "Forecast says rain until ten. Maybe later?", { _ in }),
            (40, Self.sam, "Then eleven. Here’s the list: https://example.com/boat", { $0.reply = .init(id: "demo-2", text: "Harbor at nine on Saturday?", sender: Self.lena) }),
        ])
        add(chat("demo/sam", [Self.sam], pin: 0), [
            (1500, Self.sam, "Did you find the blue jacket?", { _ in }),
            (1490, nil, "Yes, behind the door. I’ll drop it off tomorrow", { _ in }),
            (1488, Self.sam, "", { $0.attachments = [.init(id: 1, name: "IMG_2041.HEIC", kind: .picture, path: nil, size: 2_400_000, isHere: false)] }),
            (1487, Self.sam, "", { $0 = Self.message($0.row, "", from: Self.sam, at: $0.date, content: .unsent) }),
            (95, Self.sam, "Are we still on for the walk at six?", { $0.isEdited = true }),
            (90, nil, "Yes! See you at the bridge", { _ in }),
        ])
        add(chat("demo/lena", [Self.lena], isMuted: true), [
            (4400, nil, "Happy birthday! 🎂", { _ in }),
            (4300, Self.lena, "Thank you so much! 🥰", { _ in }),
        ])
        add(chat("demo/tom", [Self.tom]), [(7200, Self.tom, "Your table for two is confirmed for Friday, 19:30. Reply C to cancel.", { _ in })])
        return (chats, next)
    }

    private static func message(_ row: Int, _ text: String, from sender: String?, at date: Date, content: ChatMessage.Content = .text) -> ChatMessage {
        ChatMessage(id: "demo-\(row)", row: row, content: content, text: text, sender: sender, date: date, isIMessage: sender != tom,
                    state: sender == nil ? .delivered : .received, isEdited: false)
    }

    public func version() throws(AppleDatabaseError) -> Int {
        if let readingError { throw readingError }
        return changes
    }

    public func conversations() throws(AppleDatabaseError) -> [Conversation] {
        chats.map { chat in
            var conversation = chat.conversation
            conversation.last = chat.messages.last { !$0.summary.isEmpty }.map { .init(text: $0.summary, sender: $0.sender, date: $0.date) }
            return conversation
        }
        .sorted { ($0.last?.date ?? .distantPast) > ($1.last?.date ?? .distantPast) }
    }

    public func messages(in conversation: Conversation, limit: Int) throws(AppleDatabaseError) -> MessagesPage {
        let all = chats.first { $0.conversation.id == conversation.id }?.messages ?? []
        return MessagesPage(messages: Array(all.suffix(limit)), hasMore: all.count > limit)
    }

    public func newest() throws(AppleDatabaseError) -> Int { next - 1 }
    public func incoming(after row: Int) throws(AppleDatabaseError) -> [IncomingMessage] { [] }

    public func send(_ text: String, to chatGUID: String) async throws(MessageSendingError) {
        if let sendingError { throw sendingError }
        try? await Task.sleep(for: .milliseconds(600))
        add(text, from: nil, to: chatGUID)
        Task {
            try? await Task.sleep(for: .seconds(3))
            if let sender = chats.first(where: { $0.conversation.id == chatGUID })?.conversation.people.first { add("👍", from: sender, to: chatGUID) }
        }
    }

    public func send(_ file: URL, to chatGUID: String) async throws(MessageSendingError) {
        if let sendingError { throw sendingError }
        try? await Task.sleep(for: .milliseconds(600))
        guard let place = chats.firstIndex(where: { $0.conversation.id == chatGUID }) else { return }
        var message = Self.message(next, "", from: nil, at: .now)
        let type = UTType(filenameExtension: file.pathExtension)
        message.attachments = [.init(id: next, name: file.lastPathComponent, kind: type?.conforms(to: .image) == true ? .picture : .file, path: file.path,
                                     size: (try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0, isHere: true)]
        chats[place].messages.append(message)
        next += 1
        changes += 1
    }

    public func react(_ kind: MessageReaction.Kind, to place: MessagePlace) async throws(MessageChangeError) {
        try await change(place.id) { message in
            let isSame = message.myReaction == kind
            message.reactions.removeAll { $0.sender == nil }
            if !isSame { message.reactions.append(.init(kind: kind, sender: nil)) }
        }
    }

    public func edit(_ place: MessagePlace, to text: String) async throws(MessageChangeError) {
        try await change(place.id) {
            $0.text = text
            $0.isEdited = true
        }
    }

    public func reply(_ text: String, to place: MessagePlace) async throws(MessageChangeError) {
        try? await Task.sleep(for: .milliseconds(600))
        guard let chat = chats.firstIndex(where: { $0.messages.contains { $0.id == place.id } }),
              let target = chats[chat].messages.first(where: { $0.id == place.id }) else { throw .notFound }
        var message = Self.message(next, text, from: nil, at: .now)
        message.reply = .init(id: target.id, text: target.summary, sender: target.sender)
        chats[chat].messages.append(message)
        next += 1
        changes += 1
    }

    public func setAlerts(hidden: Bool, showing place: MessagePlace) async throws(MessageChangeError) {
        try? await Task.sleep(for: .milliseconds(400))
        guard let chat = chats.firstIndex(where: { $0.messages.contains { $0.id == place.id } }) else { throw .notFound }
        chats[chat].conversation.isMuted = hidden
        changes += 1
    }

    private func change(_ id: ChatMessage.ID, _ change: (inout ChatMessage) -> Void) async throws(MessageChangeError) {
        try? await Task.sleep(for: .milliseconds(400))
        for chat in chats.indices {
            guard let place = chats[chat].messages.firstIndex(where: { $0.id == id }) else { continue }
            change(&chats[chat].messages[place])
            changes += 1
            return
        }
        throw .notFound
    }

    /// Also for trying out what arrives.
    public func add(_ text: String, from sender: String?, to id: Conversation.ID) {
        guard let place = chats.firstIndex(where: { $0.conversation.id == id }) else { return }
        chats[place].messages.append(Self.message(next, text, from: sender, at: .now))
        if sender != nil { chats[place].conversation.unread += 1 }
        next += 1
        changes += 1
    }

    public func fail(sending: MessageSendingError?, reading: AppleDatabaseError?) {
        sendingError = sending
        readingError = reading
        changes += 1
    }
}
