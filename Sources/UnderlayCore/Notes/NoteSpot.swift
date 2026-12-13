import Foundation

/// The lines of a source file, counted as an editor does: an empty one follows a last line break.
struct CodeLines: Sendable {
    let lines: [String]

    init(_ lines: [String]) { self.lines = lines }

    init(data: Data) {
        var bytes = [UInt8](data)[...]
        if bytes.starts(with: [0xEF, 0xBB, 0xBF]) { bytes = bytes.dropFirst(3) }
        var lines: [String] = []
        var start = bytes.startIndex
        var index = start
        while index < bytes.endIndex {
            let byte = bytes[index]
            if byte == 0x0A || byte == 0x0D {
                lines.append(String(decoding: bytes[start..<index], as: UTF8.self))
                if byte == 0x0D, index + 1 < bytes.endIndex, bytes[index + 1] == 0x0A { index += 1 }
                start = index + 1
            }
            index += 1
        }
        lines.append(String(decoding: bytes[start...], as: UTF8.self))
        self.lines = lines
    }

    /// The text of a line without the spaces around it.
    subscript(line: Int) -> String { Self.trimmed(lines[line - 1]) }

    /// Where the line of `place` is now: the nearest one that reads the same, else the line it was on.
    func find(_ place: CodePlace) -> Int {
        let last = max(lines.count, 1)
        guard let text = place.lineText.map(Self.trimmed) else { return min(place.line, last) }
        var best: (line: Int, distance: Int)?
        for line in 1...last where line <= lines.count && self[line] == text {
            let distance = abs(line - place.line)
            // Of two that are equally near the lower one, since lines move down when code is added above.
            if distance <= best?.distance ?? .max { best = (line, distance) }
        }
        return best?.line ?? min(place.line, last)
    }

    private static func trimmed(_ line: String) -> String { line.trimmingCharacters(in: .whitespacesAndNewlines) }
}

/// Where a note leads right now.
public enum NoteSpot: Equatable, Sendable {
    /// A general note.
    case none
    case found(path: String, line: Int, text: String)
    /// The file isn't there.
    case missing
    /// The note names a place outside its project, which is not followed.
    case ignored

    static func find(_ place: CodePlace, in project: String,
                     read: (String) -> CodeLines? = { (try? NotesFileIO.read($0)).flatMap { $0 }.map(CodeLines.init(data:)) }) -> NoteSpot {
        let parts = place.file.split(separator: "/", omittingEmptySubsequences: false)
        let path = (project == "/" ? "" : project) + "/" + place.file
        guard !place.file.isEmpty, !place.file.hasPrefix("/"), !parts.contains(".."), !place.file.utf8.contains(0),
              NotesFileIO.contains(NotesFileIO.realPath(project), NotesFileIO.realPath(path)) else { return .ignored }
        guard NotesFileIO.isFile(path) else { return .missing }
        guard let lines = read(path) else { return .found(path: path, line: place.line, text: "") }
        let line = lines.find(place)
        return .found(path: path, line: line, text: lines[line])
    }
}
