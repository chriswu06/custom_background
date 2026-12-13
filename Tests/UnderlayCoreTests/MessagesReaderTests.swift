import Foundation
import Testing
@testable import UnderlayCore

/// A made-up Messages database with the columns of the real one.
final class FakeMessages {
    let file: TestDatabase
    private(set) var date = 800_000_000
    private var next = 1

    init(old: Bool = false) {
        // macOS 14 has no emoji reactions and no scheduled texts.
        let new = old ? "" : ", associated_message_emoji text, schedule_type integer default 0"
        file = TestDatabase("""
            create table chat (ROWID integer primary key, guid text unique, style integer, chat_identifier text, display_name text, group_id text,
              original_group_id text, is_archived integer default 0, is_filtered integer default 0, is_blackholed integer default 0);
            create table handle (ROWID integer primary key, id text, service text);
            create table chat_handle_join (chat_id integer, handle_id integer);
            create table chat_message_join (chat_id integer, message_id integer, message_date integer, primary key (chat_id, message_id));
            create index i1 on chat_message_join (chat_id, message_date, message_id);
            create table message (ROWID integer primary key, guid text unique, text text, attributedBody blob, handle_id integer default 0, service text, date integer,
              date_read integer default 0, is_delivered integer default 0, is_sent integer default 1, is_finished integer default 1, is_from_me integer default 0,
              is_read integer default 0, is_empty integer default 0, is_system_message integer default 0, is_spam integer default 0, error integer default 0,
              cache_has_attachments integer default 0, item_type integer default 0, other_handle integer default 0, group_title text, group_action_type integer default 0,
              associated_message_guid text, associated_message_type integer default 0, balloon_bundle_id text, thread_originator_guid text,
              date_edited integer default 0, date_retracted integer default 0\(new));
            create table attachment (ROWID integer primary key, filename text, uti text, mime_type text, transfer_name text, total_bytes integer default 0,
              is_sticker integer default 0, hide_attachment integer default 0);
            create table message_attachment_join (message_id integer, attachment_id integer);
            """)
    }

    /// The people's handles have the numbers 1, 2 and so on in the order they first appear.
    private var handles: [String] = []

    func handle(_ address: String) -> Int {
        if let place = handles.firstIndex(of: address) { return place + 1 }
        handles.append(address)
        file.run("insert into handle values (?,?,?)", [handles.count, address, "iMessage"])
        return handles.count
    }

    func chat(_ id: Int, _ people: [String], group: String? = nil, name: String? = nil, service: String = "any", filtered: Int = 0) {
        let identifier = group ?? people[0]
        file.run("insert into chat (ROWID, guid, style, chat_identifier, display_name, group_id, is_filtered) values (?,?,?,?,?,?,?)",
                 [id, "\(service);\(group == nil ? "-" : "+");\(identifier)", group == nil ? 45 : 43, identifier, name, group.map { "G-\($0)" } ?? "U-\(id)", filtered])
        for person in people { file.run("insert into chat_handle_join values (?,?)", [id, handle(person)]) }
    }

    /// `sender` is nil for the user. A second goes by with each.
    @discardableResult
    func message(_ chat: Int, _ text: String?, from sender: String? = nil, _ more: [String: Any] = [:]) -> Int {
        let id = next
        next += 1
        date += 1
        var values: [String: Any?] = ["ROWID": id, "guid": "M\(id)", "text": text, "handle_id": sender.map(handle) ?? 0, "is_from_me": sender == nil ? 1 : 0,
                                      "service": "iMessage", "date": date * 1_000_000_000, "is_read": sender == nil ? 0 : 1]
        values.merge(more.mapValues { $0 }) { $1 }
        let columns = values.keys.sorted()
        file.run("insert into message (\(columns.joined(separator: ","))) values (\(columns.map { _ in "?" }.joined(separator: ",")))", columns.map { values[$0]! })
        file.run("insert into chat_message_join values (?,?,?)", [chat, id, values["date"]!])
        return id
    }

