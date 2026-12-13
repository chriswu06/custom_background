import Foundation

/// Where the files are that don't belong to a project.
public struct NotesFiles: Sendable {
    public let general: String
    public let projects: String

    /// `folder` is made when something is saved, not before.
    public init(folder: String) {
        general = folder + "/notes.json"
        projects = folder + "/projects.json"
    }

    /// Shared with other tools.
    public static var standard: NotesFiles {
        NotesFiles(folder: URL.homeDirectory.appending(path: "Library/Application Support/Underlay", directoryHint: .notDirectory)
            .path(percentEncoded: false))
    }

    func path(_ source: NoteSource) -> String {
        switch source {
        case .general: general
        case .project(let folder): (folder == "/" ? "" : folder) + "/.underlay-notes.json"
        }
    }
}

/// Which file a note is in.
public enum NoteSource: Hashable, Codable, Sendable {
    case general
    /// The project's folder.
    case project(String)
}

public struct NoteKey: Hashable, Codable, Sendable {
    public let source: NoteSource
    /// `Note.id`, which is unique in its file only.
    public let id: String
    private let repetition: Int?

    init(source: NoteSource, note: Note) {
        self.source = source
        id = note.id
        repetition = note.repetition
    }
}

public struct NoteItem: Identifiable, Equatable, Sendable {
    public let source: NoteSource
    public var note: Note
    public var spot: NoteSpot
    /// The line may hold a secret, so what it says is neither shown nor written.
    public var hidesLine = false

    public var id: NoteKey { NoteKey(source: source, note: note) }

    /// The `file` field decides, not the file that the note is in.
    public var isCoding: Bool { note.place != nil }

    /// The name of the project that the note is stored in; nil for the shared file.
    public var project: String? {
        guard case .project(let folder) = source else { return nil }
        return NotesProject(path: folder, isMissing: false).name
    }
}

public struct NotesProject: Identifiable, Equatable, Sendable {
    public let path: String
    /// The folder isn't there right now, such as on a disk that is not connected.
    public let isMissing: Bool

    public var id: String { path }
    public var name: String { path == "/" ? path : (path as NSString).lastPathComponent }
}

/// A file that can't be used, or only read.
public struct NotesFileIssue: Identifiable, Equatable, Sendable {
    /// Short enough to show, and different for each project.
    public let name: String
    public let path: String
    public let problem: NotesProblem

    public var id: String { path }
    public var message: String { "“\(name)” \(problem.message)" }

    init(source: NoteSource, files: NotesFiles, problem: NotesProblem) {
        path = files.path(source)
        let file = (path as NSString).lastPathComponent
        name = if case .project(let folder) = source { (folder as NSString).lastPathComponent + "/" + file } else { file }
        self.problem = problem
    }

    init(projectsOf files: NotesFiles, problem: NotesProblem) {
        path = files.projects
        name = (path as NSString).lastPathComponent
        self.problem = problem
    }
}

/// Everything the notes files say at one moment.
struct NotesSnapshot: Sendable {
    /// Of all files.
    var items: [NoteItem] = []
    var projects: [NotesProject] = []
    var generalIssue: NotesFileIssue?
    var codingIssues: [NotesFileIssue] = []
    /// What to watch for changes: folders, and the files and folders in them that matter. Real paths.
    var watchedFolders: Set<String> = []
    var watchedPaths: Set<String> = []

    static func read(_ files: NotesFiles) -> NotesSnapshot {
        var snapshot = NotesSnapshot()
        let general = document(.general, files)
        snapshot.items = items(general.notes, in: .general)
        snapshot.generalIssue = general.problem.map { NotesFileIssue(source: .general, files: files, problem: $0) }

        let projects = projectList(files)
        if let problem = projects.problem { snapshot.codingIssues = [NotesFileIssue(projectsOf: files, problem: problem)] }
        snapshot.projects = Self.projects(projects.paths)
        for project in snapshot.projects where !project.isMissing {
            let source = NoteSource.project(project.path)
            let document = document(source, files)
            snapshot.items += items(document.notes, in: source)
            if let problem = document.problem {
                snapshot.codingIssues.append(NotesFileIssue(source: source, files: files, problem: problem))
            }
        }
        snapshot.findWatched(files)
        return snapshot
    }

    private mutating func findWatched(_ files: NotesFiles) {
        let own = NotesFileIO.realPath((files.general as NSString).deletingLastPathComponent)
        watchedFolders = [own]
        watchedPaths = [own] // the files are made in it or replaced
        for path in [files.general, files.projects] { watchedPaths.insert(own + "/" + (path as NSString).lastPathComponent) }
        var realFolders: [String: String] = [:]
        for project in projects {
            let real = NotesFileIO.realPath(project.path)
            realFolders[project.path] = real
            watchedFolders.insert(real)
            watchedPaths.formUnion([real, NotesFiles(folder: "").path(.project(real))])
        }
        for item in items {
            guard case .project(let folder) = item.source, let real = realFolders[folder], item.spot != .ignored,
                  let file = item.note.place?.file else { continue }
            // With the folders on the way, which can be renamed.
            var path = NotesFileIO.realPath(folder + "/" + file)
            while path != real, NotesFileIO.contains(real, path), watchedPaths.insert(path).inserted {
                path = (path as NSString).deletingLastPathComponent
            }
        }
    }

    /// The same folder can be listed twice through a link; the first counts.
    static func projects(_ paths: [String]) -> [NotesProject] {
        var seen = Set<String>()
        return paths.filter { seen.insert(NotesFileIO.realPath($0)).inserted }
            .map { NotesProject(path: $0, isMissing: !NotesFileIO.isFolder($0)) }
    }

    static func document(_ source: NoteSource, _ files: NotesFiles) -> (notes: [Note], problem: NotesProblem?) {
        do {
            let document = NotesDocument(data: try NotesFileIO.read(files.path(source)))
            return (document.notes, document.problem)
        } catch {
            return ([], error)
        }
    }

    static func projectList(_ files: NotesFiles) -> (paths: [String], problem: NotesProblem?) {
        do {
            let document = ProjectsDocument(data: try NotesFileIO.read(files.projects))
            return (document.paths, document.problem)
        } catch {
            return ([], error)
        }
    }

    /// Both the line as it was and as it is now count.
    static func hidesLine(_ place: CodePlace, _ spot: NoteSpot) -> Bool {
        if case .found(_, _, nil) = spot { return true }
        return SecretLines.mayHoldSecret(place.lineText ?? "", in: place.file)
    }

    /// Notes that were later in the file come first, so that of two from the same second the newer one does.
    static func items(_ notes: [Note], in source: NoteSource) -> [NoteItem] {
        var files: [String: CodeLines?] = [:] // several notes are often about one file
        return notes.reversed().map { note in
            var note = note
            guard case .project(let folder) = source, let place = note.place else {
                note.place = nil
                return NoteItem(source: source, note: note, spot: .none)
            }
            var item = NoteItem(source: source, note: note, spot: .none)
            item.spot = NoteSpot.find(place, in: folder) { path in
                if let lines = files[path] { return lines }
                let lines = (try? NotesFileIO.read(path)).flatMap { $0 }.map(CodeLines.init(data:))
                files[path] = .some(lines)
                return lines
            }
            item.hidesLine = hidesLine(place, item.spot)
            if item.hidesLine { item.note.place?.lineText = nil }
            return item
        }
    }
}
