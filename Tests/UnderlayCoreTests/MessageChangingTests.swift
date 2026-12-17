import Foundation
import Testing
@testable import UnderlayCore

private let sam = "+15550100001"

/// Changes the made-up database as Messages would, unless it is told to fail.
private actor FakeChanger: MessageChanging {
    private(set) var reactions: [(kind: MessageReaction.Kind, id: String)] = []
    private(set) var edits: [(id: String, text: String)] = []
    private(set) var replies: [(id: String, text: String)] = []
    private(set) var alerts: [(hidden: Bool, id: String)] = []
    private var error: MessageChangeError?
    private var onChange: (@Sendable () -> Void)?

    func prepare(_ error: MessageChangeError? = nil, _ onChange: (@Sendable () -> Void)? = nil) {
        self.error = error
        self.onChange = onChange
    }

    func react(_ kind: MessageReaction.Kind, to place: MessagePlace) async throws(MessageChangeError) {
        reactions.append((kind, place.id))
        if let error { throw error }
        onChange?()
    }

    func edit(_ place: MessagePlace, to text: String) async throws(MessageChangeError) {
        edits.append((place.id, text))
        if let error { throw error }
        onChange?()
    }

    func reply(_ text: String, to place: MessagePlace) async throws(MessageChangeError) {
        replies.append((place.id, text))
        if let error { throw error }
        onChange?()
    }

    func setAlerts(hidden: Bool, showing place: MessagePlace) async throws(MessageChangeError) {
        alerts.append((hidden, place.id))
        if let error { throw error }
        onChange?()
        // Only the first time, as the undo of a wrong one must not do it again.
        onChange = nil
    }
}

@MainActor @Suite struct MessageChangingTests {
    private let lab = FakeMessages()
    private let changer = FakeChanger()
    private let model: MessagesModel

    init() async {
        let demo = DemoMessages(now: .now)
        model = MessagesModel(source: lab.source(), sender: demo, changer: changer, pause: .milliseconds(10), patience: .milliseconds(80))
        lab.chat(1, [sam])
        let now = Int(Date.now.timeIntervalSinceReferenceDate) * 1_000_000_000
        lab.message(1, "hello", from: sam)
        lab.message(1, "on my way", ["date": now])
        await model.look()
        model.open("person/\(sam)")
        while model.messages == nil { await Task.yield() }
    }

    private func message(_ id: String) -> ChatMessage { model.messages!.first { $0.id == id }! }

    @Test func reactsAndTakesBack() async {
        await changer.prepare { [lab] in lab.react(1, to: 1, 2000) }
        await model.change(to: .love, "M1")
        #expect(message("M1").myReaction == .love && model.changeProblem == nil && model.changing == nil)
        await changer.prepare { [lab] in lab.react(1, to: 1, 3000) }
        await model.change(to: .love, "M1")
        #expect(message("M1").myReaction == nil && model.changeProblem == nil)
        #expect(await changer.reactions.map(\.id) == ["M1", "M1"])
    }

    @Test func replacesAReaction() async {
        lab.react(1, to: 1, 2000)
        await model.look()
        await changer.prepare { [lab] in lab.react(1, to: 1, 2001) }
        await model.change(to: .like, "M1")
        #expect(message("M1").myReaction == .like && model.changeProblem == nil)
    }

    @Test func saysWhenItFailed() async {
        await changer.prepare(.notFound)
        await model.change(to: .like, "M1")
        #expect(model.changeProblem == .notFound && model.changing == nil)
        // Messages took it, but it never shows up.
        await changer.prepare()
        await model.change(to: .like, "M1")
        #expect(model.changeProblem == .unconfirmed && model.changing == nil)
        model.dismissProblem()
        #expect(model.changeProblem == nil)
    }

    @Test func edits() async {
        model.edit("M2")
        #expect(model.editing == "M2" && model.editedText == "on my way")
        model.editedText = " on my way! "
        await changer.prepare { [lab] in lab.file.run("update message set text = 'on my way!', date_edited = 5 where ROWID = 2") }
        await model.sendEdit()
        #expect(await changer.edits.map(\.text) == ["on my way!"])
        #expect(message("M2").text == "on my way!" && message("M2").isEdited && model.editing == nil)
    }

