import Foundation
import Testing
@testable import UnderlayCore

/// A temporary journal folder, a clock that stands still, and a Trash of its own.
@MainActor private final class JournalLab {
    let root: String
    let trashed: String
    var now = nycDate(2026, 12, 12, 20, 0)
    var zone = Calendar.nyc.timeZone
    /// Makes every write fail while set.
    var writeProblem: NotesProblem?
    var writes = 0
    var trashError: (any Error)?

    init() throws {
        let url = FileManager.default.temporaryDirectory.appending(path: "journal-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: url.appending(path: "Trash"), withIntermediateDirectories: true)
        root = NotesFileIO.realPath(url.path(percentEncoded: false))
        trashed = root + "/Trash"
    }

    deinit {
        chmod(root, 0o700)
        chmod(root + "/Journal", 0o700)
        try? FileManager.default.removeItem(atPath: root)
    }

    var folder: String { root + "/Journal" }

    /// Nothing happens by itself unless a test shortens these.
    func makeStore(_ timing: JournalTiming = JournalTiming(saveDelay: .seconds(3600), longestSaveDelay: .seconds(3600),
                                                           retryDelay: .seconds(3600), typingPause: .seconds(600))) -> JournalStore {
        JournalStore(folder: JournalFolder(path: folder), timing: timing, now: { self.now }, timeZone: { self.zone },
                     trash: { url in
                         if let error = self.trashError { throw error }
                         try FileManager.default.moveItem(atPath: url.path(percentEncoded: false),
                                                          toPath: self.trashed + "/" + url.lastPathComponent)
                     },
                     write: { path, data throws(NotesProblem) in
                         self.writes += 1
                         if let problem = self.writeProblem { throw problem }
                         try JournalFolder.write(path, data)
                     })
    }

    func put(_ text: String, _ name: String) throws { try put(Data(text.utf8), name) }

    func put(_ data: Data, _ name: String) throws {
        try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
        try data.write(to: URL(filePath: folder + "/" + name))
    }

    func read(_ name: String) -> String? { data(name).map { String(decoding: $0, as: UTF8.self) } }
    func data(_ name: String) -> Data? { FileManager.default.contents(atPath: folder + "/" + name) }
    var names: [String] { ((try? FileManager.default.contentsOfDirectory(atPath: folder)) ?? []).sorted() }
    var trashNames: [String] { ((try? FileManager.default.contentsOfDirectory(atPath: trashed)) ?? []).sorted() }

    func mode(_ path: String) -> Int? {
        (try? FileManager.default.attributesOfItem(atPath: path)[.posixPermissions] as? NSNumber)?.intValue
    }
}

private func day(_ name: String) -> JournalDay { JournalDay(name: name)! }

@MainActor @Suite struct JournalStoreTests {
    private let lab: JournalLab
    private let today = "2026-12-12.md"

    init() throws { lab = try JournalLab() }

    private func eventually(_ what: Comment, _ condition: () -> Bool, sourceLocation: SourceLocation = #_sourceLocation) async {
        for _ in 0..<1000 {
            if condition() { return }
            try? await Task.sleep(for: .milliseconds(10))
        }
        Issue.record("never happened: \(what)", sourceLocation: sourceLocation)
    }

    // MARK: Reading

    @Test func startsOnTodayAndWritesNothingByLooking() {
        let store = lab.makeStore()
        store.appear()
        #expect(store.day == day("2026-12-12") && store.today == store.day)
        #expect(store.text == "" && store.days.isEmpty)
        store.show(day("2026-12-13"))
        store.disappear()
        #expect(!FileManager.default.fileExists(atPath: lab.folder))
    }

    @Test func showsTheEntryAndListsOnlyDays() throws {
        try lab.put("Hello\n", today)
        try lab.put("old", "2026-12-01.md")
        for other in ["2026-12-02 (conflict 1).md", "2026-02-30.md", "ideas.md", "2026-12-03.txt", ".2026-12-04.md"] {
            try lab.put("x", other)
        }
        try FileManager.default.createDirectory(atPath: lab.folder + "/2026-12-05.md", withIntermediateDirectories: true)
        let store = lab.makeStore()
        store.appear()
        #expect(store.text == "Hello\n")
        #expect(store.days == [day("2026-12-01"), day("2026-12-12")])
        store.show(day("2026-12-01"))
        #expect(store.text == "old")
    }

