import Foundation
import Testing
@testable import UnderlayCore

/// A temporary folder with a place for Underlay's own files and made-up projects.
final class NotesFolder {
    let root: String
    var files: NotesFiles { NotesFiles(folder: root + "/Underlay") }

    init() throws {
        let url = FileManager.default.temporaryDirectory.appending(path: "notes-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        root = NotesFileIO.realPath(url.path(percentEncoded: false))
    }

    deinit { try? FileManager.default.removeItem(atPath: root) }

    func path(_ name: String) -> String { root + "/" + name }

    @discardableResult func write(_ text: String, to name: String) throws -> String {
        let path = path(name)
        try FileManager.default.createDirectory(atPath: (path as NSString).deletingLastPathComponent,
                                                withIntermediateDirectories: true)
        // Through a new file, as rule 4 asks of every tool.
        try Data(text.utf8).write(to: URL(filePath: path), options: .atomic)
        return path
    }

    func read(_ name: String) -> String? { try? String(contentsOfFile: path(name), encoding: .utf8) }

    func delete(_ name: String) throws { try FileManager.default.removeItem(atPath: path(name)) }

    func names(in name: String) -> [String] {
        ((try? FileManager.default.contentsOfDirectory(atPath: path(name))) ?? []).sorted()
    }
}

/// A notes file with one note per element, each given as its fields after `id`.
func notesJSON(version: String = "1", _ notes: [(id: String, fields: String)]) -> String {
    let list = notes.map { #"{"id":"\#($0.id)",\#($0.fields)}"# }.joined(separator: ",")
    return #"{"version":\#(version),"notes":[\#(list)]}"#
}

func fields(_ text: String, updated: String = "2026-12-01T10:00:00Z", more: String = "") -> String {
    #""text":"\#(text)","created":"2026-12-01T09:00:00Z","updated":"\#(updated)"\#(more.isEmpty ? "" : "," + more)"#
}