    @Test func aFailedEditStaysOpen() async {
        model.edit("M2")
        model.editedText = "later"
        await changer.prepare(.failed)
        await model.sendEdit()
        #expect(model.editing == "M2" && model.editedText == "later" && model.changeProblem == .failed)
    }

    @Test func editsWithoutAChangeOrTextAreNotSent() async {
        model.edit("M2")
        await model.sendEdit()
        #expect(model.editing == nil)
        model.edit("M2")
        model.editedText = "  "
        await model.sendEdit()
        #expect(await changer.edits.isEmpty)
    }

    @Test func reactsWithAnyEmoji() async {
        await changer.prepare { [lab] in lab.react(1, to: 1, 2006, emoji: "🫠") }
        await model.change(to: .emoji("🫠"), "M1")
        #expect(message("M1").myReaction == .emoji("🫠") && model.changeProblem == nil)
        #expect(await changer.reactions.map(\.kind) == [.emoji("🫠")])
        // The same one again takes it back.
        await changer.prepare { [lab] in lab.react(1, to: 1, 3006, emoji: "🫠") }
        await model.change(to: .emoji("🫠"), "M1")
        #expect(message("M1").myReaction == nil && model.changeProblem == nil)
    }

    // MARK: Replies

    @Test func replies() async {
        model.reply(to: "M1")
        #expect(model.replyingTo == "M1" && model.replyTarget?.text == "hello")
        model.draft = " sure, see you "
        #expect(model.canSend)
        await changer.prepare { [lab] in lab.message(1, "sure, see you", ["thread_originator_guid": "M1"]) }
        await model.sendDraft()
        #expect(await changer.replies.map { "\($0.id) \($0.text)" } == ["M1 sure, see you"])
        #expect(model.replyingTo == nil && model.draft.isEmpty && model.openOutgoing.isEmpty && model.changeProblem == nil && model.changing == nil)
        let sent = model.messages!.first { $0.text == "sure, see you" }
        #expect(sent?.reply?.id == "M1" && sent?.reply?.text == "hello")
    }

    @Test func aReplyThatWasNotSentIsWrittenAgain() async {
        model.reply(to: "M1")
        model.draft = "sure"
        await changer.prepare(.busy)
        await model.sendDraft()
        #expect(model.changeProblem == .busy && model.replyingTo == "M1" && model.draft == "sure" && model.openOutgoing.isEmpty && model.changing == nil)
    }

    @Test func aReplyThatMayHaveGoneIsNotWrittenAgain() async {
        model.reply(to: "M1")
        model.draft = "sure"
        await changer.prepare(.unconfirmed)
        await model.sendDraft()
        #expect(model.draft.isEmpty && model.replyingTo == nil)
        #expect(model.openOutgoing.map(\.isUnconfirmed) == [true] && model.openOutgoing.first?.reply?.id == "M1")
    }

    @Test func saysWhenMessagesSentItOutsideTheThread() async {
        model.reply(to: "M1")
        model.draft = "sure"
        await changer.prepare { [lab] in lab.message(1, "sure") }
        await model.sendDraft()
        #expect(model.changeProblem == .notThreaded && model.openOutgoing.isEmpty)
    }

    @Test func aReplyIsOnlyText() async throws {
        let file = FileManager.default.temporaryDirectory.appending(path: "underlay-reply-\(UUID().uuidString).txt")
        try Data("x".utf8).write(to: file)
        defer { try? FileManager.default.removeItem(at: file) }
        model.attach([file])
        model.reply(to: "M1")
        // A file alone is no reply.
        #expect(!model.canSend)
        model.draft = "this one"
        await changer.prepare { [lab] in lab.message(1, "this one", ["thread_originator_guid": "M1"]) }
        await model.sendDraft()
        #expect(model.draftFiles == [file] && model.changeProblem == nil)
    }

    @Test func whatCanBeRepliedTo() async {
        lab.message(1, "by SMS", ["service": "SMS"])
        await model.look()
        let sms = model.messages!.first { $0.text == "by SMS" }!.id
        model.reply(to: sms)
        #expect(model.replyingTo == nil)
        model.reply(to: "M2")
        model.edit("M2")
        // Editing ends it, and so does another conversation.
        #expect(model.replyingTo == nil)
        model.reply(to: "M1")
        model.open(nil)
        #expect(model.replyingTo == nil)
    }

