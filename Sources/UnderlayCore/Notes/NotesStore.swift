import Foundation
import Observation

public enum NotesList: String, CaseIterable, Identifiable, Sendable {
    case general, coding

    public var id: Self { self }
    public var title: String { self == .general ? "General notes" : "Coding notes" }
}

public enum NotesOpenError: Error, Equatable, Sendable {
    case noVSCode
    case failed(String)
}

/// The notes of every file Underlay knows, and what the user is typing. Files are shared with other
/// tools, so they are read again before each change, and text is never saved over someone else's.
@MainActor @Observable
public final class NotesStore {
    /// How the note being edited was changed by another tool.
    public enum Conflict: Equatable, Sendable {
        case changed, deleted
    }

    public var search = ""
    public private(set) var projects: [NotesProject] = []
    /// False until the files have been read for the first time.
    public private(set) var isLoaded = false

    /// Text being typed, by note. An edit that could not be saved stays here.
    public private(set) var edits: [NoteKey: NoteEdit] = [:]
    public var newNote: NewNote?
    public var newCodingNote: NewCodingNote?

    /// Something the user should know about the last change.
    public private(set) var notice: String?
    /// Why a project could not be added or removed the last time.
    private var projectRefusal: String?

    private var general: [NoteItem] = []
    private var coding: [NoteItem] = []
    private var generalIssue: NotesFileIssue?
    private var codingIssues: [NotesFileIssue] = []
    private var deletions: [Deletion] = []
    private var openProblems: [NoteKey: String] = [:]

    private struct Deletion {
        let source: NoteSource
        let text: String
        let removed: NotesDocument.Removed
    }

    private let files: NotesFiles
    private let drafts: any NotesDraftStorage
    /// Demo mode: nothing outside this folder is used.
    private let allowedFolder: String?
    private let now: () -> Date
    private let openInEditor: (String, Int) throws(NotesOpenError) -> Void

    @ObservationIgnored private var watcher: FolderWatcher?
    /// Bumped by every write, so that a reading from before it is not shown.
    @ObservationIgnored private var writes = 0
    @ObservationIgnored private var isReading = false
    @ObservationIgnored private var readAgain = false
    @ObservationIgnored private var isShutDown = false

    /// `openInEditor` gets a file's full path and a line from 1.
    public init(files: NotesFiles, drafts: any NotesDraftStorage, allowedFolder: String? = nil, now: @escaping () -> Date = Date.init,
                openInEditor: @escaping (String, Int) throws(NotesOpenError) -> Void) {
        self.files = files
        self.drafts = drafts
        self.allowedFolder = allowedFolder.map(NotesFileIO.realPath)
        self.now = now
        self.openInEditor = openInEditor
        restoreDrafts()
    }

    /// Reads the files and follows their changes until `shutDown`.
    public func start() {
        guard watcher == nil else { return }
        watcher = FolderWatcher { [weak self] in
            Task { @MainActor in await self?.reload() }
        }
        Task { await reload() }
    }

    /// Saves what is being typed. What can't be saved is kept for the next launch.
    public func shutDown() {
        finishAll()
        watcher?.stop()
        watcher = nil
        isShutDown = true
    }

    // MARK: Lists

    /// Newest change first. A note being edited is there even if it does not match the search or is gone from its file.
    public func items(_ list: NotesList) -> [NoteItem] {
        let words = search.split(whereSeparator: \.isWhitespace)
        var items = (list == .general ? general : coding).filter { item in
            edits[item.id] != nil || words.allSatisfy { word in
                item.note.text.localizedStandardContains(word)
                    || list == .coding && (item.note.place?.file.localizedStandardContains(word) == true
                        || item.project?.localizedStandardContains(word) == true)
            }
        }
        for (key, edit) in edits where (key.source == .general) == (list == .general) && item(key) == nil {
            items += NotesSnapshot.items([edit.note], in: edit.source)
        }
        return items.enumerated()
            .sorted { ($1.element.note.updated, $0.offset) < ($0.element.note.updated, $1.offset) }
            .map(\.element)
    }

    /// Whether the files have any notes for this list, whatever the search says.
    public func hasNotes(_ list: NotesList) -> Bool { !(list == .general ? general : coding).isEmpty }

    /// Files with a problem, to show above the list.
    public func issues(_ list: NotesList) -> [NotesFileIssue] {
        list == .general ? generalIssue.map { [$0] } ?? [] : codingIssues
    }

