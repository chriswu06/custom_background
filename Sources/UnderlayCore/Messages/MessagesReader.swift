import Foundation
import UniformTypeIdentifiers

/// The newest part of a conversation.
public struct MessagesPage: Equatable, Sendable {
    /// Oldest first.
    public let messages: [ChatMessage]
    public let hasMore: Bool

    public init(messages: [ChatMessage], hasMore: Bool) {
        self.messages = messages
        self.hasMore = hasMore
    }
}

public struct IncomingMessage: Equatable, Sendable {
    public let conversation: Conversation
    public let message: ChatMessage
}

/// Reads the database of the Messages app. It changes nothing in it and keeps no copy.
final class MessagesReader {
    static var standardPath: String { URL.homeDirectory.appending(path: "Library/Messages/chat.db").path(percentEncoded: false) }

    private let database: AppleDatabase
    private let chatColumns: String
    private let messageColumns: String
    private let isSpam: String

    init(path: String = MessagesReader.standardPath) throws(AppleDatabaseError) {
        database = try AppleDatabase(path: path)
        chatColumns = try Self.select(database, "chat", needed: ["guid", "style", "chat_identifier"],
                                      others: ["display_name", "group_id", "original_group_id", "is_archived", "is_filtered", "is_blackholed"])
        let needed = ["guid", "text", "handle_id", "date", "is_from_me"]
        let others = ["attributedBody", "service", "date_read", "is_delivered", "is_sent", "is_empty", "error", "cache_has_attachments", "item_type", "other_handle",
                      "group_title", "group_action_type", "associated_message_guid", "associated_message_type", "associated_message_emoji", "balloon_bundle_id",
                      "thread_originator_guid", "date_edited", "date_retracted", "schedule_type"]
        messageColumns = try Self.select(database, "message", needed: needed, others: others)
        isSpam = try database.columns(of: "message").contains("is_spam") ? "m.is_spam" : "0"
    }

    /// Columns that this version of macOS doesn't have are read as nothing.
    private static func select(_ database: AppleDatabase, _ table: String, needed: [String], others: [String]) throws(AppleDatabaseError) -> String {
        let there = try database.columns(of: table)
        guard there.isSuperset(of: needed) else { throw .unknownFormat }
        let name = String(table.prefix(1))
        return (["\(name).ROWID as row"] + needed.map { "\(name).\($0) as \($0)" } + others.map { there.contains($0) ? "\(name).\($0) as \($0)" : "null as \($0)" })
            .joined(separator: ", ")
    }

    /// Another number after something changed.
    var version: Int { database.version }

    // MARK: Conversations

    private struct Chat {
        let row: Int, guid: String, identifier: String, isGroup: Bool, name: String?, key: String, groupIDs: Set<String>
    }

    /// Newest first. Those without any text are left out.
    func conversations() throws(AppleDatabaseError) -> [Conversation] {
        let dates = Dictionary(uniqueKeysWithValues: try database.rows("select chat_id as c, max(message_date) as d from chat_message_join group by chat_id") {
            ($0.int("c") ?? 0, $0.int("d") ?? 0)
        })
        let unread = Dictionary(uniqueKeysWithValues: try database.rows("""
            select j.chat_id as c, count(*) as n from message m join chat_message_join j on j.message_id = m.ROWID
            where m.is_read = 0 and m.is_from_me = 0 and m.item_type = 0 and m.is_finished = 1 and m.is_system_message = 0 and m.associated_message_type = 0
            group by j.chat_id
            """) { ($0.int("c") ?? 0, $0.int("n") ?? 0) })
        var result: [(date: Int, conversation: Conversation)] = []
        for chats in try grouped(chats().filter { dates[$0.row] != nil }) {
            let chats = chats.sorted { dates[$0.row]! > dates[$1.row]! }
            var conversation = try conversation(chats)
            conversation.unread = chats.reduce(0) { $0 + (unread[$1.row] ?? 0) }
            guard let last = try last(in: conversation) else { continue }
            conversation.last = last
            result.append((dates[chats[0].row]!, conversation))
        }
        return result.sorted { $0.date > $1.date }.map(\.conversation)
    }

