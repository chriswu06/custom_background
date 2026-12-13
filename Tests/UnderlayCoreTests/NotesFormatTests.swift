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

    private func index(_ id: String, in document: NotesDocument) throws -> Int {
        let note = try #require(document.notes.first { $0.id == id })
        return try #require(document.index(of: note))
    }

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
        try document.setText("new", at: index("a", in: document), now: now)
        var expected = unknown.replacingOccurrences(of: #""text": "one""#, with: #""text": "new""#)
        let range = try #require(expected.range(of: "2026-12-01T10:00:00Z"))
        expected.replaceSubrange(range, with: "2026-12-12T20:15:00Z")
        #expect(try text(document) == expected)

        let removed = try document.remove(at: index("a", in: document))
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
        try document.setText("changed", at: index("b", in: document), now: now)
        #expect(document.notes[0] == before[0])
        #expect(document.notes[1].text == "changed")
        #expect(document.notes[1].updated == now)
        #expect(document.notes[1].created == before[1].created)
        #expect(document.index(of: Note(id: "nobody", text: "two", created: now, updated: now)) == nil)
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
        #"{"version":-1,"notes":[]}"#, #"{"version":null,"notes":[]}"#,
    ])
    func rule5_anInvalidFileRefusesEveryChange(source: String) throws {
        var document = document(source)
        #expect(document.problem != nil)
        #expect(throws: NotesProblem.self) {
            try document.append(Note(id: "n", text: "", created: now, updated: now))
        }
        #expect(throws: NotesProblem.self) { try document.setText("x", at: 0, now: now) }
        #expect(throws: NotesProblem.self) { try document.setCompleted(true, at: 0, now: now) }
        #expect(throws: NotesProblem.self) { try document.remove(at: 0) }
        #expect(throws: NotesProblem.self) { try document.data() }
    }

    /// Without an id or a text a note is skipped, but it stays in the file and the others can be changed.
    @Test func rule5_aBrokenNoteIsSkippedAndKept() throws {
        let broken = [#"5"#, #"null"#, #"{}"#, #"{"text":"no id"}"#, #"{"id":"","text":"empty id"}"#, #"{"id":7,"text":"id"}"#,
                      #"{"id":"x"}"#, #"{"id":"y","text":5,"mine":1.0}"#]
        var document = document(#"{"version":1,"notes":[\#(broken.joined(separator: ",")),{"id":"a","text":"good"}]}"#)
        #expect(document.problem == nil)
        #expect(document.notes.map(\.text) == ["good"])
        try document.setText("changed", at: index("a", in: document), now: now)
        let elements = try #require(try RawJSON(parsing: document.data())["notes"]?.elements)
        #expect(try elements.dropLast().map(\.text) == broken.map { try RawJSON(parsing: Data($0.utf8)).text })
        #expect(document.notes.map(\.text) == ["changed"])
    }

    @Test(arguments: ["", #","line":0"#, #","line":-3"#, #","line":"7""#, #","line":1.5"#, #","line":null"#])
    func rule5_aCodingNoteWithoutAGoodLineIsAtLineOne(line: String) {
        let document = document(notesJSON([("a", fields("x", more: #""file":"a.swift"\#(line)"#))]))
        #expect(document.problem == nil)
        #expect(document.notes.first?.place == CodePlace(file: "a.swift", line: 1, lineText: nil))
    }

    /// The page does not say what to do with these. They are shown, and stay as they are until a person changes them.
    @Test func brokenTimesAreKept() throws {
        let source = notesJSON([("a", #""text":"x","created":5,"updated":"2026-02-31T10:00:00Z""#), ("b", #""text":"y""#)])
        var document = document(source)
        #expect(document.problem == nil)
        #expect(document.notes.map(\.text) == ["x", "y"])
        #expect(document.notes.allSatisfy { $0.created == nil && $0.updated == nil })
        try document.setCompleted(true, at: 0, now: now)
        #expect(try text(document).contains(#""updated": "2026-02-31T10:00:00Z""#))
        try document.setText("z", at: 0, now: now)
        #expect(document.notes.first?.updated == now)
        #expect(try text(document).contains(#""created": 5"#))
    }

    /// Nor with these. Each is shown, and its text tells them apart, so that a change never hits the wrong one.
    @Test func notesWithTheSameIDAreToldApart() throws {
        var document = document(notesJSON([("a", fields("one")), ("a", fields("two")), ("b", fields("three"))]))
        #expect(document.problem == nil)
        let notes = document.notes
        #expect(notes.map(\.text) == ["one", "two", "three"])
        #expect(notes.map { document.index(of: $0) } == [0, 1, 2])
        #expect(Set(notes.map { NoteKey(source: .general, note: $0) }).count == 3)
        let removed = try document.remove(at: 0)
        #expect(document.index(of: notes[0]) == nil) // "two" is not it
        #expect(document.index(of: notes[1]) == 0)
        try document.restore(removed)
        #expect(document.notes == notes)
    }

    @Test func rule5_aWrongProjectIsSkippedAndKept() throws {
        var document = ProjectsDocument(data: Data(#"{"version":1,"projects":["relative",1,"/a"]}"#.utf8))
        #expect(document.problem == nil)
        #expect(document.paths == ["/a"])
        try document.add("/b")
        #expect(try RawJSON(parsing: document.data())["projects"]?.elements?.map(\.text) == [#""relative""#, "1", #""/a""#, #""/b""#])
    }

    @Test func rule5_anInvalidProjectListRefusesChanges() {
        for source in ["", "{}", #"{"version":1}"#, #"{"version":0,"projects":[]}"#, #"{"version":1,"projects":"/a"}"#] {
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
        #expect(throws: NotesProblem.newerVersion(2)) { try document.setText("x", at: 0, now: now) }
        #expect(throws: NotesProblem.newerVersion(2)) { try document.data() }
        var projects = ProjectsDocument(data: Data(#"{"version":2,"projects":["/a"]}"#.utf8))
        #expect(projects.paths == ["/a"])
        #expect(throws: NotesProblem.newerVersion(2)) { try projects.remove("/a") }
    }

    // MARK: Rule 7: finding a line that moved

    /// The table of "Finding the line", as it stands there.
    @Test(arguments: [(2, "b", 2), (3, "b", 2), (5, "b", 4), (1, "x", 1), (9, "x", 5), (9, "b", 4), (3, nil, 3)] as [(Int, String?, Int)])
    func rule7_theExamplesOfTheFormat(line: Int, lineText: String?, expected: Int) {
        for lineBreak in ["\n", "\r\n"] {
            let lines = CodeLines(data: Data(["a", "b", "c", "b", "d"].joined(separator: lineBreak).utf8))
            #expect(lines.find(CodePlace(file: "f", line: line, lineText: lineText)) == expected)
        }
    }

    @Test func rule7_comparingIsExact() {
        func find(_ text: String?, _ lines: [String]) -> Int {
            CodeLines(lines).find(CodePlace(file: "f", line: 1, lineText: text))
        }
        #expect(find("a b", ["x", " \t a b\t "]) == 2)
        #expect(find("A", ["x", "a"]) == 1)
        #expect(find("a b", ["x", "a  b"]) == 1)
        #expect(find("a", ["x", "\u{A0}a"]) == 1) // only spaces and tabs are removed
        #expect(find("a", ["x", "a\u{B}"]) == 1)
        #expect(find("\u{E9}", ["x", "e\u{301}"]) == 1) // looks the same, but is written differently
        #expect(find("a", []) == 1)
        func far(_ text: String) -> Int { CodeLines(["a", "b"]).find(CodePlace(file: "f", line: .max, lineText: text)) }
        #expect(far("a") == 1 && far("x") == 2)
    }

    @Test func rule7_linesEndWithALineFeed() {
        func split(_ text: String) -> [String] { CodeLines(data: Data(text.utf8)).lines }
        #expect(split("a\nb") == ["a", "b"])
        #expect(split("a\r\nb\rc\n") == ["a", "b\rc", ""])
        #expect(split("") == [""])
        #expect(split("\u{FEFF}a") == ["a"])
        #expect(split("a\u{2028}b") == ["a\u{2028}b"])
    }

    @Test(arguments: [#""""#, "null", "7"])
    func rule7_anEmptyLineTextIsMissing(lineText: String) throws {
        var document = document(notesJSON([("a", fields("x", more: #""file":"a.swift","line":2,"lineText":\#(lineText)"#))]))
        #expect(document.notes.first?.place == CodePlace(file: "a.swift", line: 2, lineText: nil))
        try document.append(Note(id: "b", text: "y", created: now, updated: now, place: CodePlace(file: "a.swift", line: 1, lineText: "")))
        #expect(try RawJSON(parsing: document.data())["notes"]?.elements?.last?["lineText"] == nil)
    }

    @Test func rule7_lookingDoesNotChangeTheFile() throws {
        try folder.write("new\nfirst\n", to: "p/a.swift")
        let source = notesJSON([("a", fields("x", more: #""file":"a.swift","line":1,"lineText":"first""#))])
        try folder.write(source, to: "p/.underlay-notes.json")
        try folder.write(#"{"version":1,"projects":["\#(folder.path("p"))"]}"#, to: "Underlay/projects.json")
        let snapshot = NotesSnapshot.read(folder.files)
        #expect(snapshot.items.first?.spot == .found(path: folder.path("p/a.swift"), line: 2, text: "first"))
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

    // MARK: Rule 9: don't copy secrets

    @Test(arguments: [".env", ".env.local", "config/.ENV.production", ".envrc", "prod.env", "certs/server.pem", "a/b.KEY", "home/.netrc", "id_ed25519"])
    func rule9_filesThatHoldSecrets(file: String) {
        #expect(SecretLines.mayHoldSecret("plain", in: file))
    }

    @Test(arguments: [
        #"password = "hunter2""#, "DB_PASSWORD=hunter2", "passwd: hunter2", #""apiKey": "abc","#, "API_KEY='abc'", "export GITHUB_TOKEN=x",
        "let accessToken = \"x\"", "client_secret: x", "config['token'] = x", "AWS_SECRET_ACCESS_KEY=x", "apikey := `x`", "key = x",
        "signingKey: 'x'", "<password>hunter2</password>", "mysql --password hunter2", "setPassword(\"hunter2\")", "Authorization: Bearer x",
        "DATABASE_URL=postgres://me:hunter2@host/db", "-----BEGIN PRIVATE KEY-----", "x = sk-ant-REDACTED", "ghp_abcdefghijklmnopqrst",
        "AKIAABCDEFGHIJKLMNOP", "return \"9f86d081884c7d659a2feaa0c55ad015a3bf4f1b\"", "pwd=\"x\"", "credentials = load()",
        String(repeating: "var a;", count: 400),
    ])
    func rule9_linesThatMayHoldSecrets(line: String) {
        #expect(SecretLines.mayHoldSecret(line, in: "src/a.swift"))
    }

    @Test(arguments: ["throw ClientError.offline", "var hours = 12.4206", "return Math.min(1, falloff * 1.8);", "keyboard = layout", "return token",
                      "let author = \"Ada\"", "for item in items {", "passenger: 3", "", "let url = \"https://example.com/a/b\""])
    func rule9_ordinaryLines(line: String) {
        #expect(!SecretLines.mayHoldSecret(line, in: "src/environment.swift"))
    }

    @Test func rule9_aLineWithASecretIsFoundButNotShown() throws {
        try folder.write("one\ntoken = abc\n", to: "p/a.txt")
        try folder.write("one\n", to: "p/.env")
        try FileManager.default.createSymbolicLink(atPath: folder.path("p/link"), withDestinationPath: folder.path("p/.env"))
        #expect(spot("a.txt", line: 2) == .found(path: folder.path("p/a.txt"), line: 2, text: nil))
        #expect(spot("a.txt", line: 1) == .found(path: folder.path("p/a.txt"), line: 1, text: "one"))
        #expect(spot(".env") == .found(path: folder.path("p/.env"), line: 1, text: nil))
        #expect(spot("link") == .found(path: folder.path("p/link"), line: 1, text: nil))
    }

    // MARK: Completing

    @Test func completingAndReopening() throws {
        let source = notesJSON([("a", fields("one", more: #""color":1.0"#)), ("b", fields("two"))])
        var document = document(source)
        let before = try text(document)
        #expect(document.notes.first?.completed == nil)
        try document.setCompleted(true, at: 0, now: now)
        #expect(document.notes.first?.completed == .at(now))
        #expect(document.notes.first?.updated != now)
        #expect(try RawJSON(parsing: document.data())["notes"]?.elements?.first?["completed"]?.string == "2026-12-12T20:15:00Z")
        try document.setCompleted(true, at: 0, now: now.addingTimeInterval(60)) // it was already
        #expect(document.notes.first?.completed == .at(now))
        try document.setText("changed", at: 0, now: now)
        #expect(document.notes.first?.completed == .at(now))
        try document.setText("one", at: 0, now: try #require(NoteTime.date("2026-12-01T10:00:00Z")))
        try document.setCompleted(false, at: 0, now: now)
        #expect(try text(document) == before)
    }

    /// "No `completed` field means the note is open", so one that can't be read still means completed.
    @Test func anInvalidCompletedStays() throws {
        for (value, isCompleted) in [(#""yesterday""#, true), ("true", true), ("5", true), (#""""#, true), ("null", false), ("false", false)] {
            var document = document(notesJSON([("a", fields("one", more: #""completed":\#(value)"#))]))
            #expect(document.problem == nil)
            #expect((document.notes.first?.completed != nil) == isCompleted, "\(value)")
            try document.setText("changed", at: 0, now: now)
            #expect(try RawJSON(parsing: document.data())["notes"]?.elements?.first?["completed"]?.text == value)
            try document.setCompleted(isCompleted, at: 0, now: now) // nothing to do
            #expect(try RawJSON(parsing: document.data())["notes"]?.elements?.first?["completed"]?.text == value)
            try document.setCompleted(!isCompleted, at: 0, now: now)
            #expect(document.notes.first?.completed == (isCompleted ? nil : .at(now)))
            #expect(try text(document).contains("completed") == !isCompleted)
        }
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