    @Test func whatCanBeChanged() async {
        #expect(model.canReact(to: message("M1")) && model.canReact(to: message("M2")))
        // Only one's own, and only for a quarter of an hour, as in Messages.
        #expect(!model.canEdit(message("M1")) && model.canEdit(message("M2")))
        #expect(!model.canEdit(message("M2"), now: .now.addingTimeInterval(15 * 60 + 2)))
        // A reaction to an SMS would go out as a text.
        lab.message(1, "by SMS", ["service": "SMS"])
        lab.message(1, nil, ["date_retracted": 5])
        await model.look()
        #expect(model.messages!.filter(model.canReact).map(\.id) == ["M1", "M2"])
        let without = MessagesModel(source: lab.source(), sender: DemoMessages(now: .now))
        #expect(!without.canReact(to: message("M1")))
    }
}

@Suite struct MessagePlaceTests {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        return calendar
    }

    /// 19:17 and then a minute later each.
    private func place(_ index: Int, _ texts: [(String, mine: Bool)]) -> MessagePlace {
        let start = Date(timeIntervalSince1970: 19 * 3600 + 17 * 60)
        let messages = texts.enumerated().map { number, text in
            ChatMessage(id: "\(number)", row: number, content: .text, text: text.0, sender: text.mine ? nil : sam, date: start.addingTimeInterval(60 * Double(number)),
                        isIMessage: true, state: .sent, isEdited: false)
        }
        return MessagePlace("\(index)", in: messages)!
    }

    private func seen(_ text: String, mine: Bool = true, _ time: String = "19:17") -> MessagePlace.Seen {
        .init(text: text, label: "\(mine ? "Your iMessage" : "Sam"), \(text), \(time)")
    }

    @Test func findsIt() {
        let place = place(1, [("hi", false), ("ok", true), ("bye", true)])
        #expect(place.find(in: [seen("hi", mine: false), seen("ok", "19:18"), seen("bye", "19:19")], calendar: calendar) == 1)
        #expect(place.find(in: [seen("ok", "7:18\u{202F}PM"), seen("bye", "7:19\u{202F}PM")], calendar: calendar) == 0)
    }

    @Test func neverTheWrongOne() {
        let place = place(1, [("hi", false), ("ok", true), ("bye", true)])
        // Another sender, another time, other neighbors, or two that fit.
        #expect(place.find(in: [seen("hi", mine: false), seen("ok", mine: false, "19:18")], calendar: calendar) == nil)
        #expect(place.find(in: [seen("hi", mine: false), seen("ok", "19:20")], calendar: calendar) == nil)
        #expect(place.find(in: [seen("what", mine: false), seen("ok", "19:18"), seen("no", "19:19")], calendar: calendar) == nil)
        #expect(place.find(in: [seen("ok", "19:18"), seen("bye"), seen("hi", mine: false), seen("ok", "19:18")], calendar: calendar) == nil)
        #expect(place.find(in: [], calendar: calendar) == nil)
    }

    @Test func theOnlyTextThereIs() {
        #expect(place(0, [("hi", true)]).find(in: [seen("hi")], calendar: calendar) == 0)
    }
}

@MainActor @Suite struct PinnedConversationTests {
    private let lab = FakeMessages()
    private let list = FileManager.default.temporaryDirectory.appending(path: "underlay-pins-\(UUID().uuidString).plist")

    private func pin(_ ids: [String]) throws {
        try PropertyListSerialization.data(fromPropertyList: ["pD": ["pP": ids, "pV": 2]], format: .binary, options: 0).write(to: list)
    }

    @Test func pinnedOnesAreFirstInTheirOrder() async throws {
        defer { try? FileManager.default.removeItem(at: list) }
        lab.chat(1, [sam]); lab.chat(2, [sam, "+15550100002"], group: "chat9", name: "Boat"); lab.chat(3, ["+15550100003"]); lab.chat(4, ["+15550100004"])
        for chat in 1...4 { lab.message(chat, "text \(chat)") }
        let model = MessagesModel(source: MessagesFile(path: lab.file.path, mutedList: list, pinnedList: list), sender: DemoMessages(now: .now))
        await model.look()
        #expect(model.pinned.isEmpty && model.unpinned.count == 4)
        try pin(["chat9", sam, "gone"])
        // Noticed although no text arrived.
        await model.look()
        #expect(model.pinned.map(\.id) == ["group/G-chat9", "person/\(sam)"])
        #expect(model.unpinned.map(\.id) == ["person/+15550100004", "person/+15550100003"])
        // The keys follow what is on screen.
        model.move(1)
        #expect(model.openID == "group/G-chat9")
        model.move(2)
        #expect(model.openID == "person/+15550100004")
    }
}

