import Foundation

/// The lines of a source file. They end with "\n" or "\r\n"; an empty one follows a last line break, as in an editor.
struct CodeLines: Sendable {
    let lines: [String]

    init(_ lines: [String]) { self.lines = lines }

    init(data: Data) {
        var bytes = [UInt8](data)[...]
        if bytes.starts(with: [0xEF, 0xBB, 0xBF]) { bytes = bytes.dropFirst(3) }
        lines = bytes.split(separator: 0x0A, omittingEmptySubsequences: false).enumerated().map { index, line in
            let isLast = line.endIndex == bytes.endIndex
            return String(decoding: !isLast && line.last == 0x0D ? line.dropLast() : line, as: UTF8.self)
        }
    }

    /// The text of a line without the spaces and tabs around it.
    subscript(line: Int) -> String { String(Substring(Self.trimmed(lines[line - 1]))) }

    /// Nil if the line may hold a secret. `path` is the file's; a link does not hide what it leads to.
    func text(of line: Int, in path: String) -> String? {
        let isSecret = SecretLines.isSecretFile(path) || SecretLines.mayHoldSecret(self[line], in: NotesFileIO.realPath(path))
        return isSecret ? nil : self[line]
    }

    /// Where the line of `place` is now: the nearest one that reads the same, else the line it was on.
    func find(_ place: CodePlace) -> Int {
        let last = max(lines.count, 1)
        guard let text = place.lineText, !text.isEmpty else { return min(place.line, last) }
        var best: (line: Int, distance: Int)?
        for (index, line) in lines.enumerated() where Self.trimmed(line).elementsEqual(text.utf8) {
            let distance = abs(index + 1 - place.line)
            // Of two that are equally near the one above, which comes first here.
            if distance < best?.distance ?? .max { best = (index + 1, distance) }
        }
        return best?.line ?? min(place.line, last)
    }

    /// As bytes, since two strings that only look the same are equal in Swift.
    private static func trimmed(_ line: String) -> Substring.UTF8View {
        let isSpace = { (byte: UInt8) in byte == 0x20 || byte == 0x09 }
        let start = line.utf8.drop(while: isSpace)
        guard let end = start.lastIndex(where: { !isSpace($0) }) else { return start.prefix(0) }
        return start[...end]
    }
}

/// Where a note leads right now.
public enum NoteSpot: Equatable, Sendable {
    /// A general note.
    case none
    /// Without `text` the line may hold a secret. Where the line is empty, the text is too.
    case found(path: String, line: Int, text: String?)
    /// The file isn't there.
    case missing
    /// The note names a place outside its project, which is not followed.
    case ignored

    static func find(_ place: CodePlace, in project: String,
                     read: (String) -> CodeLines? = { (try? NotesFileIO.read($0)).flatMap { $0 }.map(CodeLines.init(data:)) }) -> NoteSpot {
        let path = (project == "/" ? "" : project) + "/" + place.file
        guard place.isValid,
              NotesFileIO.contains(NotesFileIO.realPath(project), NotesFileIO.realPath(path)) else { return .ignored }
        guard NotesFileIO.isFile(path) else { return .missing }
        guard let lines = read(path) else { return .found(path: path, line: place.line, text: "") }
        let line = lines.find(place)
        return .found(path: path, line: line, text: lines.text(of: line, in: path))
    }
}
