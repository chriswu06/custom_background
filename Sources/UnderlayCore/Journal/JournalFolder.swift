import Foundation

/// Where the entries are: one file for each day, beside whatever else the user keeps there.
public struct JournalFolder: Sendable {
    public let path: String

    /// `path` is made when something is saved, not before.
    public init(path: String) { self.path = path }

    public static var standard: JournalFolder {
        JournalFolder(path: URL.homeDirectory.appending(path: "Library/Application Support/Underlay/Journal", directoryHint: .notDirectory)
            .path(percentEncoded: false))
    }

    static func fileName(_ day: JournalDay) -> String { day.name + ".md" }

    func file(_ day: JournalDay) -> String { path + "/" + Self.fileName(day) }

    /// The days that have a file. Any other file is none of the journal's business.
    func days() -> Set<JournalDay> {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: path)) ?? []
        return Set(names.filter { $0.hasSuffix(".md") }.compactMap { JournalDay(name: String($0.dropLast(3))) }
            .filter { NotesFileIO.isFile(file($0)) })
    }

    /// Makes the folder if it isn't there, and only the user's to open.
    func make() throws(NotesProblem) {
        do {
            try FileManager.default.createDirectory(atPath: path, withIntermediateDirectories: true,
                                                    attributes: [.posixPermissions: 0o700])
        } catch {
            throw .notSaved("its folder couldn't be made")
        }
        lchmod(path, 0o700) // not through a link, whose target may be there for others too
    }

    /// Nil if it isn't there and can't be made.
    public func placeInFinder() -> URL? {
        (try? make()).map { URL(filePath: path, directoryHint: .isDirectory) }
    }

    /// Replaces a file as a whole. Only the user can read it.
    public static func write(_ path: String, _ data: Data) throws(NotesProblem) {
        try NotesFileIO.replace(path, with: data)
        chmod(path, 0o600) // no one else could reach it meanwhile, as the folder is the user's alone
    }

    /// Moves a day's file aside, as it is, and returns its new name.
    func moveAside(_ day: JournalDay) throws(NotesProblem) -> String {
        let file = NotesFileIO.realPath(file(day))
        // Renaming would get around the lock.
        guard access(file, W_OK) == 0 else { throw .notSaved("it is locked") }
        for number in 1...9999 {
            let name = "\(day.name) (conflict \(number)).md"
            if renamex_np(file, path + "/" + name, UInt32(RENAME_EXCL)) == 0 {
                chmod(path + "/" + name, 0o600)
                return name
            }
            guard errno == EEXIST else { break }
        }
        throw .notSaved("another app changed the file, and that version couldn't be kept beside it")
    }
}