    @Test func readingTakesTheBytesAsTheyAre() throws {
        let text = "\u{FEFF}cafe\u{301}\r\nline\u{0}\n"
        try lab.put(text, today)
        let store = lab.makeStore()
        store.appear()
        #expect(Data(store.text.utf8) == Data(text.utf8))
        store.setText(store.text + "x")
        store.saveNow()
        #expect(lab.data(today) == Data((text + "x").utf8))
    }

    // MARK: Saving

    @Test func savesExactlyWhatWasTyped() throws {
        let store = lab.makeStore()
        store.appear()
        let text = "# Today\n\n* a\t\n  trailing  \ncafe\u{301} 👋🏽\n\n"
        store.setText(text)
        #expect(lab.names == [])
        store.saveNow()
        #expect(lab.data(today) == Data(text.utf8))
        #expect(store.days == [day("2026-12-12")])
        #expect(lab.names == [today]) // and no temporary file
    }

    @Test func aChangeThatOnlyDiffersInItsBytesIsSaved() throws {
        try lab.put("caf\u{E9}", today)
        let store = lab.makeStore()
        store.appear()
        store.setText("cafe\u{301}")
        store.saveNow()
        #expect(lab.data(today) == Data("cafe\u{301}".utf8))
    }

    @Test func onlyTheUserCanReadTheFiles() throws {
        let store = lab.makeStore()
        store.setText("private")
        store.saveNow()
        #expect(lab.mode(lab.folder) == 0o700)
        #expect(lab.mode(lab.folder + "/" + today) == 0o600)
        // Also after something else loosened them.
        chmod(lab.folder + "/" + today, 0o644)
        chmod(lab.folder, 0o755)
        store.setText("private still")
        store.saveNow()
        #expect(lab.mode(lab.folder) == 0o700)
        #expect(lab.mode(lab.folder + "/" + today) == 0o600)
    }

    @Test func savesByItselfAfterAPause() async {
        let store = lab.makeStore(JournalTiming(saveDelay: .milliseconds(20)))
        store.setText("a")
        store.setText("ab")
        await eventually("saved") { lab.read(today) == "ab" }
    }

    @Test func savesWhileTypingGoesOn() async {
        let store = lab.makeStore(JournalTiming(saveDelay: .seconds(3600), longestSaveDelay: .milliseconds(20)))
        store.setText("a")
        await eventually("saved") { lab.read(today) == "a" }
    }

    @Test func savesAtOnceOnLeaving() {
        let store = lab.makeStore()
        store.appear()
        store.setText("twelfth")
        store.show(day("2026-12-11"))
        #expect(lab.read(today) == "twelfth" && store.text == "")
        store.setText("eleventh")
        store.disappear()
        #expect(lab.read("2026-12-11.md") == "eleventh")
        store.setText("eleventh!")
        store.shutDown()
        #expect(lab.read("2026-12-11.md") == "eleventh!")
    }

    @Test func aLateKeyNeverReachesAnotherDay() {
        let store = lab.makeStore()
        let old = store.revision
        store.setText("twelfth", revision: old)
        store.show(day("2026-12-11"))
        store.setText("twelfth!", revision: old)
        store.saveNow()
        #expect(store.text == "" && lab.names == [today] && lab.read(today) == "twelfth")
        store.setText("eleventh", revision: store.revision)
        #expect(store.text == "eleventh")
    }

    @Test func savesNothingThatDidNotChange() throws {
        let store = lab.makeStore()
        store.setText("same")
        store.saveNow()
        store.setText("same?")
        store.setText("same")
        store.saveNow()
        store.disappear()
        #expect(lab.writes == 1)
    }

