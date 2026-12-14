import Foundation
import Testing
@testable import UnderlayCore

/// Sends nothing, and by default lets the text appear in the made-up database.
private actor FakeSender: MessageSending {
    private(set) var sent: [(text: String, chat: String)] = []
    private var error: MessageSendingError?
    private var onSend: (@Sendable (String) -> Void)?

    func prepare(_ error: MessageSendingError? = nil, _ onSend: (@Sendable (String) -> Void)? = nil) {
        self.error = error
        self.onSend = onSend
    }

    func send(_ text: String, to chatGUID: String) async throws(MessageSendingError) {
        sent.append((text, chatGUID))
        onSend?(text)
        if let error { throw error }
    }

    func send(_ file: URL, to chatGUID: String) async throws(MessageSendingError) { try await send("file " + file.lastPathComponent, to: chatGUID) }
}

extension FakeMessages: @unchecked Sendable {
    func source(muted: URL = URL(filePath: "/tmp/underlay-none.plist")) -> MessagesFile { MessagesFile(path: file.path, mutedList: muted) }
}

private let sam = "+15550100001", lena = "+15550100002"

@MainActor @Suite struct MessagesModelTests {
    private let lab = FakeMessages()
    private let sender = FakeSender()
    private let model: MessagesModel

    init() {
        model = MessagesModel(source: lab.source(), sender: sender, pause: .milliseconds(10), patience: .milliseconds(80))
        lab.chat(1, [sam])
        lab.chat(2, [sam, lena], group: "chat9", name: "Boat")
        lab.message(1, "hello", from: sam, ["is_read": 0])
        lab.message(2, "ahoy", from: lena)
    }

    private var samID: String { "person/\(sam)" }

    private func openSam() async {
        await model.look()
        model.open(samID)
        while model.messages == nil { await Task.yield() }
    }

    @Test func readsAndFollowsChanges() async {
        #expect(model.status == .loading)
        await openSam()
        #expect(model.status == .ready && model.conversations.count == 2 && model.messages?.map(\.text) == ["hello"])
        lab.message(1, "again", from: sam)
        await model.look()
        #expect(model.messages?.map(\.text) == ["hello", "again"] && model.conversations[0].id == samID)
    }

    @Test func saysWhatIsWrongAndRecovers() async {
        chmod(lab.file.path, 0)
        await model.look()
        #expect(model.status == .unavailable(.notPermitted))
        chmod(lab.file.path, 0o600)
        await model.look()
        #expect(model.status == .ready)
    }

    @Test func search() async {
        await model.look()
        model.names = ContactNames([.init(name: "Sam Reed", addresses: [sam]), .init(name: "Léna Vogt", addresses: [lena])])
        #expect(model.shown.count == 2)
        model.search = "lena"
        #expect(model.shown.map { model.title($0) } == ["Boat"])
        model.search = "sam re"
        #expect(model.shown.count == 2)
        model.search = "0100002"
        #expect(model.shown.count == 1)
    }

    @Test func titles() async {
        let names = ContactNames([.init(name: "Sam Reed", addresses: [sam])])
        lab.file.run("update chat set display_name = null")
        await model.look()
        #expect(model.conversations.map { $0.title(names) } == ["Sam and +1 (555) 010-0002", "Sam Reed"])
    }

    @Test func unreadUntilLookedAtHere() async {
        await model.look()
        #expect(model.unread(model.conversations[1]) == 1)
        model.run()
        model.open(samID)
        #expect(model.unread(model.open!) == 0)
        model.stop()
        lab.message(1, "new", from: sam, ["is_read": 0])
        await model.look()
        #expect(model.unread(model.open!) == 2) // not on screen
    }

    @Test func draftsStayWithTheirConversation() async {
        await openSam()
        model.draft = "for Sam"
        model.open("group/G-chat9")
        #expect(model.draft == "" && !model.canSend)
        model.open(samID)
        #expect(model.draft == "for Sam" && model.hasDrafts)
    }

    @Test func sends() async {
        await openSam()
        await sender.prepare { [lab] text in _ = lab.message(1, text) }
        model.draft = "  on my way\n"
        await model.sendDraft()
        let sent = await sender.sent
        #expect(sent.map(\.text) == ["on my way"] && sent.map(\.chat) == ["any;-;\(sam)"])
        #expect(model.draft == "" && model.outgoing.isEmpty && model.problem == nil)
        #expect(model.messages?.map(\.text) == ["hello", "on my way"])
    }

