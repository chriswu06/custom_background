import Foundation
import Testing
@testable import UnderlayCore

/// One section per rule of docs/notes-format.md.
@Suite struct NotesFormatTests {
    let folder: NotesFolder
    let now = Date(timeIntervalSince1970: 1_797_106_500) // 2026-12-12T20:15:00Z

    init() throws { folder = try NotesFolder() }

    private func document(_ text: String) -> NotesDocument { NotesDocument(data: Data(text.utf8)) }
    private func text(_ document: NotesDocument) throws -> String { String(decoding: try document.data(), as: UTF8.self) }

    // MARK: Rule 1: UTF-8 JSON, two spaces, new notes at the end

    @Test func rule1_aNewFileLooksLikeTheExample() throws {
        var document = NotesDocument(data: nil)
        try document.append(Note(id: "6f1c2a52-8d0e-4c0b-9d0e-0d7c2f1b5a11", text: "Retry once before showing the error.",
                                 created: now, updated: now,
                                 place: CodePlace(file: "Sources/App/Client.swift", line: 42, lineText: "throw ClientError.offline")))
        #expect(try text(document) == """
        {
          "version": 1,
          "notes": [
            {
              "id": "6f1c2a52-8d0e-4c0b-9d0e-0d7c2f1b5a11",
              "text": "Retry once before showing the error.",
              "created": "2026-12-12T20:15:00Z",
              "updated": "2026-12-12T20:15:00Z",
              "file": "Sources/App/Client.swift",
              "line": 42,
              "lineText": "throw ClientError.offline"
            }
          ]
        }

        """)
    }

    @Test func rule1_newNotesGoToTheEnd() throws {
        var document = document(notesJSON([("a", fields("one")), ("b", fields("two"))]))
        try document.append(Note(id: "c", text: "é 😀\nthird", created: now, updated: now))
        #expect(document.notes.map(\.id) == ["a", "b", "c"])
        #expect(NotesDocument(data: try document.data()).notes.last?.text == "é 😀\nthird")
        #expect(try !text(document).contains("\"file\""))
    }

    @Test func rule1_newIDsAreLowercaseUUIDs() {
        let id = Note.newID()
        #expect(UUID(uuidString: id) != nil && id == id.lowercased())
    }

    // MARK: Rule 2: keep what you don't know

    private let unknown = """
    {
      "$schema": "x\\/y",
      "version": 1.0,
      "notes": [
        {
          "color": {
            "z": 1.50,
            "a": [
              1e3,
              "\\u00e9"
            ]
          },
          "id": "a",
          "text": "one",
          "created": "2026-12-01T09:00:00Z",
          "updated": "2026-12-01T10:00:00Z",
          "pinned": null
        },
        {
          "text": "two",
          "id": "b",
          "updated": "2026-12-01T10:00:00Z",
          "created": "2026-12-01T09:00:00Z",
          "big": 12345678901234567890123
        }
      ],
      "tool": {}
    }

    """

    @Test func rule2_unknownFieldsNumbersAndOrderSurviveEveryChange() throws {
        var document = document(unknown)
        #expect(try text(document) == unknown)
        try document.setText("new", of: "a", now: now)
        var expected = unknown.replacingOccurrences(of: #""text": "one""#, with: #""text": "new""#)
        let range = try #require(expected.range(of: "2026-12-01T10:00:00Z"))
        expected.replaceSubrange(range, with: "2026-12-12T20:15:00Z")
        #expect(try text(document) == expected)

        let removed = try #require(try document.remove("a"))
        try document.restore(removed)
        #expect(try text(document) == expected)
    }

    @Test func rule2_projectsKeepUnknownFieldsToo() throws {
        let source = "{\n  \"version\": 1,\n  \"projects\": [\n    \"/a\"\n  ],\n  \"sort\": 1.0\n}\n"
        var document = ProjectsDocument(data: Data(source.utf8))
        try document.add("/b")
        try document.remove("/b")
        #expect(String(decoding: try document.data(), as: UTF8.self) == source)
    }

    // MARK: Rule 3: one note at a time (reading again before writing is tested with the store)

    @Test func rule3_onlyTheNamedNoteChanges() throws {
        var document = document(notesJSON([("a", fields("one")), ("b", fields("two"))]))
        let before = document.notes
        try document.setText("changed", of: "b", now: now)
        #expect(document.notes[0] == before[0])
        #expect(document.notes[1].text == "changed")
        #expect(document.notes[1].updated == now)
        #expect(document.notes[1].created == before[1].created)
        #expect(try document.remove("nobody") == nil)
        #expect(document.notes.count == 2)
    }

    // MARK: Rule 4: atomic writes

    @Test func rule4_theFileIsReplacedAndNothingIsLeftBehind() throws {
        let path = try folder.write("old", to: "p/.underlay-notes.json")
        try FileManager.default.setAttributes([.posixPermissions: 0o640], ofItemAtPath: path)
        let reader = try #require(FileHandle(forReadingAtPath: path))
        try NotesFileIO.replace(path, with: Data("new".utf8))
        // Someone who had the old file open still reads all of it.
        #expect(try reader.readToEnd() == Data("old".utf8))
        #expect(folder.read("p/.underlay-notes.json") == "new")
        #expect(folder.names(in: "p") == [".underlay-notes.json"])
        #expect(try FileManager.default.attributesOfItem(atPath: path)[.posixPermissions] as? Int == 0o640)
    }

    @Test func rule4_aFailedWriteLeavesTheOldFile() throws {
        let path = try folder.write("old", to: "p/.underlay-notes.json")
        try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: folder.path("p"))
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: folder.path("p")) }
        #expect(throws: NotesProblem.self) { try NotesFileIO.replace(path, with: Data("new".utf8)) }
        #expect(folder.read("p/.underlay-notes.json") == "old")
        #expect(folder.names(in: "p") == [".underlay-notes.json"])
    }

    @Test func rule4_aLockedFileStays() throws {
        let path = try folder.write("old", to: "p/.underlay-notes.json")
        try FileManager.default.setAttributes([.posixPermissions: 0o400], ofItemAtPath: path)
        #expect(throws: NotesProblem.self) { try NotesFileIO.replace(path, with: Data("new".utf8)) }
        #expect(folder.read("p/.underlay-notes.json") == "old")
    }

    @Test func rule4_theProjectFolderIsNeverCreated() {
        #expect(throws: NotesProblem.self) {
            try NotesFileIO.replace(folder.path("gone/.underlay-notes.json"), with: Data())
        }
        #expect(folder.names(in: "") == [])
    }

    // MARK: Rule 5: never overwrite a file you can't read

    @Test(arguments: [
        "", "nope", "[]", "{}", #"{"version":1}"#, #"{"notes":[]}"#, #"{"version":"1","notes":[]}"#,
        #"{"version":0,"notes":[]}"#, #"{"version":1.5,"notes":[]}"#, #"{"version":1,"notes":{}}"#,
        #"{"version":1,"notes":[5]}"#, #"{"version":1,"notes":[{}]}"#,
        notesJSON([("", fields("no id"))]),
        notesJSON([("a", fields("one")), ("a", fields("same id"))]),
        notesJSON([("a", #""text":5,"created":"2026-12-01T09:00:00Z","updated":"2026-12-01T09:00:00Z""#)]),
        notesJSON([("a", #""text":"no dates""#)]),
        notesJSON([("a", fields("x", updated: "yesterday"))]),
        notesJSON([("a", fields("x", updated: "2026-02-31T10:00:00Z"))]),
        notesJSON([("a", fields("x", more: #""file":"a.swift""#))]),
        notesJSON([("a", fields("x", more: #""line":1"#))]),
        notesJSON([("a", fields("x", more: #""file":"a.swift","line":"1""#))]),
        notesJSON([("a", fields("x", more: #""file":"a.swift","line":0"#))]),
        notesJSON([("a", fields("x", more: #""file":"a.swift","line":1,"lineText":7"#))]),
    ])
    func rule5_anInvalidFileRefusesEveryChange(source: String) throws {
        var document = document(source)
        #expect(document.problem != nil)
        #expect(throws: NotesProblem.self) {
            try document.append(Note(id: "n", text: "", created: now, updated: now))
        }
        #expect(throws: NotesProblem.self) { try document.setText("x", of: "a", now: now) }
        #expect(throws: NotesProblem.self) { try document.remove("a") }
        #expect(throws: NotesProblem.self) { try document.data() }
    }

    @Test func rule5_theGoodNotesOfAnInvalidFileCanStillBeRead() {
        let document = document(notesJSON([("a", fields("good")), ("b", #""text":"no dates""#)]))
        #expect(document.notes.map(\.text) == ["good"])
        #expect(document.problem?.message.contains("note 2") == true)
    }

    @Test func rule5_anInvalidProjectListRefusesChanges() {
        for source in ["", "{}", #"{"version":1,"projects":["relative"]}"#, #"{"version":1,"projects":[1]}"#] {
            var document = ProjectsDocument(data: Data(source.utf8))
            #expect(document.problem != nil)
            #expect(throws: NotesProblem.self) { try document.add("/a") }
        }
    }

    @Test func rule5_whatIsNotAnOrdinaryFileIsNotRead() throws {
        mkfifo(folder.path("pipe"), 0o600) // reading one would never end
        #expect(throws: NotesProblem.self) { try NotesFileIO.read(folder.path("pipe")) }
        #expect(throws: NotesProblem.self) { try NotesFileIO.read(folder.root) }
        #expect(try NotesFileIO.read(folder.path("missing")) == nil)
        #expect(try NotesFileIO.read(folder.path("missing/too")) == nil)
    }

    // MARK: Rule 6: a higher version is read-only

    @Test func rule6_aHigherVersionIsShownButNotChanged() throws {
        var document = document(notesJSON(version: "2", [("a", fields("from the future"))]))
        #expect(document.problem == .newerVersion(2))
        #expect(document.notes.map(\.text) == ["from the future"])
        #expect(throws: NotesProblem.newerVersion(2)) { try document.setText("x", of: "a", now: now) }
        #expect(throws: NotesProblem.newerVersion(2)) { try document.data() }
        var projects = ProjectsDocument(data: Data(#"{"version":2,"projects":["/a"]}"#.utf8))
        #expect(projects.paths == ["/a"])
        #expect(throws: NotesProblem.newerVersion(2)) { try projects.remove("/a") }
    }

    // MARK: Rule 7: finding a line that moved

    @Test func rule7_theNearestLineWithTheTextIsUsed() {
        func find(_ line: Int, _ text: String?, _ lines: [String]) -> Int {
            CodeLines(lines).find(CodePlace(file: "f", line: line, lineText: text))
        }
        let lines = ["x", "  a", "b", "c", "a\t", "d"]
        #expect(find(5, "a", lines) == 5)
        #expect(find(4, "a", lines) == 5)
        #expect(find(3, "a", lines) == 2)
        #expect(find(1, "d", lines) == 6)
        #expect(find(99, "a", lines) == 5)
        #expect(find(3, "gone", lines) == 3)
        #expect(find(99, "gone", lines) == 6)
        #expect(find(3, nil, lines) == 3)
        #expect(find(99, nil, lines) == 6)
        #expect(find(3, "a", ["x", "a", "b", "a"]) == 4) // both one away: code usually moves down
        #expect(find(7, "a", []) == 1)
        #expect(find(.max, "a", lines) == 5)
        #expect(find(.max, "gone", lines) == 6)
    }

    @Test func rule7_linesAreCountedAsAnEditorDoes() {
        func split(_ text: String) -> [String] { CodeLines(data: Data(text.utf8)).lines }
        #expect(split("a\nb") == ["a", "b"])
        #expect(split("a\r\nb\rc\n") == ["a", "b", "c", ""])
        #expect(split("") == [""])
        #expect(split("\u{FEFF}a") == ["a"])
        #expect(split("a\u{2028}b") == ["a\u{2028}b"])
    }

    @Test func rule7_lookingDoesNotChangeTheFile() throws {
        try folder.write("new\nfirst\n", to: "p/a.swift")
        let source = notesJSON([("a", fields("x", more: #""file":"a.swift","line":1,"lineText":"first""#))])
        try folder.write(source, to: "p/.underlay-notes.json")
        try folder.write(#"{"version":1,"projects":["\#(folder.path("p"))"]}"#, to: "Underlay/projects.json")
        let snapshot = NotesSnapshot.read(folder.files)
        #expect(snapshot.coding.first?.spot == .found(path: folder.path("p/a.swift"), line: 2, text: "first"))
        #expect(folder.read("p/.underlay-notes.json") == source)
    }

    // MARK: Rule 8: don't trust paths

    private func spot(_ file: String, line: Int = 1) -> NoteSpot {
        NoteSpot.find(CodePlace(file: file, line: line, lineText: nil), in: folder.path("p"))
    }

    @Test func rule8_placesOutsideTheProjectAreIgnored() throws {
        try folder.write("secret", to: "outside/secret.txt")
        try folder.write("in", to: "p/src/in.txt")
        try folder.write("in", to: "p/notes..md")
        try FileManager.default.createSymbolicLink(atPath: folder.path("p/file"), withDestinationPath: folder.path("outside/secret.txt"))
        try FileManager.default.createSymbolicLink(atPath: folder.path("p/dir"), withDestinationPath: folder.path("outside"))
        try FileManager.default.createSymbolicLink(atPath: folder.path("p/dangling"), withDestinationPath: folder.path("outside/none"))
        try FileManager.default.createSymbolicLink(atPath: folder.path("p/inner"), withDestinationPath: folder.path("p/src"))
        for file in [folder.path("p/src/in.txt"), "/etc/hosts", "../outside/secret.txt", "src/../src/in.txt", "..", "",
                     "file", "dir/secret.txt", "dir/none.txt", "dangling", "src/in.txt\0x"] {
            #expect(spot(file) == .ignored, "\(file)")
        }
        #expect(spot("src/in.txt") == .found(path: folder.path("p/src/in.txt"), line: 1, text: "in"))
        #expect(spot("inner/in.txt") == .found(path: folder.path("p/inner/in.txt"), line: 1, text: "in"))
        #expect(spot("notes..md") == .found(path: folder.path("p/notes..md"), line: 1, text: "in"))
        #expect(spot("src/none.txt") == .missing)
        #expect(spot("src") == .missing)
    }

    @Test func rule8_aProjectReachedThroughALinkWorks() throws {
        try folder.write("in", to: "real/a.txt")
        try FileManager.default.createSymbolicLink(atPath: folder.path("p"), withDestinationPath: folder.path("real"))
        #expect(spot("a.txt") == .found(path: folder.path("p/a.txt"), line: 1, text: "in"))
    }

    // MARK: projects.json and times

    @Test func projectsAreListedOnce() throws {
        var document = ProjectsDocument(data: nil)
        try document.add("/a/b/")
        try document.add("/a/b")
        try document.add("/a/c")
        #expect(document.paths == ["/a/b", "/a/c"])
        #expect(String(decoding: try document.data(), as: UTF8.self)
            == "{\n  \"version\": 1,\n  \"projects\": [\n    \"/a/b\",\n    \"/a/c\"\n  ]\n}\n")
        document = ProjectsDocument(data: Data(#"{"version":1,"projects":["/a/","/b","/a"]}"#.utf8))
        #expect(document.paths == ["/a", "/b"])
        try document.remove("/a")
        #expect(document.paths == ["/b"])
    }

    @Test func times() {
        #expect(NoteTime.string(now) == "2026-12-12T20:15:00Z")
        #expect(NoteTime.date("2026-12-12T20:15:00Z") == now)
        // Easy for another tool to write by mistake, and clear enough to read.
        #expect(NoteTime.date("2026-12-12T20:15:00.123Z") == now)
        for wrong in ["2026-12-12", "2026-12-12T20:15:00", "2026-12-12T20:15:00+01:00", "2026-13-12T20:15:00Z", " 2026-12-12T20:15:00Z", ""] {
            #expect(NoteTime.date(wrong) == nil, "\(wrong)")
        }
    }
}