    public var canAddGeneralNote: Bool { generalIssue == nil }
    public func canChange(_ item: NoteItem) -> Bool { issue(item.source) == nil }

    private func issue(_ source: NoteSource) -> NotesFileIssue? {
        let path = files.path(source)
        return ([generalIssue].compactMap { $0 } + codingIssues).first { $0.path == path }
    }

    private func item(_ key: NoteKey) -> NoteItem? {
        (key.source == .general ? general : coding).first { $0.id == key }
    }

    public func dismissNotice() { notice = nil }

    // MARK: Reading

    /// Reads all files away from the main thread. Text being typed is not touched.
    public func reload() async {
        readAgain = true
        guard !isReading else { return }
        isReading = true
        while readAgain {
            readAgain = false
            let started = writes
            let files = files
            let snapshot = await Task.detached(priority: .userInitiated) { NotesSnapshot.read(files) }.value
            guard !isShutDown else { break }
            if started == writes { show(snapshot) } else { readAgain = true }
        }
        isReading = false
    }

    private func show(_ snapshot: NotesSnapshot) {
        // Assigning redraws, and most readings find nothing new.
        func set<T: Equatable>(_ path: ReferenceWritableKeyPath<NotesStore, T>, _ value: T) {
            if self[keyPath: path] != value { self[keyPath: path] = value }
        }
        // What was said about opening a note may no longer be true.
        for key in openProblems.keys where item(key) != (snapshot.general + snapshot.coding).first(where: { $0.id == key }) {
            openProblems[key] = nil
        }
        set(\.general, snapshot.general)
        set(\.coding, snapshot.coding)
        set(\.projects, snapshot.projects)
        set(\.generalIssue, snapshot.generalIssue)
        set(\.codingIssues, snapshot.codingIssues)
        set(\.isLoaded, true)
        if watcher?.watch(snapshot.watchedFolders, for: snapshot.watchedPaths) == true { readAgain = true }

        for (key, edit) in edits where !edit.isChanged {
            // An open editor without changes follows the file.
            if let text = item(key)?.note.text {
                if text != edit.base {
                    edits[key]?.base = text
                    edits[key]?.text = text
                }
            } else {
                edits[key] = nil
            }
        }
        if newCodingNote?.path != nil { checkPlace() }
        saveLeftovers()
    }

    /// Tries again what could not be saved before.
    private func saveLeftovers() {
        for (key, edit) in edits where !edit.isBeingTyped { finishEditing(key) }
        if newNote?.isBeingTyped == false { finishNewNote() }
        if let new = newCodingNote, !new.isBeingTyped, new.isComplete { finishNewCodingNote() }
    }

    // MARK: Writing

    /// Reads the file again, changes it and writes it. Throws without writing if it can't be read as notes.
    private func change<T>(_ source: NoteSource,
                           _ body: (inout NotesDocument) throws(NotesProblem) -> T) throws(NotesProblem) -> T {
        let path = files.path(source)
        var document = NotesDocument(data: try NotesFileIO.read(path))
        let before = try document.data()
        let result = try body(&document)
        let after = try document.data()
        if after != before {
            if source == .general { makeOwnFolder() }
            try NotesFileIO.replace(path, with: after)
        }
        writes += 1
        show(document.notes, in: source)
        return result
    }

    private func changeProjects(_ body: (inout ProjectsDocument) throws(NotesProblem) -> Void) throws(NotesProblem) {
        var document = ProjectsDocument(data: try NotesFileIO.read(files.projects))
        let before = try document.data()
        try body(&document)
        let after = try document.data()
        if after != before {
            makeOwnFolder()
            try NotesFileIO.replace(files.projects, with: after)
        }
        writes += 1
        projects = NotesSnapshot.projects(document.paths)
        Task { await reload() } // for their notes
    }

    /// If this fails, the write after it says why.
    private func makeOwnFolder() {
        try? FileManager.default.createDirectory(atPath: (files.general as NSString).deletingLastPathComponent,
                                                 withIntermediateDirectories: true)
    }