    private func file(_ name: String) throws -> URL {
        let folder = URL.temporaryDirectory.appending(path: "underlay-test-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data("x".utf8).write(to: folder.appending(path: name))
        return folder.appending(path: name)
    }

    @Test func sendsFilesAndThenTheText() async throws {
        await openSam()
        await sender.prepare { [lab] text in
            let id = lab.message(1, text.hasPrefix("file") ? "\u{FFFC}" : text)
            if text.hasPrefix("file") { lab.attach(id, id, String(text.dropFirst(5)), uti: "public.png", path: nil) }
        }
        let one = try file("one.png"), two = try file("two.pdf")
        model.attach([one, two, one])
        model.attach([two])
        #expect(model.draftFiles == [one, two] && model.canSend && model.hasDrafts)
        model.draft = "here"
        await model.sendDraft()
        #expect(await sender.sent.map(\.text) == ["file one.png", "file two.pdf", "here"])
        #expect(model.outgoing.isEmpty && model.draftFiles.isEmpty && !model.hasDrafts)
        #expect(model.messages?.suffix(3).map(\.attachments.count) == [1, 1, 0])
    }

    @Test func aRefusedFileComesBackWithTheRest() async throws {
        await openSam()
        await sender.prepare(.noFile)
        let one = try file("one.png"), two = try file("two.png")
        model.attach([one, two])
        model.draft = "here"
        await model.sendDraft()
        #expect(await sender.sent.count == 1)
        #expect(model.draftFiles == [one, two] && model.draft == "here" && model.problem == .noFile && model.outgoing.isEmpty)
        model.detach(one)
        model.detach(two)
        #expect(model.draftFiles.isEmpty)
    }

    @Test func whatCannotBeAttached() async throws {
        await openSam()
        let good = try file("a.txt")
        model.attach([good.deletingLastPathComponent(), URL(filePath: "/nowhere/b.txt"), good])
        #expect(model.draftFiles == [good] && model.fileProblem?.contains("folder") == true && model.fileProblem?.contains("b.txt") == true)
        let link = good.deletingLastPathComponent().appending(path: "link")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: good.deletingLastPathComponent())
        model.attach([link])
        #expect(model.draftFiles == [good] && model.fileProblem?.contains("folder") == true)
        model.open("group/G-chat9")
        #expect(model.draftFiles.isEmpty && model.fileProblem == nil)
    }

    @Test func emptyTextsAreNotSent() async {
        await openSam()
        model.draft = " \n"
        await model.sendDraft()
        #expect(await sender.sent.isEmpty)
    }

    @Test func aRefusedTextComesBack() async {
        await openSam()
        await sender.prepare(.notPermitted)
        model.draft = "on my way"
        await model.sendDraft()
        #expect(model.draft == "on my way" && model.outgoing.isEmpty && model.problem == .notPermitted)
    }

    @Test func withoutAnAnswerItIsNotSentTwice() async {
        await openSam()
        await sender.prepare(.noAnswer)
        model.draft = "on my way"
        await model.sendDraft()
        #expect(model.draft == "" && model.problem == nil)
        #expect(model.openOutgoing.map(\.isUnconfirmed) == [true])
        #expect(await sender.sent.count == 1)
        // It turns up after all.
        lab.message(1, "on my way")
        await model.look()
        #expect(model.outgoing.isEmpty)
    }

    @Test func anOlderEqualTextConfirmsNothing() async {
        lab.message(1, "ok")
        await openSam()
        model.draft = "ok"
        await model.sendDraft()
        #expect(model.openOutgoing.map(\.isUnconfirmed) == [true])
        model.dismiss(model.outgoing[0].id)
        #expect(model.outgoing.isEmpty)
    }

    @Test func twoEqualTextsNeedTwoMessages() async {
        await openSam()
        for _ in 0..<2 {
            model.draft = "ok"
            await model.sendDraft()
        }
        #expect(model.outgoing.count == 2)
        lab.message(1, "ok")
        await model.look()
        #expect(model.outgoing.count == 1)
    }

    @Test func olderPages() async {
        for number in 1...100 { lab.message(1, "\(number)") }
        await openSam()
        #expect(model.messages?.count == MessagesModel.pageSize && model.hasMore)
        model.loadMore()
        while model.hasMore { await Task.yield() }
        #expect(model.messages?.count == 101)
    }

    @Test func movingThroughTheList() async {
        await model.look()
        model.move(1)
        #expect(model.openID == "group/G-chat9")
        model.move(1); model.move(1)
        #expect(model.openID == samID)
        model.move(-1)
        #expect(model.openID == "group/G-chat9")
    }

    @Test func theEvent() {
        let event = MessagesAppEvents.send("Hi", to: "any;-;x", target: .init(bundleIdentifier: MessagesAppEvents.bundleID))
        #expect(event.eventClass == fourCharCode("icht") && event.eventID == fourCharCode("send"))
        #expect(event.paramDescriptor(forKeyword: fourCharCode("----"))?.stringValue == "Hi")
        let chat = event.paramDescriptor(forKeyword: fourCharCode("TO  "))
        #expect(chat?.descriptorType == fourCharCode("obj "))
        let file = MessagesAppEvents.send(URL(filePath: "/tmp/a.png"), to: "any;-;x", target: .init(bundleIdentifier: MessagesAppEvents.bundleID))
        #expect(file.paramDescriptor(forKeyword: fourCharCode("----"))?.fileURLValue?.lastPathComponent == "a.png")
        #expect(chat?.forKeyword(fourCharCode("seld"))?.stringValue == "any;-;x" && chat?.forKeyword(fourCharCode("want"))?.typeCodeValue == fourCharCode("imct"))
    }
}