    func react(_ chat: Int, to target: Int, _ type: Int, from sender: String? = nil, emoji: String? = nil, part: String = "p:0/") {
        var more: [String: Any] = ["associated_message_type": type, "associated_message_guid": "\(part)M\(target)"]
        if let emoji { more["associated_message_emoji"] = emoji }
        message(chat, "Loved “x”", from: sender, more)
    }

    func attach(_ message: Int, _ id: Int, _ name: String, uti: String, path: String?, hidden: Bool = false) {
        file.run("insert into attachment (ROWID, filename, uti, transfer_name, total_bytes, hide_attachment) values (?,?,?,?,?,?)", [id, path, uti, name, 1234, hidden ? 1 : 0])
        file.run("insert into message_attachment_join values (?,?)", [message, id])
        file.run("update message set cache_has_attachments = 1 where ROWID = \(message)")
    }

    func reader() throws -> MessagesReader { try MessagesReader(path: file.path) }
}

@Suite struct MessagesReaderTests {
    private let lab = FakeMessages()
    private let sam = "+15550100001", lena = "+15550100002", ola = "ola@example.com"

    private func conversations() throws -> [Conversation] { try lab.reader().conversations() }
    private func messages(_ index: Int = 0, limit: Int = 100) throws -> [ChatMessage] {
        let reader = try lab.reader()
        return try reader.messages(in: try reader.conversations()[index], limit: limit).messages
    }

    // MARK: Conversations

    @Test func newestFirstWithTheLastText() throws {
        lab.chat(1, [sam])
        lab.chat(2, [sam, lena], group: "chat9", name: "Boat")
        lab.chat(3, [lena]) // nothing in it
        lab.message(1, "hello", from: sam)
        lab.message(2, nil, from: lena, ["attributedBody": packed("from the pier")])
        lab.react(2, to: 2, 2000, from: sam)
        let all = try conversations()
        #expect(all.map(\.people) == [[sam, lena], [sam]])
        #expect(all[0].isGroup && all[0].name == "Boat" && all[0].chatGUID == "any;+;chat9")
        #expect(all[0].last?.text == "from the pier" && all[0].last?.sender == lena)
        #expect(all[0].last?.date == Date(timeIntervalSinceReferenceDate: 800_000_002))
        #expect(!all[1].isGroup && all[1].name == nil)
    }

    @Test func severalChatsWithOnePersonAreOne() throws {
        lab.chat(1, [sam], service: "SMS")
        lab.chat(2, [sam], service: "iMessage")
        lab.message(1, "a", from: sam)
        lab.message(2, "b", from: sam)
        lab.message(1, "c", from: sam)
        let all = try conversations()
        #expect(all.count == 1 && all[0].chatGUID == "SMS;-;\(sam)")
        #expect(try messages().map(\.text) == ["a", "b", "c"])
    }

    @Test func idsStayTheSame() throws {
        lab.chat(1, [sam])
        lab.chat(2, [sam, lena], group: "chat9")
        lab.message(1, "a"); lab.message(2, "b")
        let before = Set(try conversations().map(\.id))
        lab.message(1, "c")
        #expect(Set(try conversations().map(\.id)) == before && before.count == 2)
    }

    @Test func junkAndArchivedAreLeftOut() throws {
        lab.chat(1, [sam], filtered: 2)
        lab.chat(2, [lena], filtered: 1)
        lab.chat(3, [ola])
        for chat in 1...3 { lab.message(chat, "x", from: sam) }
        lab.file.run("update chat set is_archived = 1 where ROWID = 3")
        #expect(try conversations().map(\.people) == [[lena]])
    }

    @Test func unread() throws {
        lab.chat(1, [sam])
        lab.message(1, "old", from: sam)
        lab.message(1, "new", from: sam, ["is_read": 0])
        lab.message(1, "newer", from: sam, ["is_read": 0])
        lab.message(1, nil, from: sam, ["is_read": 0, "item_type": 2])
        #expect(try conversations()[0].unread == 2)
    }

    // MARK: Texts