    private func chats() throws(AppleDatabaseError) -> [Chat] {
        try database.rows("select \(chatColumns) from chat c") { row -> Chat? in
            guard let id = row.int("row"), let guid = row.text("guid"), let identifier = row.text("chat_identifier"),
                  !row.flag("is_archived"), !row.flag("is_blackholed"), row.int("is_filtered") != 2 else { return nil }
            let isGroup = row.int("style") == 43
            let groupIDs = Set(["group_id", "original_group_id"].compactMap(row.text).filter { !$0.isEmpty })
            return Chat(row: id, guid: guid, identifier: identifier, isGroup: isGroup, name: row.text("display_name").flatMap { $0.isEmpty ? nil : $0 },
                        key: isGroup ? "group/\(row.text("group_id") ?? guid)" : "person/\(identifier.lowercased())", groupIDs: groupIDs)
        }
        .compactMap(\.self)
    }

    private func grouped(_ chats: [Chat]) -> [[Chat]] { Array(Dictionary(grouping: chats, by: \.key).values) }

    private func conversation(_ chats: [Chat]) throws(AppleDatabaseError) -> Conversation {
        let rows = chats.map(\.row)
        let people = try database.rows("select distinct h.id as a from chat_handle_join j join handle h on h.ROWID = j.handle_id where j.chat_id in (\(list(rows))) order by h.ROWID") {
            $0.text("a") ?? ""
        }
        return Conversation(id: chats[0].key, chats: rows, chatGUID: chats[0].guid, isGroup: chats[0].isGroup, name: chats.lazy.compactMap(\.name).first,
                            people: people, last: nil, unread: 0, groupIDs: chats.reduce(into: []) { $0.formUnion($1.groupIDs) },
                            pinIDs: chats.reduce(into: []) { $0.formUnion($1.groupIDs.union([$1.identifier, $1.guid])) })
    }

    private func last(in conversation: Conversation) throws(AppleDatabaseError) -> Conversation.Last? {
        // The newest may be reactions or events.
        for limit in [6, 60] {
            let found = try messages(in: conversation, limit: limit, isPreview: true).messages.last { !$0.summary.isEmpty }
            if let found { return .init(text: found.summary, sender: found.sender, date: found.date) }
        }
        return nil
    }

    private func list(_ rows: [Int]) -> String { rows.map(String.init).joined(separator: ",") }

    // MARK: Messages

    /// The newest `limit` ones. Reactions count too, so there may be fewer.
    func messages(in conversation: Conversation, limit: Int) throws(AppleDatabaseError) -> MessagesPage {
        try messages(in: conversation, limit: limit, isPreview: false)
    }

    private func messages(in conversation: Conversation, limit: Int, isPreview: Bool) throws(AppleDatabaseError) -> MessagesPage {
        // Each chat's own newest ones first, since only those are in order in the database.
        let newest = conversation.chats.map { chat in
            "select * from (select message_id, message_date from chat_message_join where chat_id = \(chat) order by message_date desc, message_id desc limit \(limit))"
        }
        let rows = try database.rows("""
            select \(messageColumns), h.id as address, o.id as other from (\(newest.joined(separator: " union all "))) j join message m on m.ROWID = j.message_id
            left join handle h on h.ROWID = m.handle_id left join handle o on o.ROWID = m.other_handle
            order by j.message_date desc, j.message_id desc limit ?
            """, [.int(limit)], Self.read)
        return MessagesPage(messages: try finished(rows.reversed().compactMap(\.self), isPreview: isPreview), hasMore: rows.count == limit)
    }

    /// One row of the table: a text or event, or a reaction to one.
    private enum Read {
        case message(ChatMessage, hasAttachments: Bool, repliesTo: String?)
        case reaction(to: String, MessageReaction, isTakenBack: Bool)
    }

