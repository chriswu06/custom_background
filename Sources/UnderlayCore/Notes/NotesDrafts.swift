import Foundation

/// Text being typed into an existing note.
public struct NoteEdit: Codable, Equatable, Identifiable, Sendable {
    /// New each time, so that every editing starts with a new text view.
    public private(set) var id = Note.newID()
    let source: NoteSource
    /// The note when the editing began.
    let note: Note
    /// What the file said when the typing began.
    var base: String
    public internal(set) var text: String { didSet { isBeingTyped = true } }
    /// Why it could not be saved.
    public internal(set) var problem: String?
    /// False once the user is done with it. If it is still here then, it is saved as soon as that works.
    var isBeingTyped = true

    var isChanged: Bool { text != base }
}

/// A general note that is not in the file yet.
public struct NewNote: Codable, Equatable, Identifiable, Sendable {
    public private(set) var id = Note.newID()
    public var text = "" { didSet { isBeingTyped = true } }
    public internal(set) var problem: String?
    var isBeingTyped = true

    var isBlank: Bool { text.isBlank }
}

/// A coding note that is not in a file yet.
public struct NewCodingNote: Codable, Equatable, Identifiable, Sendable {
    public let id = Note.newID()
    public var text = "" { didSet { isBeingTyped = true } }
    /// The chosen source file.
    public internal(set) var path: String?
    /// As typed.
    public internal(set) var line = ""
    public internal(set) var problem: String?
    var isBeingTyped = true

    // Follow from the fields above; see `NotesStore.checkPlace`.
    /// The folder of the known project with the file.
    public internal(set) var project: String?
    /// The file's path in that project.
    public internal(set) var file: String?
    /// The folder to add as a project if none is known.
    public internal(set) var suggestedProject: String?
    var lineNumber: Int?
    /// What the line says, empty for a blank one.
    public internal(set) var lineText: String?
    /// The line may hold a secret, so `lineText` is missing.
    public internal(set) var hidesLine = false
    public internal(set) var lineProblem: String?

    private enum CodingKeys: CodingKey { case text, path, line }

    public init() {}

    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        text = try values.decode(String.self, forKey: .text)
        path = try values.decodeIfPresent(String.self, forKey: .path)
        line = try values.decode(String.self, forKey: .line)
    }

    public var isComplete: Bool { !text.isBlank && project != nil && file != nil && lineNumber != nil }
    var isEmpty: Bool { text.isBlank && path == nil && line.isEmpty }
}

extension String {
    var isBlank: Bool { allSatisfy(\.isWhitespace) }

    /// The format has only "\n". Pasted text can have others.
    var withPlainLineBreaks: String {
        replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
    }
}

/// Keeps text that could not be saved until the next launch.
@MainActor public protocol NotesDraftStorage: AnyObject {
    var data: Data? { get set }
}

@MainActor public final class MemoryNotesDrafts: NotesDraftStorage {
    public var data: Data?
    public init() {}
}

@MainActor public final class DefaultsNotesDrafts: NotesDraftStorage {
    private static let key = "notes.unsaved"
    private let defaults: UserDefaults

    public init(defaults: UserDefaults = .standard) { self.defaults = defaults }

    public var data: Data? {
        get { defaults.data(forKey: Self.key) }
        set { defaults.set(newValue, forKey: Self.key) }
    }
}

struct NotesDrafts: Codable {
    var edits: [NoteEdit] = []
    var newNote: NewNote?
    var newCodingNote: NewCodingNote?
}