    @Test func followsALinkInsteadOfReplacingIt() throws {
        try lab.put("there", "real.txt")
        try FileManager.default.createSymbolicLink(atPath: lab.folder + "/" + today, withDestinationPath: "real.txt")
        let store = lab.makeStore()
        store.appear()
        store.setText("there too")
        store.saveNow()
        #expect(lab.read("real.txt") == "there too")
        #expect(try FileManager.default.destinationOfSymbolicLink(atPath: lab.folder + "/" + today) == "real.txt")
    }

    // MARK: Saving that fails

    @Test func aFullDiskLosesNothingAndIsTriedAgain() async throws {
        try lab.put("before", today)
        let store = lab.makeStore(JournalTiming(saveDelay: .seconds(3600), longestSaveDelay: .seconds(3600), retryDelay: .milliseconds(20)))
        store.appear()
        lab.writeProblem = .notSaved("no space left on device")
        store.setText("before and after")
        store.saveNow()
        #expect(store.unsaved == [UnsavedEntry(day: day("2026-12-12"), reason: "no space left on device")])
        #expect(store.text == "before and after" && lab.read(today) == "before")
        await eventually("tried again") { lab.writes >= 3 }
        lab.writeProblem = nil
        await eventually("saved") { store.unsaved.isEmpty }
        #expect(lab.read(today) == "before and after")
    }

    @Test func anUnsavedDayIsKeptWhileOtherDaysAreShown() throws {
        let store = lab.makeStore()
        store.appear()
        lab.writeProblem = .notSaved("no space left on device")
        store.setText("twelfth")
        store.show(day("2026-12-11"))
        #expect(store.text == "")
        store.setText("eleventh")
        store.show(day("2026-12-10"))
        #expect(store.unsaved.map(\.day) == [day("2026-12-11"), day("2026-12-12")])
        store.show(day("2026-12-12"))
        #expect(store.text == "twelfth")
        store.setText("twelfth!")
        #expect(store.unsaved.map(\.day) == [day("2026-12-11"), day("2026-12-12")])
        lab.writeProblem = nil
        store.saveNow()
        #expect(store.unsaved.isEmpty)
        #expect(lab.read("2026-12-11.md") == "eleventh" && lab.read(today) == "twelfth!")
    }

    @Test func noPermissionIsSaidAndGetsOver() throws {
        chmod(lab.root, 0o500)
        let store = lab.makeStore()
        store.appear()
        store.setText("text")
        store.disappear()
        #expect(store.unsaved.first?.reason == "its folder couldn't be made" && store.text == "text")
        chmod(lab.root, 0o700)
        store.saveNow()
        #expect(store.unsaved.isEmpty && lab.read(today) == "text")
    }

    @Test func aLockedFileIsNotReplaced() throws {
        try lab.put("locked", today)
        chmod(lab.folder + "/" + today, 0o400)
        let store = lab.makeStore()
        store.appear()
        store.setText("new")
        store.saveNow()
        #expect(store.unsaved.first?.reason == "it is locked")
        #expect(lab.read(today) == "locked" && store.text == "new")
    }

    @Test func aFileInPlaceOfTheFolderIsSaid() throws {
        FileManager.default.createFile(atPath: lab.folder, contents: Data("in the way".utf8))
        let store = lab.makeStore()
        store.appear()
        store.setText("text")
        store.saveNow()
        #expect(store.unsaved.count == 1 && store.text == "text")
        #expect(FileManager.default.contents(atPath: lab.folder) == Data("in the way".utf8))
    }

    // MARK: Other editors

    @Test func anotherEditorsChangeShowsIfNothingIsUnsaved() throws {
        let store = lab.makeStore()
        store.appear()
        store.setText("mine")
        store.saveNow()
        let before = store.revision
        store.reload()
        #expect(store.revision == before) // its own saving is no news
        try lab.put("theirs", today)
        store.reload()
        #expect(store.text == "theirs" && store.revision == before + 1 && store.notice == nil)
        try FileManager.default.removeItem(atPath: lab.folder + "/" + today)
        store.reload()
        #expect(store.text == "" && store.days.isEmpty)
    }

