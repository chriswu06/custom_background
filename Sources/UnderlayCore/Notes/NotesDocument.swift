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

    /// Keeps the first problem.
    mutating func report(_ reason: String) { problem = problem ?? .invalid(reason) }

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
    }

    private var list: VersionedList
    /// The notes that can be read, in the file's order.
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
        raw["created"] = RawJSON(NoteTime.string(note.created))
        raw["updated"] = RawJSON(NoteTime.string(note.updated))
        if let place = note.place {
            raw["file"] = RawJSON(place.file)
            raw["line"] = RawJSON(place.line)
            if let lineText = place.lineText { raw["lineText"] = RawJSON(lineText) }
        }
        list.elements.append(raw)
        readNotes()
    }

    mutating func setText(_ text: String, of id: String, now: Date) throws(NotesProblem) {
        try list.requireNoProblem()
        guard let index = index(of: id) else { return }
        list.elements[index]["text"] = RawJSON(text)
        list.elements[index]["updated"] = RawJSON(NoteTime.string(now))
        readNotes()
    }

    /// Nil if there is no such note.
    mutating func remove(_ id: String) throws(NotesProblem) -> Removed? {
        try list.requireNoProblem()
        guard let index = index(of: id) else { return nil }
        let removed = Removed(raw: list.elements.remove(at: index), index: index)
        readNotes()
        return removed
    }

    /// Puts a note back where it was, unless it is there again already.
    mutating func restore(_ removed: Removed) throws(NotesProblem) {
        try list.requireNoProblem()
        guard let id = removed.raw["id"]?.string, index(of: id) == nil else { return }
        list.elements.insert(removed.raw, at: min(removed.index, list.elements.count))
        readNotes()
    }

    private func index(of id: String) -> Int? { list.elements.firstIndex { $0["id"]?.string == id } }

    private mutating func readNotes() {
        notes = []
        var ids = Set<String>()
        for (index, raw) in list.elements.enumerated() {
            switch Self.note(raw) {
            case .success(let note) where !ids.insert(note.id).inserted:
                list.report("has two notes with the id “\(note.id)”")
            case .success(let note): notes.append(note)
            case .failure(let flaw): list.report("has no valid “\(flaw.field)” in note \(index + 1)")
            }
        }
    }

    private struct Flaw: Error { let field: String }

    private static func note(_ raw: RawJSON) -> Result<Note, Flaw> {
        guard let id = raw["id"]?.string, !id.isEmpty else { return .failure(Flaw(field: "id")) }
        guard let text = raw["text"]?.string else { return .failure(Flaw(field: "text")) }
        guard let created = raw["created"]?.string.flatMap(NoteTime.date) else { return .failure(Flaw(field: "created")) }
        guard let updated = raw["updated"]?.string.flatMap(NoteTime.date) else { return .failure(Flaw(field: "updated")) }
        var note = Note(id: id, text: text, created: created, updated: updated)
        guard raw["file"] != nil || raw["line"] != nil else { return .success(note) }
        guard let file = raw["file"]?.string else { return .failure(Flaw(field: "file")) }
        guard let line = raw["line"]?.integer, line >= 1 else { return .failure(Flaw(field: "line")) }
        if let lineText = raw["lineText"], lineText.string == nil { return .failure(Flaw(field: "lineText")) }
        note.place = CodePlace(file: file, line: line, lineText: raw["lineText"]?.string)
        return .success(note)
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
            guard let path = raw.string, path.hasPrefix("/") else {
                list.report("lists something that is not a folder's full path")
                continue
            }
            if !paths.contains(Self.trimmed(path)) { paths.append(Self.trimmed(path)) }
        }
    }

    private static func trimmed(_ path: String) -> String {
        var path = path
        while path.count > 1, path.hasSuffix("/") { path.removeLast() }
        return path
    }
}