/// Hiding alerts in Messages: the fake writes Messages' list of muted conversations, as Messages would.
@MainActor @Suite struct MutingTests {
    private let lab = FakeMessages()
    private let changer = FakeChanger()
    private let list = FileManager.default.temporaryDirectory.appending(path: "underlay-muted-\(UUID().uuidString).plist")
    private let model: MessagesModel
    private let samID = "person/\(sam)", lenaID = "person/+15550100002"

    init() async {
        model = MessagesModel(source: MessagesFile(path: lab.file.path, mutedList: list), sender: DemoMessages(now: .now), changer: changer,
                              pause: .milliseconds(10), patience: .milliseconds(80))
        lab.chat(1, [sam])
        lab.chat(2, ["+15550100002"])
        lab.message(1, "hello", from: sam)
        lab.message(1, "see you", from: sam)
        lab.message(2, "hi Lena")
        await model.look()
    }

    private func muted(_ ids: [String]) -> @Sendable () -> Void {
        { [list] in
            let until = Dictionary(uniqueKeysWithValues: ids.map { ($0, 64_092_211_200.0) })
            try! PropertyListSerialization.data(fromPropertyList: ["CKDNDListKey": until], format: .binary, options: 0).write(to: list)
        }
    }

    private func isMuted(_ id: String) -> Bool { model.conversations.first { $0.id == id }!.isMuted }

    @Test func hidesAndShowsAlerts() async {
        defer { try? FileManager.default.removeItem(at: list) }
        #expect(model.canMute && !isMuted(samID))
        await changer.prepare(nil, muted(["U-1"]))
        await model.changeAlerts(hidden: true, samID)
        #expect(isMuted(samID) && !isMuted(lenaID) && model.changeProblem == nil && model.muting == nil)
        // Messages is shown the conversation's newest text, which tells it apart from the others.
        #expect(await changer.alerts.map(\.id) == ["M2"])
        #expect(model.openID == samID)
        await changer.prepare(nil, muted([]))
        await model.changeAlerts(hidden: false, samID)
        #expect(!isMuted(samID) && model.changeProblem == nil)
        #expect(await changer.alerts.map(\.hidden) == [true, false])
    }

    @Test func nothingToDoIfItIsSoAlready() async {
        await model.changeAlerts(hidden: false, samID)
        #expect(await changer.alerts.isEmpty)
    }

    @Test func saysWhenItFailed() async {
        defer { try? FileManager.default.removeItem(at: list) }
        await changer.prepare(.notOffered)
        await model.changeAlerts(hidden: true, samID)
        #expect(model.changeProblem == .notOffered && model.muting == nil)
        // Messages took it, but its list never says so.
        await changer.prepare()
        await model.changeAlerts(hidden: true, samID)
        #expect(model.changeProblem == .unconfirmed && !isMuted(samID))
    }

    @Test func theWrongConversationIsPutBack() async {
        defer { try? FileManager.default.removeItem(at: list) }
        // Messages muted Lena instead; showing Lena's newest text puts that back.
        await changer.prepare(nil, muted(["U-2"]))
        await model.changeAlerts(hidden: true, samID)
        #expect(model.changeProblem == .notFound)
        #expect(await changer.alerts.map { "\($0.hidden) \($0.id)" } == ["true M2", "false M3"])
    }

    @Test func aConversationWithoutTextIsLeftAlone() async {
        lab.chat(3, ["+15550100003"])
        lab.message(3, nil, from: "+15550100003", ["date_retracted": 5])
        await model.look()
        await model.changeAlerts(hidden: true, "person/+15550100003")
        let alerts = await changer.alerts
        #expect(model.changeProblem == .notFound && alerts.isEmpty)
    }
}