    @Test func anotherEditorsChangeShowsByItself() async throws {
        try lab.put("one", today)
        let store = lab.makeStore()
        store.start()
        defer { store.shutDown() }
        store.appear()
        #expect(store.text == "one")
        // Again and again, because watching may begin a moment later.
        var count = 1
        await eventually("shown") {
            if count % 20 == 1 { try? lab.put("two", today) }
            count += 1
            return store.text == "two"
        }
        try lab.put("x", "2026-12-20.md")
        await eventually("listed") { store.days.contains(day("2026-12-20")) }
    }

    @Test func aFolderMadeLaterIsFollowedToo() async throws {
        let store = lab.makeStore()
        store.start()
        defer { store.shutDown() }
        var count = 0
        await eventually("shown") {
            if count % 20 == 0 { try? lab.put("from outside", today) }
            count += 1
            return store.text == "from outside"
        }
    }

    @Test func bothVersionsAreKeptIfBothChanged() throws {
        try lab.put("start", today)
        try lab.put("in the way", "2026-12-12 (conflict 1).md")
        let store = lab.makeStore()
        store.appear()
        store.setText("start, mine")
        try lab.put("start, theirs", today)
        store.reload()
        #expect(store.text == "start, mine")
        store.saveNow()
        #expect(lab.read(today) == "start, mine")
        #expect(lab.read("2026-12-12 (conflict 1).md") == "in the way")
        #expect(lab.read("2026-12-12 (conflict 2).md") == "start, theirs")
        #expect(lab.mode(lab.folder + "/2026-12-12 (conflict 2).md") == 0o600)
        #expect(store.notice == .otherVersion(of: today, file: "2026-12-12 (conflict 2).md"))
        #expect(store.days == [day("2026-12-12")])
        store.setText("start, mine, more")
        store.saveNow()
        #expect(lab.names.count == 3) // once is enough
        store.dismissNotice()
        #expect(store.notice == nil)
    }

    @Test func aFailedSaveAfterAConflictLosesNeither() throws {
        let store = lab.makeStore()
        store.appear()
        store.setText("mine")
        try lab.put("theirs", today)
        lab.writeProblem = .notSaved("no space left on device")
        store.saveNow()
        #expect(store.text == "mine" && store.unsaved.count == 1)
        #expect(lab.read("2026-12-12 (conflict 1).md") == "theirs")
        lab.writeProblem = nil
        store.saveNow()
        #expect(lab.read(today) == "mine" && lab.names.count == 2)
    }

    @Test func theSameTextFromBothSidesIsNoConflict() throws {
        let store = lab.makeStore()
        store.appear()
        store.setText("same")
        try lab.put("same", today)
        store.saveNow()
        #expect(store.notice == nil && lab.names == [today] && store.unsaved.isEmpty)
    }

    @Test func aFileDeletedElsewhereComesBackWithUnsavedText() throws {
        try lab.put("one", today)
        let store = lab.makeStore()
        store.appear()
        store.setText("one two")
        try FileManager.default.removeItem(atPath: lab.folder + "/" + today)
        store.reload()
        store.saveNow()
        #expect(lab.read(today) == "one two" && store.notice == nil)
    }

    // MARK: Files that are not text

    @Test func aFileThatIsNotUTF8IsLeftAlone() throws {
        let bytes = Data([0x63, 0x61, 0x66, 0xE9])
        try lab.put(bytes, today)
        let store = lab.makeStore()
        store.appear()
        #expect(store.blocked?.contains("UTF-8") == true && store.text == "")
        store.setText("typed")
        store.saveNow()
        store.disappear()
        #expect(store.text == "" && lab.data(today) == bytes && lab.trashNames == [])
        try lab.put("mended", today)
        store.reload()
        #expect(store.blocked == nil && store.text == "mended")
    }

    @Test func aFileThatStopsBeingTextWhileTypingIsKeptBeside() throws {
        let bytes = Data([0xFF, 0xFE, 0x41])
        let store = lab.makeStore()
        store.appear()
        store.setText("mine")
        try lab.put(bytes, today)
        store.saveNow()
        #expect(lab.read(today) == "mine" && lab.data("2026-12-12 (conflict 1).md") == bytes)
    }