    private static func read(_ row: AppleDatabase.Row) -> Read? {
        guard let id = row.int("row"), let guid = row.text("guid") else { return nil }
        let isMine = row.flag("is_from_me"), address = row.text("address"), type = row.int("associated_message_type") ?? 0
        let sender = isMine ? nil : address ?? ""
        if (2000..<4000).contains(type) {
            guard let target = row.text("associated_message_guid"), let kind = kind(type % 1000, emoji: row.text("associated_message_emoji")) else { return nil }
            return .reaction(to: self.target(target), MessageReaction(kind: kind, sender: sender), isTakenBack: type >= 3000)
        }
        // Not sent yet.
        if row.flag("schedule_type"), !row.flag("is_sent") { return nil }
        guard let content = content(row) else { return nil }
        let hasAttachments = row.flag("cache_has_attachments")
        var text = "", shown = content
        if content == .text {
            let found = row.text("text").flatMap { $0.isEmpty ? nil : $0 } ?? row.data("attributedBody").flatMap(PackedText.text)
            // Attachments have their place in the text.
            text = (found ?? "").replacingOccurrences(of: "\u{FFFC}", with: "").trimmingCharacters(in: .whitespacesAndNewlines)
            if found == nil, !hasAttachments { shown = .unreadable }
        }
        let state: ChatMessage.State = if !isMine { .received } else if row.flag("error") { .failed } else if row.flag("date_read") { .read } else if row.flag("is_delivered") {
            .delivered
        } else { row.flag("is_sent") ? .sent : .sending }
        let message = ChatMessage(id: guid, row: id, content: shown, text: text, sender: sender, date: date(row.int("date") ?? 0),
                                  isIMessage: row.text("service").map { $0.hasPrefix("iMessage") } ?? true, state: state, isEdited: row.flag("date_edited"))
        return .message(message, hasAttachments: hasAttachments && content == .text, repliesTo: row.text("thread_originator_guid"))
    }

    /// Nil for what isn't shown.
    private static func content(_ row: AppleDatabase.Row) -> ChatMessage.Content? {
        switch (row.int("item_type") ?? 0, row.int("group_action_type") ?? 0) {
        case (0, _):
            if row.flag("date_retracted") || (row.flag("date_edited") && row.flag("is_empty")) { return .unsent }
            if let app = row.text("balloon_bundle_id"), !app.hasSuffix("URLBalloonProvider") { return .app }
            return .text
        case (1, let action): return row.text("other").map { action == 0 ? .added($0) : .removed($0) }
        case (2, _): return .renamed(row.text("group_title").flatMap { $0.isEmpty ? nil : $0 })
        case (3, 0): return .left
        case (3, 1): return .photoChanged
        default: return nil
        }
    }

    /// Nanoseconds since 2001, or seconds in old texts.
    private static func date(_ value: Int) -> Date {
        Date(timeIntervalSinceReferenceDate: value > 100_000_000_000 ? Double(value) / 1_000_000_000 : Double(value))
    }

    private static func kind(_ number: Int, emoji: String?) -> MessageReaction.Kind? {
        switch number {
        case 0: .love
        case 1: .like
        case 2: .dislike
        case 3: .laugh
        case 4: .emphasize
        case 5: .question
        case 6: .emoji(emoji ?? "")
        case 7: .sticker
        default: nil
        }
    }

    /// `p:0/GUID` for a part of a text, `bp:GUID` for what an app sent.
    private static func target(_ text: String) -> String {
        String(text[(text.lastIndex { $0 == "/" || $0 == ":" }.map(text.index(after:)) ?? text.startIndex)...])
    }

    /// `rows` are oldest first.
    private func finished(_ rows: [Read], isPreview: Bool) throws(AppleDatabaseError) -> [ChatMessage] {
        var messages: [ChatMessage] = [], withAttachments: [Int] = [], replies: [String: String] = [:]
        var reactions: [String: [MessageReaction]] = [:]
        for row in rows {
            switch row {
            case .message(let message, let hasAttachments, let original):
                messages.append(message)
                if hasAttachments { withAttachments.append(message.row) }
                if let original { replies[message.id] = original }
            case .reaction(let target, let reaction, let isTakenBack):
                // Each person has one.
                reactions[target, default: []].removeAll { $0.sender == reaction.sender }
                if !isTakenBack { reactions[target, default: []].append(reaction) }
            }
        }
        let attachments = try attachments(of: withAttachments)
        for index in messages.indices { messages[index].attachments = attachments[messages[index].row] ?? [] }
        guard !isPreview else { return messages }
        let originals = try originals(Set(replies.values), known: messages)
        for index in messages.indices {
            messages[index].reactions = reactions[messages[index].id] ?? []
            messages[index].reply = replies[messages[index].id].flatMap { originals[$0] }
        }
        return messages
    }