@MainActor @Suite struct MessagesWatchTests {
    @MainActor private final class Posted { var notices: [Notice] = [] }

    private let lab = FakeMessages()
    private let posted = Posted()
    private let defaults = freshSuite()
    private var names = ContactNames([.init(name: "Sam Reed", addresses: [sam])])

    init() {
        lab.chat(1, [sam])
        lab.chat(2, [sam, lena], group: "chat9", name: "Boat")
        lab.message(1, "before", from: sam, ["is_read": 0])
    }

    /// The made-up clock stands just before the next text.
    private func watch(muted: URL = URL(filePath: "/tmp/underlay-none.plist")) -> MessagesWatch {
        let start = Date(timeIntervalSinceReferenceDate: Double(lab.date))
        return MessagesWatch(source: lab.source(muted: muted), names: { [names] in names }, defaults: defaults, now: { start }, post: { [posted] in posted.notices.append($0) })
    }

    private func new(_ chat: Int, _ text: String, from sender: String = sam, _ more: [String: Any] = [:]) {
        lab.message(chat, text, from: sender, ["is_read": 0].merging(more) { $1 })
    }

    @Test func eachNewTextOnce() async {
        let watch = watch()
        await watch.check()
        #expect(posted.notices.isEmpty)
        new(1, "now")
        new(2, "ahoy", from: lena)
        await watch.check(); await watch.check()
        new(1, "more")
        await watch.check()
        #expect(posted.notices.map(\.title) == ["Sam Reed", "+1 (555) 010-0002 · Boat", "Sam Reed"])
        #expect(posted.notices.map(\.body) == ["now", "ahoy", "more"])
        #expect(posted.notices[0].target == .panel(.messages, item: "person/\(sam)") && posted.notices[0].kind == .messages)
    }

    @Test func aTextThatIsCompleteLater() async {
        let watch = watch()
        await watch.check()
        new(1, "slow", ["is_finished": 0])
        await watch.check()
        new(1, "fast")
        await watch.check()
        lab.file.run("update message set is_finished = 1")
        await watch.check()
        #expect(posted.notices.map(\.body) == ["fast", "slow"])
    }

    @Test func oldTextsFromAnotherDevice() async {
        let watch = watch()
        await watch.check()
        new(1, "last week", ["date": 700_000_000_000_000_000])
        await watch.check()
        #expect(posted.notices.isEmpty)
    }

    @Test func mutedOnes() async throws {
        let list = FileManager.default.temporaryDirectory.appending(path: "underlay-muted-\(UUID().uuidString).plist")
        defer { try? FileManager.default.removeItem(at: list) }
        try PropertyListSerialization.data(fromPropertyList: ["CKDNDListKey": ["G-chat9": 64_092_211_200.0, "U-1": 5.0]], format: .binary, options: 0).write(to: list)
        let watch = watch(muted: list)
        await watch.check()
        new(2, "quiet"); new(1, "loud")
        await watch.check()
        #expect(posted.notices.map(\.body) == ["loud"])
    }

    @Test func manyAtOnceAreOne() async {
        let watch = watch()
        await watch.check()
        for number in 1...5 { new(1, "\(number)") }
        new(2, "ahoy")
        await watch.check()
        #expect(posted.notices.map(\.body) == ["5 new messages", "ahoy"])
    }

    @Test func saysOnceThatItStopped() async {
        let watch = watch()
        await watch.check()
        // Opened again, it can't be read.
        let gone = self.watch()
        chmod(lab.file.path, 0)
        await gone.check(); await gone.check()
        #expect(gone.problem == .notPermitted)
        #expect(posted.notices.map(\.title) == ["Message alerts have stopped"])
        await self.watch().check()
        #expect(posted.notices.count == 1)
        chmod(lab.file.path, 0o600)
        await gone.check()
        #expect(gone.problem == nil)
    }

    @Test func aUserWhoNeverAllowedItIsNotBothered() async {
        chmod(lab.file.path, 0)
        await watch().check()
        #expect(posted.notices.isEmpty)
        chmod(lab.file.path, 0o600)
    }
}

@Suite struct DemoMessagesTests {
    @MainActor @Test func answers() async throws {
        let demo = DemoMessages(now: .now), model = MessagesModel(source: demo, sender: demo, pause: .milliseconds(20))
        await model.look()
        #expect(model.conversations.count == 4 && model.conversations[0].last?.text.isEmpty == false)
        model.open("demo/sam")
        model.draft = "Hi"
        await model.sendDraft()
        #expect(model.messages?.last?.text == "Hi" && model.outgoing.isEmpty)
    }
}