    @Test func anUnreadableFileIsLeftAlone() throws {
        try lab.put("secret", today)
        chmod(lab.folder + "/" + today, 0)
        let store = lab.makeStore()
        store.appear()
        #expect(store.blocked?.contains(today) == true)
        store.setText("typed")
        store.disappear()
        chmod(lab.folder + "/" + today, 0o600)
        #expect(lab.read(today) == "secret")
        store.appear()
        #expect(store.blocked == nil && store.text == "secret")
    }

    @Test func aFileThatBecomesUnreadableWhileTypingIsNotReplaced() throws {
        let store = lab.makeStore()
        store.appear()
        store.setText("mine")
        try lab.put("theirs", today)
        chmod(lab.folder + "/" + today, 0)
        store.saveNow()
        #expect(store.unsaved.count == 1 && store.text == "mine")
        chmod(lab.folder + "/" + today, 0o600)
        #expect(lab.read(today) == "theirs")
    }

    // MARK: Emptying

    @Test func anEmptiedEntryGoesToTheTrashOnLeaving() throws {
        try lab.put("gone soon", today)
        let store = lab.makeStore()
        store.appear()
        store.setText(" \n\t")
        store.saveNow()
        #expect(lab.read(today) == "gone soon" && lab.trashNames == []) // still typing
        store.show(day("2026-12-11"))
        #expect(lab.names == [] && lab.trashNames == [today])
        #expect(FileManager.default.contents(atPath: lab.trashed + "/" + today) == Data("gone soon".utf8))
        #expect(store.days.isEmpty)
        store.show(day("2026-12-12"))
        #expect(store.text == "")
    }

    @Test func hidingThePanelIsLeavingToo() throws {
        try lab.put("gone soon", today)
        let store = lab.makeStore()
        store.appear()
        store.setText("")
        store.setText("no, stay")
        store.disappear()
        #expect(lab.read(today) == "no, stay" && lab.trashNames == [])
        store.setText("\n")
        store.disappear()
        #expect(lab.names == [] && lab.trashNames == [today] && store.text == "")
    }

    @Test func whiteSpaceAloneIsNoEntry() {
        let store = lab.makeStore()
        store.setText(" \n ")
        store.saveNow()
        store.disappear()
        #expect(lab.names == [] && lab.trashNames == [] && store.text == "" && store.unsaved.isEmpty)
    }

    @Test func anEntryThatCantGoToTheTrashStays() throws {
        try lab.put("sticky", today)
        lab.trashError = CocoaError(.fileWriteNoPermission)
        let store = lab.makeStore()
        store.appear()
        store.setText("")
        store.show(day("2026-12-11"))
        #expect(store.notice == .notTrashed(file: today))
        #expect(lab.read(today) == "sticky")
        store.show(day("2026-12-12"))
        #expect(store.text == "sticky")
    }

    @Test func anEmptiedEntryThatChangedElsewhereStays() throws {
        try lab.put("one", today)
        let store = lab.makeStore()
        store.appear()
        store.setText("")
        try lab.put("theirs", today)
        store.disappear()
        #expect(lab.read(today) == "theirs" && lab.trashNames == [] && store.text == "theirs")
    }

    @Test func noMessageHoldsWhatWasWritten() throws {
        let store = lab.makeStore()
        store.setText("top secret words")
        try lab.put("other words", today)
        lab.writeProblem = .notSaved("no space left on device")
        store.saveNow()
        let messages = [store.notice?.message, store.blocked, store.unsaved.first?.reason].compactMap { $0 }
        #expect(messages.count == 2 && messages.allSatisfy { !$0.contains("secret") && !$0.contains("words") })
    }

    // MARK: Midnight