    private func show(_ notes: [Note], in source: NoteSource) {
        let old = source == .general ? general : coding
        let known = Dictionary(old.filter { $0.source == source }.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var items: [NoteItem] = []
        for note in notes.reversed() {
            if var item = known[NoteKey(source: source, id: note.id)], item.note.place == note.place || source == .general {
                item.note = note
                if source == .general { item.note.place = nil }
                items.append(item)
            } else {
                items += NotesSnapshot.items([note], in: source)
            }
        }
        if source == .general { general = items } else { coding = old.filter { $0.source != source } + items }
    }

    private func message(_ problem: NotesProblem, _ source: NoteSource) -> String {
        NotesFileIssue(source: source, files: files, problem: problem).message
    }

    // MARK: Editing

    public func startEditing(_ key: NoteKey) {
        guard edits[key] == nil, let item = item(key), canChange(item) else { return }
        finishTyping()
        edits[key] = NoteEdit(source: item.source, note: item.note, base: item.note.text, text: item.note.text)
    }

    public func setText(_ text: String, of key: NoteKey) {
        guard edits[key] != nil, edits[key]?.text != text else { return }
        edits[key]?.text = text
    }

    public func conflict(_ key: NoteKey) -> Conflict? {
        guard let edit = edits[key], edit.isChanged, issue(key.source) == nil, isLoaded else { return nil }
        guard let current = item(key)?.note.text else { return .deleted }
        return current == edit.base || current == edit.text ? nil : .changed
    }

    /// Saves the text. If another tool changed or deleted the note meanwhile, that stays, and the text
    /// becomes a new note. Returns the note that has the text now, or nil if it could not be saved.
    @discardableResult public func finishEditing(_ key: NoteKey) -> NoteKey? {
        guard let edit = edits[key] else { return key }
        guard edit.isChanged else {
            edits[key] = nil
            return key
        }
        let now = now()
        do {
            var conflict: Conflict?
            let id = try change(key.source) { document throws(NotesProblem) in
                let current = document.notes.first { $0.id == key.id }?.text
                if current == edit.text { return key.id }
                if current == edit.base {
                    try document.setText(edit.text, of: key.id, now: now)
                    return key.id
                }
                guard !edit.text.isBlank else { return key.id }
                conflict = current == nil ? .deleted : .changed
                // A place that can't be trusted is not written again.
                var copy = Note(text: edit.text, created: now, updated: now, place: edit.note.place)
                if case .project(let folder) = key.source, let place = copy.place, NoteSpot.find(place, in: folder) == .ignored {
                    copy.place = nil
                }
                try document.append(copy)
                return copy.id
            }
            edits[key] = nil
            switch conflict {
            case .changed: notice = "Another tool changed the note you were editing. Your text was saved as a separate note."
            case .deleted: notice = "Another tool deleted the note you were editing. Your text was saved as a new note."
            case nil: break
            }
            keepDrafts()
            return NoteKey(source: key.source, id: id)
        } catch {
            edits[key]?.problem = message(error, key.source)
            edits[key]?.isBeingTyped = false
            keepDrafts()
            return nil
        }
    }

    /// Gives up text that could not be saved.
    public func discardEdit(_ key: NoteKey) {
        edits[key] = nil
        keepDrafts()
    }

    // MARK: A new general note

    /// Saves the previous one first. If that fails it stays, rather than being lost.
    public func startNewNote() {
        finishTyping()
        guard newNote == nil, canAddGeneralNote else { return }
        newNote = NewNote()
    }

    public func finishNewNote() {
        guard let new = newNote else { return }
        guard !new.isBlank else { return discardNewNote() }
        do {
            let now = now()
            try change(.general) { document throws(NotesProblem) in
                try document.append(Note(text: new.text, created: now, updated: now))
            }
            discardNewNote()
        } catch {
            newNote?.problem = message(error, .general)
            newNote?.isBeingTyped = false
            keepDrafts()
        }
    }

    public func discardNewNote() {
        newNote = nil
        keepDrafts()
    }

    // MARK: A new coding note

    public func startNewCodingNote() {
        finishTyping()
        if newCodingNote == nil { newCodingNote = NewCodingNote() }
    }

    public func chooseFile(_ path: String) {
        guard newCodingNote != nil else { return }
        guard isAllowed(path) else {
            newCodingNote?.problem = Self.demoOnly
            return
        }
        newCodingNote?.path = path
        newCodingNote?.problem = nil
        newCodingNote?.isBeingTyped = true
        checkPlace()
    }

    public func setLine(_ line: String) {
        guard newCodingNote != nil, newCodingNote?.line != line else { return }
        newCodingNote?.line = line
        newCodingNote?.problem = nil
        newCodingNote?.isBeingTyped = true
        checkPlace()
    }

    /// The folder the open panel starts in.
    public var fileFolder: String? {
        newCodingNote?.path.map { ($0 as NSString).deletingLastPathComponent } ?? projects.first { !$0.isMissing }?.path
    }

    public func addSuggestedProject() {
        guard let folder = newCodingNote?.suggestedProject else { return }
        addProject(folder)
        newCodingNote?.problem = projectProblem
    }

    /// Does nothing while something is missing.
    public func finishNewCodingNote() {
        if newCodingNote?.path != nil { checkPlace() } // the file may have changed since
        guard let new = newCodingNote, new.isComplete, let project = new.project, let file = new.file, let line = new.lineNumber
        else { return }
        do {
            // Another tool may have taken it off the list, and the note would not show.
            try changeProjects { document throws(NotesProblem) in
                if !Self.lists(document, project) { try document.add(project) }
            }
        } catch {
            newCodingNote?.problem = NotesFileIssue(projectsOf: files, problem: error).message
            newCodingNote?.isBeingTyped = false
            return keepDrafts()
        }
        do {
            let now = now()
            try change(.project(project)) { document throws(NotesProblem) in
                try document.append(Note(text: new.text, created: now, updated: now,
                                         place: CodePlace(file: file, line: line, lineText: new.lineText)))
            }
            discardNewCodingNote()
        } catch {
            newCodingNote?.problem = message(error, .project(project))
            newCodingNote?.isBeingTyped = false
            keepDrafts()
        }
    }

    public func discardNewCodingNote() {
        newCodingNote = nil
        keepDrafts()
    }

    /// Finds the project of the chosen file, and the line.
    private func checkPlace() {
        guard var new = newCodingNote else { return }
        (new.project, new.file, new.suggestedProject, new.lineNumber, new.lineText, new.lineProblem) = (nil, nil, nil, nil, nil, nil)
        defer { if new != newCodingNote { newCodingNote = new } }
        guard let path = new.path else { return }
        let real = NotesFileIO.realPath(path)
        let owner = projects.filter { !$0.isMissing }
            .map { (path: $0.path, real: NotesFileIO.realPath($0.path)) }
            .filter { NotesFileIO.contains($0.real, real) }
            .max { $0.real.utf8.count < $1.real.utf8.count }
        if let owner {
            new.project = owner.path
            new.file = String(real.dropFirst(owner.real == "/" ? 1 : owner.real.count + 1))
        } else {
            new.suggestedProject = Self.projectFolder(of: path)
        }
        guard !new.line.isEmpty else { return }
        guard let data = (try? NotesFileIO.read(path)).flatMap({ $0 }) else {
            new.lineProblem = "The file can't be read."
            return
        }
        let lines = CodeLines(data: data)
        guard let line = Int(new.line), line >= 1, line <= lines.lines.count else {
            new.lineProblem = lines.lines.count == 1 ? "The file has only line 1." : "Type a line from 1 to \(lines.lines.count)."
            return
        }
        new.lineNumber = line
        new.lineText = lines[line]
    }

    /// The nearest folder above `file` with a Git repository, else the one it is in.
    private static func projectFolder(of file: String) -> String {
        let parent = (file as NSString).deletingLastPathComponent
        var folder = parent
        while folder != "/", !folder.isEmpty {
            if FileManager.default.fileExists(atPath: folder + "/.git") { return folder }
            folder = (folder as NSString).deletingLastPathComponent
        }
        return parent
    }

    // MARK: Ending

    /// Saves everything that can be saved. An unfinished coding note stays to be finished.
    public func finishAll() {
        openProblems = [:]
        finishTyping()
        if newCodingNote?.isEmpty == true { newCodingNote = nil }
        finishNewCodingNote()
        keepDrafts()
    }

    private func finishTyping() {
        for key in edits.keys { finishEditing(key) }
        finishNewNote()
    }

    private func keepDrafts() {
        let unsaved = NotesDrafts(edits: edits.values.filter(\.isChanged),
                                  newNote: newNote?.isBlank == false ? newNote : nil,
                                  newCodingNote: newCodingNote?.isEmpty == false ? newCodingNote : nil)
        let isNothing = unsaved.edits.isEmpty && unsaved.newNote == nil && unsaved.newCodingNote == nil
        let data = isNothing ? nil : try? JSONEncoder().encode(unsaved)
        if data != drafts.data { drafts.data = data }
    }

    private func restoreDrafts() {
        guard let data = drafts.data, let unsaved = try? JSONDecoder().decode(NotesDrafts.self, from: data) else { return }
        for var edit in unsaved.edits {
            edit.isBeingTyped = false
            edits[NoteKey(source: edit.source, id: edit.note.id)] = edit
        }
        newNote = unsaved.newNote
        newNote?.isBeingTyped = false
        newCodingNote = unsaved.newCodingNote
        newCodingNote?.isBeingTyped = false
    }

    // MARK: Deleting

    /// The text of the note that `undoDelete` would bring back.
    public var deleted: String? { deletions.last?.text }

    public func delete(_ key: NoteKey) {
        // Saved first, so that undoing brings back what was typed.
        guard let key = finishEditing(key) else { return }
        do {
            let text = item(key)?.note.text ?? ""
            if let removed = try change(key.source, { document throws(NotesProblem) in try document.remove(key.id) }) {
                deletions.append(Deletion(source: key.source, text: text, removed: removed))
            }
            openProblems[key] = nil
        } catch {
            notice = message(error, key.source)
        }
    }

    public func undoDelete() {
        guard let last = deletions.last else { return }
        do {
            try change(last.source) { document throws(NotesProblem) in try document.restore(last.removed) }
            deletions.removeLast()
        } catch {
            notice = message(error, last.source)
        }
    }

    /// Makes the deletions final.
    public func dismissDeleted() { deletions = [] }

    // MARK: Opening

    /// Why the note's file could not be opened the last time.
    public func openProblem(_ key: NoteKey) -> String? { openProblems[key] }

    /// Opens a coding note's file at its line. If it can't, `openProblem` says why.
    public func open(_ item: NoteItem) -> Bool {
        guard case .project(let folder) = item.source else { return false }
        openProblems[item.id] = nil
        guard NotesFileIO.isFolder(folder) else {
            openProblems[item.id] = "The project folder “\(item.project ?? folder)” isn't there right now."
            return false
        }
        guard let place = item.note.place else {
            openProblems[item.id] = "This note doesn't name a file."
            return false
        }
        // Looked up again, since the file may have changed a moment ago.
        switch NoteSpot.find(place, in: folder) {
        case .none, .ignored: openProblems[item.id] = "This note points outside its project, so it isn't opened."
        case .missing: openProblems[item.id] = "“\(place.file)” isn't there. It may have been moved or deleted."
        case .found(let path, let line, _):
            do {
                try openInEditor(path, line)
                return true
            } catch {
                openProblems[item.id] = switch error {
                case .noVSCode: "VS Code isn't installed on this Mac, so the file can't be opened."
                case .failed(let reason): "VS Code couldn't be opened: \(reason)"
                }
            }
        }
        return false
    }

    // MARK: Projects

    private static let demoOnly = "Demo mode only uses its own made-up projects."

    private func isAllowed(_ path: String) -> Bool {
        allowedFolder.map { NotesFileIO.contains($0, NotesFileIO.realPath(path)) } ?? true
    }

    private static func lists(_ document: ProjectsDocument, _ path: String) -> Bool {
        let real = NotesFileIO.realPath(path)
        return document.paths.contains { NotesFileIO.realPath($0) == real }
    }

    /// What is wrong with the list of projects, or with the last change to it.
    public var projectProblem: String? {
        projectRefusal ?? codingIssues.first { $0.path == files.projects }?.message
    }

    /// Nothing is written to the folder itself.
    public func addProject(_ path: String) {
        guard isAllowed(path) else { return projectRefusal = Self.demoOnly }
        guard NotesFileIO.isFolder(path) else {
            return projectRefusal = "“\((path as NSString).lastPathComponent)” isn't a folder."
        }
        changeProjectList { document throws(NotesProblem) in
            if !Self.lists(document, path) { try document.add(path) }
        }
    }

    /// Takes the folder off the list. Its notes file stays.
    public func removeProject(_ path: String) {
        finishTyping()
        changeProjectList { document throws(NotesProblem) in try document.remove(path) }
    }

    private func changeProjectList(_ body: (inout ProjectsDocument) throws(NotesProblem) -> Void) {
        do {
            try changeProjects(body)
            projectRefusal = nil
        } catch {
            projectRefusal = NotesFileIssue(projectsOf: files, problem: error).message
        }
        if newCodingNote?.path != nil { checkPlace() }
    }
}
