import Foundation

/// What a notes file and the project list have in common: a version and one list, inside an object
/// whose other fields are kept.
private struct VersionedList {
    static let version = 1

    private(set) var root: RawJSON
    let listName: String
    /// While set, the file must not be written.
    private(set) var problem: NotesProblem?

    var elements: [RawJSON] {
        get { root[listName]?.elements ?? [] }
        set { root[listName] = .array(newValue) }
    }

    /// `data` is nil for a file that does not exist.
    init(data: Data?, listName: String) {
        self.listName = listName
        root = .object([])
        guard let data else {
            root["version"] = RawJSON(Self.version)
            root[listName] = .array([])
            return
        }
        do {
            root = try RawJSON(parsing: data)
        } catch {
            problem = .notJSON(line: error.line)
            return
        }
        guard let version = root["version"]?.integer, version >= 1 else {
            problem = .invalid("has no valid “version”")
            return
        }
        if version > Self.version {
            problem = .newerVersion(version)
        } else if root[listName]?.elements == nil {
            problem = .invalid("has no list of “\(listName)”")
        }
    }

    func requireNoProblem() throws(NotesProblem) {
        if let problem { throw problem }
    }

    func data() throws(NotesProblem) -> Data {
        try requireNoProblem()
        return Data((root.text + "\n").utf8)
    }
}

/// A notes file. Changing one note leaves everything else in it as it was.
struct NotesDocument {
    /// A note taken out, with what is needed to put it back.
    struct Removed {
        fileprivate let raw: RawJSON
        fileprivate let index: Int
        /// Whether other notes had the same id.
        fileprivate let wasRepeated: Bool
    }

    private var list: VersionedList
    /// The notes that can be read, in the file's order. The others stay in the file.
    private(set) var notes: [Note] = []

    var problem: NotesProblem? { list.problem }

    init(data: Data?) {
        list = VersionedList(data: data, listName: "notes")
        readNotes()
    }

    func data() throws(NotesProblem) -> Data { try list.data() }

    mutating func append(_ note: Note) throws(NotesProblem) {
        try list.requireNoProblem()
        var raw = RawJSON.object([])
        raw["id"] = RawJSON(note.id)
        raw["text"] = RawJSON(note.text)
        if let created = note.created { raw["created"] = RawJSON(NoteTime.string(created)) }
        if let updated = note.updated { raw["updated"] = RawJSON(NoteTime.string(updated)) }
        if case .at(let date) = note.completed { raw["completed"] = RawJSON(NoteTime.string(date)) }
        if let place = note.place {
            raw["file"] = RawJSON(place.file)
            raw["line"] = RawJSON(place.line)
            if let lineText = place.lineText, !lineText.isEmpty { raw["lineText"] = RawJSON(lineText) }
        }
        list.elements.append(raw)
        readNotes()
    }

    /// Where `note` is in the list now, for the functions below. Its id decides. If several notes have the
    /// same one, the text has to be the same too, so that a change never hits another note.
    func index(of note: Note) -> Int? {
        let indices = list.elements.indices.filter { list.elements[$0]["id"]?.string == note.id && Self.note(list.elements[$0]) != nil }
        if indices.count == 1, note.repetition == nil { return indices[0] }
        let same = indices.filter { list.elements[$0]["text"]?.string == note.text }
        return same.first { $0 == note.repetition.flatMap { indices.indices.contains($0) ? indices[$0] : nil } } ?? same.first
    }

    mutating func setText(_ text: String, at index: Int, now: Date) throws(NotesProblem) {
        try list.requireNoProblem()
        list.elements[index]["text"] = RawJSON(text)
        list.elements[index]["updated"] = RawJSON(NoteTime.string(now))
        readNotes()
    }

    /// Does nothing if the note is like that already, so the time it was completed stays.
    mutating func setCompleted(_ isCompleted: Bool, at index: Int, now: Date) throws(NotesProblem) {
        try list.requireNoProblem()
        guard (Self.completion(list.elements[index]) != nil) != isCompleted else { return }
        if isCompleted {
            list.elements[index]["completed"] = RawJSON(NoteTime.string(now))
        } else {
            list.elements[index].remove("completed")
        }
        readNotes()
    }