    @Test func textComesFromEitherPlace() throws {
        lab.chat(1, [sam])
        lab.message(1, "plain", from: sam)
        lab.message(1, nil, ["attributedBody": packed("\u{FFFC}packed ")])
        lab.message(1, nil, from: sam, ["attributedBody": Data([1, 2, 3])])
        let all = try messages()
        #expect(all.map(\.text) == ["plain", "packed", ""])
        #expect(all.map(\.sender) == [sam, nil, sam])
        #expect(all[2].content == .unreadable)
    }

    @Test func pagesKeepTheNewest() throws {
        lab.chat(1, [sam])
        for number in 1...30 { lab.message(1, "\(number)") }
        let reader = try lab.reader(), chat = try reader.conversations()[0]
        let page = try reader.messages(in: chat, limit: 10)
        #expect(page.messages.map(\.text) == (21...30).map(String.init) && page.hasMore)
        #expect(try !reader.messages(in: chat, limit: 31).hasMore)
    }

    @Test func states() throws {
        lab.chat(1, [sam])
        lab.message(1, "a", ["is_sent": 0])
        lab.message(1, "b")
        lab.message(1, "c", ["is_delivered": 1])
        lab.message(1, "d", ["is_delivered": 1, "date_read": 5])
        lab.message(1, "e", ["error": 22, "is_sent": 0])
        lab.message(1, "f", from: sam)
        #expect(try messages().map(\.state) == [.sending, .sent, .delivered, .read, .failed, .received])
    }

    @Test func editedUnsentAndScheduled() throws {
        lab.chat(1, [sam])
        lab.message(1, "a", ["date_edited": 5])
        lab.message(1, nil, from: sam, ["date_edited": 5, "is_empty": 1])
        lab.message(1, nil, from: sam, ["date_retracted": 5])
        lab.message(1, "tomorrow", ["schedule_type": 2, "is_sent": 0])
        let all = try messages()
        #expect(all.map(\.content) == [.text, .unsent, .unsent] && all[0].isEdited)
    }

    @Test func replies() throws {
        lab.chat(1, [sam])
        lab.message(1, "when?", from: sam)
        lab.message(1, "at nine", ["thread_originator_guid": "M1"])
        #expect(try messages()[1].reply == .init(id: "M1", text: "when?", sender: sam))
        // Also if it isn't on the page.
        #expect(try messages(limit: 1)[0].reply?.text == "when?")
    }

    @Test func appsAndLinks() throws {
        lab.chat(1, [sam])
        lab.message(1, "https://example.com", from: sam, ["balloon_bundle_id": "com.apple.messages.URLBalloonProvider"])
        lab.message(1, "\u{FFFC}", from: sam, ["balloon_bundle_id": "com.example.game", "associated_message_type": 3])
        #expect(try messages().map(\.content) == [.text, .app])
    }

    @Test func groupEvents() throws {
        lab.chat(1, [sam, lena], group: "chat9")
        lab.message(1, "hi", from: sam)
        lab.message(1, nil, from: sam, ["item_type": 2, "group_title": "Boat"])
        lab.message(1, nil, ["item_type": 2])
        lab.message(1, nil, from: sam, ["item_type": 1, "other_handle": lab.handle(ola)])
        lab.message(1, nil, from: sam, ["item_type": 1, "group_action_type": 1, "other_handle": lab.handle(ola)])
        lab.message(1, nil, from: lena, ["item_type": 3])
        lab.message(1, nil, from: lena, ["item_type": 3, "group_action_type": 1])
        lab.message(1, nil, from: lena, ["item_type": 4])
        let all = try messages()
        #expect(all.dropFirst().map(\.content) == [.renamed("Boat"), .renamed(nil), .added(ola), .removed(ola), .left, .photoChanged])
    }

    // MARK: Reactions

