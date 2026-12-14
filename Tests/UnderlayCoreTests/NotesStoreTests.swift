import Foundation
import Testing
@testable import UnderlayCore

@MainActor @Suite struct NotesStoreTests {
    let folder: NotesFolder
    let drafts = MemoryNotesDrafts()
    let clock = Clock()

    @MainActor final class Clock {
        var now = Date(timeIntervalSince1970: 1_797_106_500) // 2026-12-12T20:15:00Z
        var opened: [String] = []
        var openError: NotesOpenError?
    }

    init() throws { folder = try NotesFolder() }

    private func makeStore(allowedFolder: String? = nil) async -> NotesStore {
        let store = NotesStore(files: folder.files, drafts: drafts, allowedFolder: allowedFolder, now: { clock.now },
                               openInEditor: { file, line throws(NotesOpenError) in
                                   if let error = clock.openError { throw error }
                                   clock.opened.append("\(file.replacingOccurrences(of: folder.root + "/", with: "")):\(line)")
                               })
        await store.reload()
        return store
    }

    private func listProjects(_ names: String...) throws {
        let paths = names.map { "\"\(folder.path($0))\"" }.joined(separator: ",")
        try folder.write(#"{"version":1,"projects":[\#(paths)]}"#, to: "Underlay/projects.json")
    }

    private func notes(_ name: String) -> [Note] {
        NotesDocument(data: folder.read(name).map { Data($0.utf8) }).notes
    }

    private func key(_ id: String, in source: NoteSource = .general) -> NoteKey {
        NoteKey(source: source, note: Note(id: id, text: "", created: nil, updated: nil))
    }

    private let place = #""file":"a.swift","line":2,"lineText":"two""#

    private func addProject(_ name: String = "p", _ list: [(id: String, fields: String)]) throws {
        try folder.write("one\ntwo\nthree\n", to: "\(name)/a.swift")
        try folder.write(notesJSON(list), to: "\(name)/.underlay-notes.json")
    }

    // MARK: Notes from elsewhere

    @Test func aNoteIsAddedWithoutTouchingTheOneBeingTyped() async throws {
        let store = await makeStore()
        store.startNewNote()
        store.newNote?.text = "half a thou"
        #expect(store.addGeneralNote("Buy tea") == nil)
        #expect(notes("Underlay/notes.json").map(\.text) == ["Buy tea"])
        #expect(store.newNote?.text == "half a thou")
    }

    @Test func aDamagedFileRefusesANoteWithTheReason() async throws {
        try folder.write("{", to: "Underlay/notes.json")
        let store = await makeStore()
        #expect(store.addGeneralNote("Buy tea") != nil)
        #expect(folder.read("Underlay/notes.json") == "{")
    }

    // MARK: Lists

    @Test func bothListsShowTheNewestChangeFirst() async throws {
        try folder.write(notesJSON([("1", fields("old", updated: "2026-12-01T10:00:00Z")),
                                    ("2", fields("new", updated: "2026-12-03T10:00:00Z")),
                                    ("3", fields("same second, later", updated: "2026-12-03T10:00:00Z"))]), to: "Underlay/notes.json")
        try addProject("p", [("1", fields("p old", updated: "2026-12-01T10:00:00Z", more: place)),
                             ("2", fields("p new", updated: "2026-12-05T10:00:00Z", more: place))])
        try addProject("q", [("1", fields("q middle", updated: "2026-12-04T10:00:00Z", more: place))])
        try listProjects("p", "q", "gone")
        let store = await makeStore()
        #expect(store.items(.general).map(\.note.text) == ["same second, later", "new", "old"])
        #expect(store.items(.coding).map(\.note.text) == ["p new", "q middle", "p old"])
        #expect(store.items(.coding).map(\.project) == ["p", "q", "p"])
        #expect(store.projects.map(\.isMissing) == [false, false, true])
        #expect(store.issues(.general).isEmpty && store.issues(.coding).isEmpty)
    }

    @Test func searchLooksAtTextAndForCodingNotesFileAndProject() async throws {
        try folder.write(notesJSON([("1", fields("Buy tea")), ("2", fields("Café at noon"))]), to: "Underlay/notes.json")
        try addProject("tide", [("1", fields("retry", more: place))])
        try addProject("loom", [("1", fields("color", more: place))])
        try listProjects("tide", "loom")
        let store = await makeStore()
        func found(_ list: NotesList, _ query: String) -> [String] {
            store.search = query
            return store.items(list).map(\.note.text)
        }
        #expect(found(.general, " cafe ") == ["Café at noon"])
        #expect(found(.general, "TEA buy") == ["Buy tea"])
        #expect(found(.general, "coffee") == [])
        #expect(found(.coding, "tide") == ["retry"])
        #expect(found(.coding, "a.swift color") == ["color"])
        #expect(found(.coding, "") .count == 2)
    }

    @Test func nothingIsWrittenByLooking() async throws {
        try folder.write("x", to: "p/a.swift")
        try listProjects("p")
        _ = await makeStore()
        #expect(folder.names(in: "p") == ["a.swift"])
        #expect(folder.names(in: "Underlay") == ["projects.json"])
    }

    // MARK: Adding

    @Test func aNewGeneralNoteIsSavedWhenItsTextIsDone() async throws {
        let store = await makeStore()
        store.startNewNote()
        store.newNote?.text = "Hello\nthere"
        #expect(folder.names(in: "") == [])
        store.finishNewNote()
        #expect(store.newNote == nil)
        #expect(store.items(.general).map(\.note.text) == ["Hello\nthere"])
        let saved = try #require(notes("Underlay/notes.json").first)
        #expect(saved.text == "Hello\nthere" && saved.created == clock.now && saved.updated == clock.now)
    }

    @Test func aBlankNewNoteIsDropped() async {
        let store = await makeStore()
        store.startNewNote()
        store.newNote?.text = " \n"
        store.finishNewNote()
        #expect(store.newNote == nil)
        #expect(folder.names(in: "") == [])
    }

    @Test func startingAnotherNewNoteSavesTheFirst() async {
        let store = await makeStore()
        store.startNewNote()
        store.newNote?.text = "first"
        store.startNewNote()
        #expect(store.newNote?.text == "")
        #expect(notes("Underlay/notes.json").map(\.text) == ["first"])
    }

    @Test func aCodingNoteGetsItsPlaceFromTheFileAndLine() async throws {
        try folder.write("one\n  two  \nthree", to: "p/src/a.swift")
        try listProjects("p")
        let store = await makeStore()
        store.startNewCodingNote()
        store.chooseFile(folder.path("p/src/a.swift"))
        #expect(store.newCodingNote?.project == folder.path("p"))
        #expect(store.newCodingNote?.file == "src/a.swift")
        #expect(store.newCodingNote?.isComplete == false)
        store.setLine("2")
        #expect(store.newCodingNote?.lineText == "two")
        #expect(store.newCodingNote?.isComplete == false)
        store.newCodingNote?.text = "why?"
        #expect(store.newCodingNote?.isComplete == true)
        store.finishNewCodingNote()
        #expect(store.newCodingNote == nil)
        #expect(notes("p/.underlay-notes.json").first?.place == CodePlace(file: "src/a.swift", line: 2, lineText: "two"))
        #expect(store.items(.coding).first?.spot == .found(path: folder.path("p/src/a.swift"), line: 2, text: "two"))
    }

    @Test func aWrongLineIsExplained() async throws {
        try folder.write("one\ntwo", to: "p/a.swift")
        try listProjects("p")
        let store = await makeStore()
        store.startNewCodingNote()
        store.chooseFile(folder.path("p/a.swift"))
        store.newCodingNote?.text = "text"
        for (line, problem) in [("0", true), ("3", true), ("x", true), ("-1", true), ("", false), ("2", false)] {
            store.setLine(line)
            #expect((store.newCodingNote?.lineProblem != nil) == problem, "\(line)")
            #expect(store.newCodingNote?.isComplete == (line == "2"), "\(line)")
        }
    }

    @Test func theInnermostKnownProjectOwnsAFile() async throws {
        try folder.write("x", to: "p/inner/a.swift")
        try folder.write("x", to: "p2/a.swift")
        try listProjects("p", "p/inner")
        let store = await makeStore()
        store.startNewCodingNote()
        store.chooseFile(folder.path("p/inner/a.swift"))
        #expect(store.newCodingNote?.project == folder.path("p/inner"))
        #expect(store.newCodingNote?.file == "a.swift")
        store.chooseFile(folder.path("p2/a.swift")) // only starts with the same letters
        #expect(store.newCodingNote?.project == nil)
    }

    @Test func aFileElsewhereOffersItsProjectFolder() async throws {
        try folder.write("x", to: "repo/src/deep/a.swift")
        try folder.write("", to: "repo/.git/HEAD")
        try folder.write("x", to: "loose/a.swift")
        let store = await makeStore()
        store.startNewCodingNote()
        store.chooseFile(folder.path("repo/src/deep/a.swift"))
        store.setLine("1")
        store.newCodingNote?.text = "text"
        #expect(store.newCodingNote?.suggestedProject == folder.path("repo"))
        #expect(store.newCodingNote?.isComplete == false)
        store.finishNewCodingNote()
        #expect(store.newCodingNote?.text == "text") // kept, not saved
        #expect(folder.names(in: "repo") == [".git", "src"])

        store.addSuggestedProject()
        #expect(store.newCodingNote?.project == folder.path("repo"))
        #expect(store.newCodingNote?.file == "src/deep/a.swift")
        #expect(folder.names(in: "repo") == [".git", "src"]) // nothing until the note is added
        store.finishNewCodingNote()
        #expect(notes("repo/.underlay-notes.json").count == 1)
        #expect(ProjectsDocument(data: Data(folder.read("Underlay/projects.json")!.utf8)).paths == [folder.path("repo")])

        store.startNewCodingNote()
        store.chooseFile(folder.path("loose/a.swift"))
        #expect(store.newCodingNote?.suggestedProject == folder.path("loose"))
    }

    @Test func aProjectTakenOffTheListMeanwhileIsListedAgain() async throws {
        try folder.write("x", to: "p/a.swift")
        try listProjects("p")
        let store = await makeStore()
        store.startNewCodingNote()
        store.chooseFile(folder.path("p/a.swift"))
        store.setLine("1")
        store.newCodingNote?.text = "text"
        try listProjects()
        store.finishNewCodingNote()
        #expect(ProjectsDocument(data: Data(folder.read("Underlay/projects.json")!.utf8)).paths == [folder.path("p")])
    }

    /// A reading that began before a write must not bring back the old list.
    @Test func aWriteDuringAReadingStaysVisible() async {
        let store = await makeStore()
        for count in 1...100 {
            let reading = Task { await store.reload() }
            await Task.yield()
            store.startNewNote()
            store.newNote?.text = "\(count)"
            store.finishNewNote()
            #expect(store.items(.general).count == count)
            await reading.value
            #expect(store.items(.general).count == count)
        }
    }

    // MARK: Editing

    private func editing(_ text: String = "mine") async throws -> (NotesStore, NoteKey) {
        try folder.write(notesJSON([("a", fields("one", more: #""color":1.0"#)), ("b", fields("two"))]), to: "Underlay/notes.json")
        let store = await makeStore()
        let key = key("a")
        store.startEditing(key)
        store.setText(text, of: key)
        return (store, key)
    }

    @Test func anEditIsSavedWhenItsTextIsDone() async throws {
        let (store, key) = try await editing()
        #expect(notes("Underlay/notes.json").first?.text == "one")
        store.finishEditing(key)
        #expect(store.edits.isEmpty)
        let saved = try #require(notes("Underlay/notes.json").first)
        #expect(saved.text == "mine" && saved.updated == clock.now && saved.created != clock.now)
        #expect(folder.read("Underlay/notes.json")!.contains("\"color\": 1.0"))
        #expect(store.items(.general).first?.note.text == "mine")
    }

    @Test func anUnchangedTextIsNotWritten() async throws {
        let (store, key) = try await editing("one")
        let before = folder.read("Underlay/notes.json")
        store.finishEditing(key)
        #expect(folder.read("Underlay/notes.json") == before)
    }

    /// Rule 3: the file is read again right before writing.
    @Test func aNoteAddedByAnotherToolMeanwhileIsKept() async throws {
        let (store, key) = try await editing()
        try folder.write(notesJSON([("a", fields("one")), ("b", fields("two")), ("c", fields("theirs"))]), to: "Underlay/notes.json")
        store.finishEditing(key)
        #expect(notes("Underlay/notes.json").map(\.text) == ["mine", "two", "theirs"])
        store.startNewNote()
        store.newNote?.text = "new"
        try folder.write(notesJSON([("d", fields("only"))]), to: "Underlay/notes.json")
        store.finishNewNote()
        #expect(notes("Underlay/notes.json").map(\.text) == ["only", "new"])
    }

    @Test func aNoteChangedByAnotherToolIsNotOverwritten() async throws {
        let (store, key) = try await editing()
        try folder.write(notesJSON([("a", fields("theirs")), ("b", fields("two"))]), to: "Underlay/notes.json")
        await store.reload()
        #expect(store.edits[key]?.text == "mine")
        #expect(store.conflict(key) == .changed)
        store.finishEditing(key)
        #expect(notes("Underlay/notes.json").map(\.text) == ["theirs", "two", "mine"])
        #expect(Set(notes("Underlay/notes.json").map(\.id)).count == 3)
        #expect(store.notice != nil)
        #expect(store.edits.isEmpty)
    }

    @Test func aNoteDeletedByAnotherToolComesBackAsANewOne() async throws {
        try addProject("p", [("a", fields("one", more: place))])
        try listProjects("p")
        let store = await makeStore()
        let key = key("a", in: .project(folder.path("p")))
        store.startEditing(key)
        store.setText("mine", of: key)
        try folder.delete("p/.underlay-notes.json")
        await store.reload()
        #expect(store.items(.coding).map(\.id) == [key]) // still there to type in
        #expect(store.conflict(key) == .deleted)
        store.finishEditing(key)
        let saved = notes("p/.underlay-notes.json")
        #expect(saved.map(\.text) == ["mine"] && saved.first?.id != "a")
        #expect(saved.first?.place == CodePlace(file: "a.swift", line: 2, lineText: "two"))
    }

    @Test func anOpenEditorWithoutChangesFollowsTheFile() async throws {
        let (store, key) = try await editing("one")
        try folder.write(notesJSON([("a", fields("theirs"))]), to: "Underlay/notes.json")
        await store.reload()
        #expect(store.edits[key]?.text == "theirs")
        #expect(store.conflict(key) == nil)
        try folder.write(notesJSON([]), to: "Underlay/notes.json")
        await store.reload()
        #expect(store.edits.isEmpty)
    }

    @Test func theSameChangeByAnotherToolIsNoConflict() async throws {
        let (store, key) = try await editing()
        try folder.write(notesJSON([("a", fields("mine"))]), to: "Underlay/notes.json")
        store.finishEditing(key)
        #expect(notes("Underlay/notes.json").map(\.text) == ["mine"])
        #expect(store.notice == nil)
    }

    @Test func aSeparateNoteKeepsNoSecretAndStaysCompleted() async throws {
        let more = #""completed":"2026-12-02T10:00:00Z","file":"a.swift","line":1,"lineText":"token = abc""#
        try folder.write("token = abc\n", to: "p/a.swift")
        try folder.write(notesJSON([("a", fields("one", more: more))]), to: "p/.underlay-notes.json")
        try listProjects("p")
        let store = await makeStore()
        let key = key("a", in: .project(folder.path("p")))
        store.startEditing(key)
        store.setText("mine", of: key)
        try folder.write(notesJSON([("a", fields("theirs", more: more))]), to: "p/.underlay-notes.json")
        store.finishEditing(key)
        let saved = notes("p/.underlay-notes.json")
        #expect(saved.map(\.text) == ["theirs", "mine"])
        #expect(saved.last?.place == CodePlace(file: "a.swift", line: 1, lineText: nil))
        #expect(saved.last?.completed == saved.first?.completed)
    }

    @Test func aSeparateNoteLeavesOutALineThatBecameASecret() async throws {
        try addProject("p", [("a", fields("one", more: #""file":"a.swift","line":2,"lineText":"two""#))])
        try listProjects("p")
        let store = await makeStore()
        let key = key("a", in: .project(folder.path("p")))
        store.startEditing(key)
        store.setText("mine", of: key)
        try folder.write("one\ntoken = abc\n", to: "p/a.swift")
        try folder.write(notesJSON([]), to: "p/.underlay-notes.json")
        store.finishEditing(key)
        #expect(notes("p/.underlay-notes.json").map(\.text) == ["mine"])
        #expect(notes("p/.underlay-notes.json").first?.place == CodePlace(file: "a.swift", line: 2, lineText: nil))
    }

    /// New general notes belong in the shared file.
    @Test func aSeparateNoteOfAGeneralOneGoesToTheSharedFile() async throws {
        try addProject("p", [("a", fields("one"))])
        try listProjects("p")
        let store = await makeStore()
        let key = key("a", in: .project(folder.path("p")))
        store.startEditing(key)
        store.setText("mine", of: key)
        try folder.write(notesJSON([("a", fields("theirs"))]), to: "p/.underlay-notes.json")
        store.finishEditing(key)
        #expect(notes("p/.underlay-notes.json").map(\.text) == ["theirs"])
        #expect(notes("Underlay/notes.json").map(\.text) == ["mine"])
    }

    @Test func lineBreaksAreSavedAsTheFormatSays() async {
        let store = await makeStore()
        store.startNewNote()
        store.newNote?.text = "a\r\nb\rc\nd"
        store.finishNewNote()
        #expect(notes("Underlay/notes.json").map(\.text) == ["a\nb\nc\nd"])
    }

    // MARK: Completing

    @Test func completedNotesAreApartAndCanBeReopened() async throws {
        try folder.write(notesJSON([("a", fields("one")), ("b", fields("two", updated: "2026-12-02T10:00:00Z")),
                                    ("c", fields("old", more: #""completed":"2026-12-03T10:00:00Z""#))]), to: "Underlay/notes.json")
        let store = await makeStore()
        func texts(completed: Bool) -> [String] { store.items(.general, completed: completed).map(\.note.text) }
        #expect(texts(completed: false) == ["two", "one"] && texts(completed: true) == ["old"])
        store.setCompleted(true, key("b"))
        #expect(texts(completed: false) == ["one"])
        #expect(texts(completed: true) == ["two", "old"]) // the one completed last is first
        store.search = "o"
        #expect(texts(completed: false) == ["one"] && texts(completed: true) == ["two", "old"])
        store.search = ""
        store.setCompleted(false, key("c"))
        #expect(texts(completed: false) == ["old", "one"]) // as old as each other, so the later in the file is first
        #expect(folder.read("Underlay/notes.json")!.components(separatedBy: "completed").count == 2)
        store.startEditing(key("b"))
        store.setText("two, still done", of: key("b"))
        store.finishEditing(key("b"))
        #expect(texts(completed: true) == ["two, still done"])
    }

    @Test func completingKeepsWhatAnotherToolChanged() async throws {
        let (store, key) = try await editing("one")
        try folder.write(notesJSON([("a", fields("theirs"))]), to: "Underlay/notes.json")
        store.setCompleted(true, key)
        #expect(notes("Underlay/notes.json").map(\.text) == ["theirs"])
        #expect(notes("Underlay/notes.json").first?.completed == .at(clock.now))
        try folder.write("broken", to: "Underlay/notes.json")
        store.setCompleted(false, key)
        #expect(store.notice?.contains("notes.json") == true)
        #expect(folder.read("Underlay/notes.json") == "broken")
    }

    // MARK: Notes in the wrong file, and broken ones

    @Test func theFileFieldDecidesTheKind() async throws {
        try folder.write(notesJSON([("a", fields("shared", more: place))]), to: "Underlay/notes.json")
        try addProject("p", [("a", fields("code", more: place)), ("b", fields("general", more: #""line":3"#))])
        try listProjects("p")
        let store = await makeStore()
        #expect(Set(store.items(.general).map(\.note.text)) == ["shared", "general"])
        #expect(store.items(.general).allSatisfy { $0.spot == .none && $0.note.place == nil })
        #expect(store.items(.coding).map(\.note.text) == ["code"])
        let key = key("b", in: .project(folder.path("p")))
        store.startEditing(key)
        store.setText("changed", of: key)
        store.finishEditing(key)
        #expect(notes("p/.underlay-notes.json").map(\.text) == ["code", "changed"]) // left where it is
        let shared = try #require(store.items(.general).first { $0.source == .general })
        store.setCompleted(true, shared.id)
        #expect(folder.read("Underlay/notes.json")!.contains("a.swift"))
        store.delete(key)
        #expect(notes("p/.underlay-notes.json").map(\.text) == ["code"])
        store.undoDelete()
        #expect(notes("p/.underlay-notes.json").map(\.text) == ["code", "changed"])
    }

    @Test func aLockedProjectIsNamedAboveItsGeneralNotesToo() async throws {
        try folder.write(notesJSON(version: "2", [("b", fields("general"))]), to: "p/.underlay-notes.json")
        try listProjects("p")
        let store = await makeStore()
        #expect(store.issues(.general).map(\.name) == ["p/.underlay-notes.json"])
        #expect(store.canAddGeneralNote)
    }

    @Test func theSameIDTwiceNeverChangesTheWrongNote() async throws {
        try folder.write(notesJSON([("a", fields("one")), ("a", fields("two"))]), to: "Underlay/notes.json")
        let store = await makeStore()
        func item(_ text: String) throws -> NoteKey { try #require(store.items(.general).first { $0.note.text == text }).id }
        let two = try item("two")
        store.startEditing(two)
        store.setText("two!", of: two)
        store.finishEditing(two)
        #expect(notes("Underlay/notes.json").map(\.text) == ["one", "two!"])
        let one = try item("one")
        try folder.write(notesJSON([("a", fields("two!"))]), to: "Underlay/notes.json") // "one" was just deleted elsewhere
        store.delete(one)
        #expect(notes("Underlay/notes.json").map(\.text) == ["two!"])
        #expect(store.deleted == nil)
    }

    // MARK: Secrets (rule 9)

    @Test func noSecretIsCopiedIntoANewNote() async throws {
        try folder.write("plain\n\napi_key = \"abc\"\n", to: "p/a.py")
        try folder.write("HOST=x\n", to: "p/.env")
        try listProjects("p")
        let store = await makeStore()
        for (file, line, text, isHidden) in [("a.py", "1", "plain", false), ("a.py", "2", "", false), ("a.py", "3", nil, true),
                                             (".env", "1", nil, true)] as [(String, String, String?, Bool)] {
            store.startNewCodingNote()
            store.chooseFile(folder.path("p/\(file)"))
            store.setLine(line)
            #expect(store.newCodingNote?.lineText == text)
            #expect(store.newCodingNote?.hidesLine == isHidden)
            store.newCodingNote?.text = "\(file) \(line)"
            store.finishNewCodingNote()
        }
        #expect(notes("p/.underlay-notes.json").map(\.place?.lineText) == ["plain", nil, nil, nil])
        #expect(folder.read("p/.underlay-notes.json")!.components(separatedBy: "lineText").count == 2)
        #expect(store.items(.coding).count == 4)
        #expect(store.items(.coding).filter(\.hidesLine).map(\.note.text) == [".env 1", "a.py 3"])
    }

    /// Looking changes nothing, but once the note is written anyway an old secret goes.
    @Test func anOldSecretIsNotShownAndGoesWithTheNextChange() async throws {
        try folder.write("x\npassword = hunter2\n", to: "p/a.py")
        let secret = #""file":"a.py","line":2,"lineText":"password = hunter2""#
        let became = #""file":"a.py","line":2,"lineText":"y = load()""# // the line it was on is a password now
        let missing = #""file":"gone.py","line":2,"lineText":"password = hunter2""#
        let source = notesJSON([("a", fields("a", more: secret)), ("b", fields("b", more: became)), ("c", fields("c", more: missing)),
                                ("d", fields("d", more: secret))])
        try folder.write(source, to: "p/.underlay-notes.json")
        try listProjects("p")
        let store = await makeStore()
        #expect(store.items(.coding).allSatisfy { $0.hidesLine && $0.note.place?.lineText == nil })
        #expect(folder.read("p/.underlay-notes.json") == source)
        let project = NoteSource.project(folder.path("p"))
        store.startEditing(key("a", in: project))
        store.setText("changed", of: key("a", in: project))
        store.finishEditing(key("a", in: project))
        store.setCompleted(true, key("b", in: project))
        store.setCompleted(true, key("c", in: project))
        #expect(notes("p/.underlay-notes.json").map(\.place?.lineText) == [nil, nil, nil, "password = hunter2"]) // one at a time
        store.delete(key("d", in: project))
        store.undoDelete()
        #expect(!folder.read("p/.underlay-notes.json")!.contains("hunter2"))
    }

    // MARK: When saving fails (rules 5 and 6)

    @Test func textStaysWhenItsFileBreaksAndIsSavedOnceThatIsFixed() async throws {
        let (store, key) = try await editing()
        try folder.write("{ broken", to: "Underlay/notes.json")
        store.startNewNote() // ends the edit
        store.newNote?.text = "new"
        store.finishAll()
        #expect(folder.read("Underlay/notes.json") == "{ broken")
        #expect(store.edits[key]?.text == "mine" && store.edits[key]?.problem != nil)
        #expect(store.newNote?.text == "new" && store.newNote?.problem != nil)
        await store.reload()
        #expect(store.issues(.general).first?.message.contains("notes.json") == true)
        #expect(store.items(.general).map(\.id) == [key])
        #expect(!store.canAddGeneralNote)

        try folder.write(notesJSON([("a", fields("one"))]), to: "Underlay/notes.json")
        await store.reload()
        #expect(Set(notes("Underlay/notes.json").map(\.text)) == ["mine", "new"])
        #expect(store.edits.isEmpty && store.newNote == nil)
        #expect(store.issues(.general).isEmpty)
    }

    @Test func whatCouldNotBeSavedIsThereAfterARestart() async throws {
        let (store, key) = try await editing()
        try folder.write("{ broken", to: "Underlay/notes.json")
        store.startNewCodingNote()
        store.newCodingNote?.text = "half a coding note"
        store.shutDown()
        let next = await makeStore()
        #expect(next.edits[key]?.text == "mine")
        #expect(next.newCodingNote?.text == "half a coding note")
        #expect(next.items(.general).map(\.id) == [key])
        try folder.write(notesJSON([("a", fields("one"))]), to: "Underlay/notes.json")
        await next.reload()
        #expect(notes("Underlay/notes.json").map(\.text) == ["mine"])
        next.discardNewCodingNote()
        next.shutDown()
        #expect(drafts.data == nil)
    }

    /// Its text belongs to the next store then, which would save it a second time.
    @Test func aReadingThatEndsAfterShutDownSavesNothing() async throws {
        let (store, _) = try await editing()
        try folder.write("{ broken", to: "Underlay/notes.json")
        store.shutDown()
        let source = notesJSON([("a", fields("one"))])
        try folder.write(source, to: "Underlay/notes.json")
        await store.reload()
        #expect(folder.read("Underlay/notes.json") == source)
        #expect(drafts.data != nil)
    }

    @Test func unsavedTextIsKeptInTheDefaults() throws {
        let defaults = freshSuite()
        DefaultsNotesDrafts(defaults: defaults).data = Data("x".utf8)
        #expect(DefaultsNotesDrafts(defaults: defaults).data == Data("x".utf8))
        DefaultsNotesDrafts(defaults: defaults).data = nil
        #expect(defaults.object(forKey: "notes.unsaved") == nil)
    }

    @Test func quittingSavesWhatIsBeingTyped() async throws {
        let (store, _) = try await editing()
        try folder.write("x", to: "p/a.swift")
        store.addProject(folder.path("p"))
        store.startNewNote()
        store.newNote?.text = "new"
        store.startNewCodingNote()
        store.chooseFile(folder.path("p/a.swift"))
        store.setLine("1")
        store.newCodingNote?.text = "coding"
        store.shutDown()
        #expect(notes("Underlay/notes.json").map(\.text) == ["mine", "two", "new"])
        #expect(notes("p/.underlay-notes.json").map(\.text) == ["coding"])
        #expect(drafts.data == nil)
    }

    @Test func aFileFromANewerVersionCanOnlyBeRead() async throws {
        let source = notesJSON(version: "2", [("a", fields("future"))])
        try folder.write(source, to: "Underlay/notes.json")
        let store = await makeStore()
        let item = try #require(store.items(.general).first)
        #expect(!store.canChange(item))
        store.startEditing(item.id)
        #expect(store.edits.isEmpty)
        store.delete(item.id)
        #expect(store.deleted == nil)
        #expect(folder.read("Underlay/notes.json") == source)
    }

    @Test func aBrokenProjectFileLeavesTheOthersAlone() async throws {
        try addProject("p", [("1", fields("fine", more: place))])
        try folder.write("nope", to: "q/.underlay-notes.json")
        try listProjects("p", "q")
        let store = await makeStore()
        #expect(store.items(.coding).map(\.note.text) == ["fine"])
        #expect(store.issues(.coding).map(\.name) == ["q/.underlay-notes.json"])
        #expect(store.items(.coding).allSatisfy(store.canChange))
    }

    // MARK: Deleting

    @Test func deletingCanBeUndone() async throws {
        try folder.write(notesJSON([("a", fields("one", more: #""color":1.0"#)), ("b", fields("two"))]), to: "Underlay/notes.json")
        let store = await makeStore()
        store.delete(key("a"))
        #expect(notes("Underlay/notes.json").map(\.id) == ["b"])
        #expect(store.items(.general).map(\.note.text) == ["two"])
        #expect(store.deleted == "one")
        store.undoDelete()
        #expect(notes("Underlay/notes.json").map(\.id) == ["a", "b"])
        #expect(folder.read("Underlay/notes.json")!.contains("\"color\": 1.0"))
        #expect(store.deleted == nil)
    }

    @Test func severalDeletionsAreUndoneOneByOne() async throws {
        try folder.write(notesJSON([("a", fields("one")), ("b", fields("two")), ("c", fields("three"))]), to: "Underlay/notes.json")
        let store = await makeStore()
        for id in ["a", "b", "c"] { store.delete(key(id)) }
        for text in ["three", "two", "one"] {
            #expect(store.deleted == text)
            store.undoDelete()
        }
        #expect(notes("Underlay/notes.json").map(\.id) == ["a", "b", "c"])
    }

    @Test func deletingKeepsWhatWasTypedForUndo() async throws {
        let (store, key) = try await editing()
        store.delete(key)
        #expect(store.edits.isEmpty)
        #expect(notes("Underlay/notes.json").map(\.id) == ["b"])
        store.undoDelete()
        #expect(notes("Underlay/notes.json").map(\.text) == ["mine", "two"])
    }

    @Test func undoWaitsWhileTheFileCannotBeWritten() async throws {
        try folder.write(notesJSON([("a", fields("one"))]), to: "Underlay/notes.json")
        let store = await makeStore()
        store.delete(key("a"))
        try folder.write("broken", to: "Underlay/notes.json")
        store.undoDelete()
        #expect(store.deleted == "one")
        #expect(store.notice?.contains("notes.json") == true)
        #expect(folder.read("Underlay/notes.json") == "broken")
    }

    // MARK: Opening

    @Test func openingGoesToWhereTheLineIsNow() async throws {
        try addProject("p", [("1", fields("x", more: place))])
        try listProjects("p")
        let store = await makeStore()
        let item = try #require(store.items(.coding).first)
        try folder.write("zero\none\ntwo\n", to: "p/a.swift")
        #expect(store.open(item))
        #expect(clock.opened == ["p/a.swift:3"])
        #expect(store.openProblem(item.id) == nil)
    }

    @Test func whatCannotBeOpenedSaysWhyOnTheNote() async throws {
        try addProject("p", [("1", fields("x", more: place)), ("2", fields("evil", more: #""file":"/etc/hosts","line":1"#)),
                             ("3", fields("wrong", more: #""file":5"#))])
        try listProjects("p")
        let store = await makeStore()
        let items = Dictionary(uniqueKeysWithValues: store.items(.coding).map { ($0.note.id, $0) })
        for id in ["2", "3"] {
            #expect(!store.open(items[id]!))
            #expect(store.openProblem(items[id]!.id) != nil)
        }
        let item = items["1"]!
        clock.openError = .noVSCode
        #expect(!store.open(item))
        #expect(store.openProblem(item.id)?.contains("VS Code") == true)
        clock.openError = nil
        try folder.delete("p/a.swift")
        #expect(!store.open(item))
        #expect(store.openProblem(item.id)?.contains("a.swift") == true)
        try folder.write("two", to: "p/a.swift")
        await store.reload()
        #expect(store.openProblem(item.id) == nil)
        try folder.delete("p")
        #expect(!store.open(item))
        #expect(store.openProblem(item.id)?.contains("“p”") == true)
        #expect(clock.opened.isEmpty)
    }

    // MARK: Projects

    @Test func removingAProjectKeepsItsNotesFile() async throws {
        try addProject("p", [("1", fields("x", more: place))])
        try listProjects("p", "gone")
        let store = await makeStore()
        let before = folder.read("p/.underlay-notes.json")
        store.removeProject(folder.path("p"))
        await store.reload()
        #expect(store.items(.coding).isEmpty)
        #expect(folder.read("p/.underlay-notes.json") == before)
        #expect(store.projects.map(\.name) == ["gone"]) // missing, but still listed
        store.addProject(folder.path("p"))
        await store.reload()
        #expect(store.items(.coding).count == 1)
    }

    @Test func aFolderIsAddedOnceAlsoThroughALink() async throws {
        try folder.write("x", to: "p/a.swift")
        try FileManager.default.createSymbolicLink(atPath: folder.path("link"), withDestinationPath: folder.path("p"))
        let store = await makeStore()
        store.addProject(folder.path("p"))
        store.addProject(folder.path("link"))
        #expect(store.projects.map(\.name) == ["p"])
        store.addProject(folder.path("p/a.swift"))
        #expect(store.projects.count == 1)
        #expect(store.projectProblem != nil)
    }

    @Test func aBrokenProjectListIsNotOverwritten() async throws {
        try folder.write("broken", to: "Underlay/projects.json")
        try folder.write("x", to: "p/a.swift")
        let store = await makeStore()
        #expect(store.projectProblem?.contains("projects.json") == true) // also before trying
        store.addProject(folder.path("p"))
        #expect(store.projectProblem?.contains("projects.json") == true)
        #expect(folder.read("Underlay/projects.json") == "broken")
    }

    @Test func demoModeStaysInItsFolder() async throws {
        try folder.write("x", to: "demo/p/a.swift")
        try folder.write("x", to: "real/a.swift")
        let store = await makeStore(allowedFolder: folder.path("demo"))
        store.addProject(folder.path("real"))
        #expect(store.projects.isEmpty && store.projectProblem != nil)
        store.startNewCodingNote()
        store.chooseFile(folder.path("real/a.swift"))
        #expect(store.newCodingNote?.path == nil)
        #expect(store.newCodingNote?.problem != nil)
        store.addProject(folder.path("demo/p"))
        #expect(store.projects.count == 1)
    }

    @Test func theDemoIsSelfContained() async throws {
        let files = try NotesDemo.make(in: folder.path("demo"), now: clock.now)
        let store = NotesStore(files: files, drafts: drafts, allowedFolder: folder.path("demo"), openInEditor: { _, _ in })
        await store.reload()
        #expect(store.items(.general).count >= 3)
        #expect(store.items(.coding).count >= 4)
        #expect(!store.items(.general, completed: true).isEmpty && !store.items(.coding, completed: true).isEmpty)
        #expect(store.issues(.general).isEmpty && store.issues(.coding).isEmpty)
        #expect(store.projects.contains { $0.isMissing })
        #expect(store.items(.coding).contains { $0.spot == .missing })
        for item in store.items(.coding) { // one has moved, the others are where they say
            guard case .found(_, let line, let text) = item.spot else { continue }
            #expect(text == item.note.place?.lineText, "\(line)")
        }
    }

    // MARK: Changes by other tools

    private func eventually(_ condition: () -> Bool) async -> Bool {
        for _ in 0..<100 {
            if condition() { return true }
            try? await Task.sleep(for: .milliseconds(50))
        }
        return condition()
    }

    @Test func changesByOtherToolsShowUpByThemselves() async throws {
        try folder.write("one\ntwo\n", to: "p/src/a.swift")
        let store = NotesStore(files: folder.files, drafts: drafts, now: { clock.now }, openInEditor: { _, _ in })
        store.start()
        defer { store.shutDown() }
        func texts(_ list: NotesList) -> [String] { store.items(list).map(\.note.text) }

        // Underlay's own folder does not exist yet.
        try await Task.sleep(for: .milliseconds(300))
        try folder.write(notesJSON([("1", fields("general"))]), to: "Underlay/notes.json")
        #expect(await eventually { texts(.general) == ["general"] })
        try listProjects("p", "later")
        #expect(await eventually { store.projects.count == 2 })

        // The notes file appears, is replaced, is written in place, and disappears.
        let note = fields("x", more: #""file":"src/a.swift","line":2,"lineText":"two""#)
        try folder.write(notesJSON([("1", note)]), to: "p/.underlay-notes.json")
        #expect(await eventually { texts(.coding) == ["x"] })
        try folder.write(notesJSON([("1", note), ("2", fields("y", more: #""file":"b","line":1"#))]), to: "p/.underlay-notes.json")
        #expect(await eventually { texts(.coding) == ["y", "x"] })
        try Data(notesJSON([("1", note)]).utf8).write(to: URL(filePath: folder.path("p/.underlay-notes.json")))
        #expect(await eventually { texts(.coding) == ["x"] })

        // So do the source file and its folder.
        try folder.write("zero\none\ntwo\n", to: "p/src/a.swift")
        #expect(await eventually { store.items(.coding).first?.spot == .found(path: folder.path("p/src/a.swift"), line: 3, text: "two") })
        try FileManager.default.moveItem(atPath: folder.path("p/src"), toPath: folder.path("p/lib"))
        #expect(await eventually { store.items(.coding).first?.spot == .missing })
        try folder.delete("p/.underlay-notes.json")
        #expect(await eventually { texts(.coding) == [] })

        // A project folder that was missing arrives.
        try folder.write(notesJSON([("1", fields("late", more: #""file":"b","line":1"#))]), to: "elsewhere/.underlay-notes.json")
        try FileManager.default.moveItem(atPath: folder.path("elsewhere"), toPath: folder.path("later"))
        #expect(await eventually { texts(.coding) == ["late"] })
        #expect(store.projects.allSatisfy { !$0.isMissing })
        try folder.delete("later")
        #expect(await eventually { texts(.coding) == [] && store.projects.last?.isMissing == true })
    }
}