    /// For a line that may hold a secret.
    mutating func removeLineText(at index: Int) throws(NotesProblem) {
        try list.requireNoProblem()
        list.elements[index].remove("lineText")
        readNotes()
    }

    mutating func remove(at index: Int) throws(NotesProblem) -> Removed {
        try list.requireNoProblem()
        let wasRepeated = note(at: index).flatMap { note in notes.first { $0.id == note.id }?.repetition } != nil
        let removed = Removed(raw: list.elements.remove(at: index), index: index, wasRepeated: wasRepeated)
        readNotes()
        return removed
    }

    /// Puts a note back where it was, unless it is there again already. Returns where it is now.
    @discardableResult mutating func restore(_ removed: Removed) throws(NotesProblem) -> Int {
        try list.requireNoProblem()
        if !removed.wasRepeated, let index = list.elements.firstIndex(where: { $0["id"]?.string == removed.raw["id"]?.string }) {
            return index
        }
        let index = min(removed.index, list.elements.count)
        list.elements.insert(removed.raw, at: index)
        readNotes()
        return index
    }

    /// The note at `index`, which came from one of the functions above.
    func note(at index: Int) -> Note? { Self.note(list.elements[index]) }

    private mutating func readNotes() {
        notes = list.elements.compactMap(Self.note)
        let counts = Dictionary(notes.map { ($0.id, 1) }, uniquingKeysWith: +)
        guard counts.count < notes.count else { return }
        var seen: [String: Int] = [:]
        for index in notes.indices where counts[notes[index].id, default: 1] > 1 {
            notes[index].repetition = seen[notes[index].id, default: 0]
            seen[notes[index].id, default: 0] += 1
        }
    }

    /// Nil without an id or a text. Other flaws only lose what they are about.
    private static func note(_ raw: RawJSON) -> Note? {
        guard let id = raw["id"]?.string, !id.isEmpty, let text = raw["text"]?.string else { return nil }
        var note = Note(id: id, text: text, created: raw["created"]?.string.flatMap(NoteTime.date),
                        updated: raw["updated"]?.string.flatMap(NoteTime.date), completed: completion(raw))
        // A `file` that is no text can't be a place, but still makes it a coding note.
        if let file = raw["file"], file != .token("null") {
            let line = raw["line"]?.integer ?? 1
            let lineText = raw["lineText"]?.string
            note.place = CodePlace(file: file.string ?? "", line: max(line, 1), lineText: lineText?.isEmpty == true ? nil : lineText)
        }
        return note
    }

    /// Only a note without the field is open, so one that can't be read counts. `null` and `false` say open in so many words.
    private static func completion(_ raw: RawJSON) -> Note.Completion? {
        guard let value = raw["completed"], value != .token("null"), value != .token("false") else { return nil }
        return value.string.flatMap(NoteTime.date).map(Note.Completion.at) ?? .unknown
    }
}

/// `projects.json`: the folders to look for notes in.
struct ProjectsDocument {
    private var list: VersionedList
    /// Each once, without a "/" at the end.
    private(set) var paths: [String] = []

    var problem: NotesProblem? { list.problem }

    init(data: Data?) {
        list = VersionedList(data: data, listName: "projects")
        readPaths()
    }

    func data() throws(NotesProblem) -> Data { try list.data() }

    /// Does nothing if the folder is there already.
    mutating func add(_ path: String) throws(NotesProblem) {
        try list.requireNoProblem()
        let path = Self.trimmed(path)
        guard !paths.contains(path) else { return }
        list.elements.append(RawJSON(path))
        readPaths()
    }

    mutating func remove(_ path: String) throws(NotesProblem) {
        try list.requireNoProblem()
        list.elements.removeAll { $0.string.map(Self.trimmed) == Self.trimmed(path) }
        readPaths()
    }

    private mutating func readPaths() {
        paths = []
        for raw in list.elements {
            // Anything but a full path is skipped, and stays in the file.
            guard let path = raw.string, path.hasPrefix("/") else { continue }
            if !paths.contains(Self.trimmed(path)) { paths.append(Self.trimmed(path)) }
        }
    }

    private static func trimmed(_ path: String) -> String {
        var path = path
        while path.count > 1, path.hasSuffix("/") { path.removeLast() }
        return path
    }
}