    @Test func reactionsBelongToTheirText() throws {
        lab.chat(1, [sam, lena], group: "chat9")
        lab.message(1, "dinner?", from: sam)
        lab.message(1, "yes")
        lab.react(1, to: 1, 2001, from: lena)
        lab.react(1, to: 1, 2000)
        lab.react(1, to: 2, 2006, from: sam, emoji: "🎉", part: "bp:")
        let all = try messages()
        #expect(all.map(\.text) == ["dinner?", "yes"])
        #expect(all[0].reactions == [.init(kind: .like, sender: lena), .init(kind: .love, sender: nil)])
        #expect(all[1].reactions == [.init(kind: .emoji("🎉"), sender: sam)])
    }

    @Test func eachPersonHasOneReactionAndCanTakeItBack() throws {
        lab.chat(1, [sam])
        lab.message(1, "a")
        lab.react(1, to: 1, 2000, from: sam)
        lab.react(1, to: 1, 2003, from: sam)
        #expect(try messages()[0].reactions == [.init(kind: .laugh, sender: sam)])
        lab.react(1, to: 1, 3003, from: sam)
        #expect(try messages()[0].reactions.isEmpty)
    }

    // MARK: Attachments

    @Test func attachments() throws {
        lab.chat(1, [sam])
        let first = lab.message(1, "\u{FFFC}look", from: sam)
        lab.attach(first, 1, "IMG_1.HEIC", uti: "public.heic", path: lab.file.path)
        lab.attach(first, 2, "plan.pdf", uti: "com.adobe.pdf", path: "~/Library/Messages/Attachments/none.pdf")
        lab.attach(first, 3, "preview.plugin", uti: "public.data", path: nil, hidden: true)
        let second = lab.message(1, "\u{FFFC}", from: sam)
        lab.attach(second, 4, "clip.mov", uti: "com.apple.quicktime-movie", path: nil)
        let all = try messages()
        #expect(all[0].text == "look" && all[0].attachments.map(\.name) == ["IMG_1.HEIC", "plan.pdf"])
        #expect(all[0].attachments.map(\.kind) == [.picture, .file] && all[0].attachments.map(\.isHere) == [true, false])
        #expect(all[0].attachments[1].path?.hasPrefix("/Users/") == true)
        #expect(all[1].content == .text && all[1].attachments.map(\.kind) == [.video])
        #expect(try conversations()[0].last?.text == "Video")
    }

    // MARK: New texts

    @Test func whatIsNew() throws {
        lab.chat(1, [sam])
        lab.chat(2, [lena], filtered: 2)
        lab.message(1, "before", from: sam, ["is_read": 0])
        let reader = try lab.reader(), start = try reader.newest()
        #expect(try reader.incoming(after: start).isEmpty)
        lab.message(1, "mine")
        lab.message(1, "now", from: sam, ["is_read": 0])
        lab.message(1, "read already", from: sam)
        lab.react(1, to: 2, 2000, from: sam)
        lab.message(2, "junk", from: lena, ["is_read": 0])
        lab.message(1, "spam", from: sam, ["is_read": 0, "is_spam": 1])
        lab.message(1, nil, from: sam, ["is_read": 0, "item_type": 1])
        let new = try reader.incoming(after: start)
        #expect(new.map(\.message.text) == ["now"])
        #expect(new.first?.conversation.id == (try reader.conversations().first?.id))
    }

    // MARK: Other systems

    @Test func anOlderMacOSWorksToo() throws {
        let lab = FakeMessages(old: true)
        lab.chat(1, [sam])
        lab.message(1, "a", from: sam)
        lab.react(1, to: 1, 2000)
        let reader = try lab.reader(), chat = try reader.conversations()[0]
        #expect(try reader.messages(in: chat, limit: 10).messages[0].reactions == [.init(kind: .love, sender: nil)])
    }

    @Test func anUnknownFormatIsSaid() {
        let file = TestDatabase("create table message (a);")
        #expect(throws: AppleDatabaseError.unknownFormat) { try MessagesReader(path: file.path) }
    }

    @Test func datesInSeconds() throws {
        lab.chat(1, [sam])
        lab.message(1, "a", from: sam, ["date": 400_000_000])
        #expect(try messages()[0].date == Date(timeIntervalSinceReferenceDate: 400_000_000))
    }
}