    private func attachments(of messages: [Int]) throws(AppleDatabaseError) -> [Int: [MessageAttachment]] {
        guard !messages.isEmpty else { return [:] }
        let found = try database.rows("""
            select j.message_id as m, a.ROWID as id, a.filename, a.uti, a.mime_type, a.transfer_name, a.total_bytes from message_attachment_join j
            join attachment a on a.ROWID = j.attachment_id where j.message_id in (\(list(messages))) and a.hide_attachment = 0 order by a.ROWID
            """) { row -> (Int, MessageAttachment) in
            let path = row.text("filename").map { ($0 as NSString).expandingTildeInPath }
            let type = row.text("uti").flatMap { UTType($0) } ?? row.text("mime_type").flatMap { UTType(mimeType: $0) } ?? path.flatMap { UTType(filenameExtension: ($0 as NSString).pathExtension) }
            let kind: MessageAttachment.Kind = if type?.conforms(to: .image) == true { .picture } else if type?.conforms(to: .movie) == true {
                .video
            } else { type?.conforms(to: .audio) == true ? .audio : .file }
            return (row.int("m") ?? 0, MessageAttachment(id: row.int("id") ?? 0, name: row.text("transfer_name") ?? (path as NSString?)?.lastPathComponent ?? "File", kind: kind, path: path,
                                                         size: row.int("total_bytes") ?? 0, isHere: path.map(FileManager.default.fileExists) ?? false))
        }
        return Dictionary(grouping: found, by: \.0).mapValues { $0.map(\.1) }
    }

    private func originals(_ ids: Set<String>, known: [ChatMessage]) throws(AppleDatabaseError) -> [String: ChatMessage.Reply] {
        var found: [String: ChatMessage] = [:]
        for message in known where ids.contains(message.id) { found[message.id] = message }
        for id in ids where found[id] == nil {
            let row = try database.rows("""
                select \(messageColumns), h.id as address, null as other from message m left join handle h on h.ROWID = m.handle_id where m.guid = ?
                """, [.text(id)], Self.read).first
            if case .message(var message, let hasAttachments, _)?? = row {
                if hasAttachments { message.attachments = try attachments(of: [message.row])[message.row] ?? [] }
                found[id] = message
            }
        }
        return found.mapValues { .init(id: $0.id, text: $0.summary, sender: $0.sender) }
    }

    // MARK: New ones

    /// The number of the newest message there is.
    func newest() throws(AppleDatabaseError) -> Int { try database.rows("select max(ROWID) as n from message") { $0.int("n") ?? 0 }.first ?? 0 }

    /// Texts from others since then that were not read anywhere yet. Reactions and events are no texts.
    func incoming(after row: Int) throws(AppleDatabaseError) -> [IncomingMessage] {
        let found = try database.rows("""
            select \(messageColumns), h.id as address, null as other, j.chat_id as chat from message m join chat_message_join j on j.message_id = m.ROWID
            left join handle h on h.ROWID = m.handle_id where m.ROWID > ? and m.is_from_me = 0 and m.is_read = 0 and m.item_type = 0 and m.is_finished = 1
            and m.is_system_message = 0 and m.associated_message_type < 2000 and \(isSpam) = 0 order by m.ROWID
            """, [.int(row)]) { ($0.int("chat") ?? 0, Self.read($0)) }
        guard !found.isEmpty else { return [] }
        let groups = try grouped(chats())
        var result: [IncomingMessage] = []
        for (chat, row) in found {
            guard let row, let message = try finished([row], isPreview: true).first, message.content != .unsent,
                  let chats = groups.first(where: { $0.contains { $0.row == chat } }) else { continue }
            result.append(IncomingMessage(conversation: try conversation(chats), message: message))
        }
        return result
    }
}