    @Test func todayMovesOnAtMidnight() throws {
        try lab.put("thirteenth", "2026-12-13.md")
        let store = lab.makeStore()
        store.appear()
        store.setText("twelfth")
        lab.now = nycDate(2026, 12, 13, 0, 0)
        lab.now += 3600
        store.checkDate()
        #expect(store.today == day("2026-12-13") && store.day == store.today && store.text == "thirteenth")
        #expect(lab.read(today) == "twelfth")
    }

    @Test func midnightDoesNotInterruptTyping() {
        let store = lab.makeStore()
        store.appear()
        lab.now = nycDate(2026, 12, 12, 23, 59)
        store.setText("late")
        lab.now += 120
        store.checkDate()
        #expect(store.today == day("2026-12-13") && store.day == day("2026-12-12"))
        store.setText("late, still")
        lab.now += 599
        store.checkDate()
        #expect(store.day == day("2026-12-12"))
        lab.now += 1
        store.checkDate()
        #expect(store.day == day("2026-12-13") && lab.read(today) == "late, still")
    }

    @Test func movesOnByItselfOnceTypingEnds() async {
        let store = lab.makeStore(JournalTiming(saveDelay: .seconds(3600), typingPause: .milliseconds(50)))
        store.appear()
        lab.now = nycDate(2026, 12, 12, 23, 59)
        store.setText("late")
        lab.now = nycDate(2026, 12, 13, 0, 0)
        store.setText("late!")
        store.checkDate()
        #expect(store.day == day("2026-12-12"))
        lab.now += 1
        await eventually("moved on") { store.day == day("2026-12-13") }
    }

    @Test func anotherDayOnScreenStaysAtMidnight() {
        let store = lab.makeStore()
        store.appear()
        store.show(day("2026-12-01"))
        lab.now += 86_400
        store.checkDate()
        #expect(store.day == day("2026-12-01") && store.today == day("2026-12-13"))
    }

    @Test func aNewDateStartsOnTodayWhenThePanelComesBack() {
        let store = lab.makeStore()
        store.appear()
        store.show(day("2026-12-01"))
        store.disappear()
        store.appear()
        #expect(store.day == day("2026-12-01")) // the same evening it is where it was left
        store.disappear()
        lab.now += 86_400
        store.appear()
        #expect(store.day == day("2026-12-13"))
    }

    @Test func choosingADayAfterMidnightIsRespected() {
        let store = lab.makeStore()
        store.appear()
        lab.now = nycDate(2026, 12, 12, 23, 59)
        store.setText("late")
        lab.now += 120
        store.checkDate()
        store.show(day("2026-12-13"))
        store.show(day("2026-12-12"))
        lab.now += 3600
        store.checkDate()
        #expect(store.day == day("2026-12-12"))
    }

    @Test func todayFollowsTheTimeZone() {
        let store = lab.makeStore()
        store.appear()
        lab.zone = TimeZone(identifier: "Asia/Tokyo")!
        store.checkDate()
        #expect(store.today == day("2026-12-13") && store.day == store.today)
    }

    // MARK: Ending

    @Test func nothingIsReadOrSavedAfterTheEnd() throws {
        let store = lab.makeStore()
        store.start()
        store.setText("end")
        store.shutDown()
        store.setText("after")
        store.saveNow()
        #expect(lab.read(today) == "end")
    }

    @Test func showsWhereTheFileIs() throws {
        let store = lab.makeStore()
        store.appear()
        let folder = store.placeInFinder()
        #expect(folder?.path(percentEncoded: false).hasSuffix("/Journal") == true || folder?.lastPathComponent == "Journal")
        #expect(lab.mode(lab.folder) == 0o700)
        store.setText("text")
        #expect(store.placeInFinder()?.lastPathComponent == today)
        #expect(lab.read(today) == "text")
    }

    @Test func demoEntriesStayInTheirFolder() throws {
        let path = lab.root + "/demo"
        try JournalDemo.make(in: path, today: day("2026-12-12"))
        let store = JournalStore(folder: JournalFolder(path: path), now: { lab.now }, timeZone: { lab.zone }, trash: { _ in })
        store.appear()
        #expect(!store.text.isEmpty && store.days.count > 4)
        #expect(lab.mode(path) == 0o700)
    }
}
