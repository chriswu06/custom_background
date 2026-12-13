import Foundation

/// The format is described in docs/notes-format.md.
public struct Note: Codable, Equatable, Sendable {
    public enum Completion: Codable, Equatable, Sendable {
        case at(Date)
        /// The file says that it is completed, but not in a way that can be read.
        case unknown
    }

    /// Unique in its file only.
    public let id: String
    public var text: String
    /// Nil if the file has no valid time.
    public let created: Date?
    public var updated: Date?
    /// Nil for an open note.
    public var completed: Completion?
    /// Nil for a general note.
    public var place: CodePlace?
    /// Counts notes of one file that have the same id, against the rules; nil if the id is unique.
    var repetition: Int?

    public init(id: String = Note.newID(), text: String, created: Date?, updated: Date?, completed: Completion? = nil,
                place: CodePlace? = nil) {
        self.id = id
        self.text = text
        self.created = created
        self.updated = updated
        self.completed = completed
        self.place = place
    }

    public static func newID() -> String { UUID().uuidString.lowercased() }
}

/// What a coding note is about, as its file says. It may be out of date or made up: see `NoteSpot`.
public struct CodePlace: Codable, Equatable, Sendable {
    /// From the project folder, with "/" between parts.
    public var file: String
    /// From 1.
    public var line: Int
    /// The line without the spaces and tabs around it, from when the place was set. Never empty in a note.
    public var lineText: String?

    public init(file: String, line: Int, lineText: String?) {
        self.file = file
        self.line = line
        self.lineText = lineText
    }

    /// Whether `file` is written as it has to be. Where it leads is another question.
    var isValid: Bool {
        !file.isEmpty && !file.hasPrefix("/") && !file.utf8.contains(0)
            && !file.split(separator: "/", omittingEmptySubsequences: false).contains("..")
    }
}

enum NoteTime {
    static func string(_ date: Date) -> String { date.formatted(.iso8601) }

    /// Also takes fractions of a second, which many tools write by default.
    static func date(_ string: String) -> Date? {
        guard let match = string.wholeMatch(of: /(\d{4}-\d\d-\d\dT\d\d:\d\d:\d\d)(\.\d+)?Z/) else { return nil }
        let whole = match.1 + "Z"
        // Parsing turns the 31st of February into a day in March.
        guard let date = try? Date(String(whole), strategy: .iso8601), self.string(date) == whole else { return nil }
        return date
    }
}

/// Why a notes file can't be read, or can't be changed. Such a file is left alone.
public enum NotesProblem: Error, Equatable, Sendable {
    case notJSON(line: Int)
    /// What is wrong, as the end of a sentence about the file.
    case invalid(String)
    /// Made by a tool that knows more than this one.
    case newerVersion(Int)
    case unreadable(String)
    case notSaved(String)

    /// Follows the file's name.
    public var message: String {
        switch self {
        case .notJSON(let line): "isn't valid JSON (line \(line)). Underlay won't change it until that is fixed."
        case .invalid(let reason): "\(reason). Underlay won't change it until that is fixed."
        case .newerVersion(let version): "has the newer format \(version), so it can be read here but not changed."
        case .unreadable(let reason): "couldn't be read: \(reason)."
        case .notSaved(let reason): "couldn't be saved: \(reason)."
        }
    }
}
