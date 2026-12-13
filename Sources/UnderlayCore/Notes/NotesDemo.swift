import Foundation

/// Made-up notes about made-up projects, as ordinary files in a folder of their own.
public enum NotesDemo {
    public static func make(in folder: String, now: Date) throws -> NotesFiles {
        let files = NotesFiles(folder: folder + "/Underlay")
        let tide = folder + "/tide-clock", lanterns = folder + "/paper-lanterns"

        func write(_ text: String, to path: String) throws {
            try FileManager.default.createDirectory(atPath: (path as NSString).deletingLastPathComponent,
                                                    withIntermediateDirectories: true)
            try NotesFileIO.replace(path, with: Data(text.utf8))
        }
        func note(_ text: String, hoursAgo: Double, completed: Double? = nil, _ place: CodePlace? = nil) -> Note {
            let date = now.addingTimeInterval(-hoursAgo * 3600)
            return Note(text: text, created: date, updated: date,
                        completed: completed.map { .at(now.addingTimeInterval(-$0 * 3600)) }, place: place)
        }
        func writeNotes(_ notes: [Note], to source: NoteSource) throws {
            var document = NotesDocument(data: nil)
            for note in notes { try document.append(note) }
            let path = files.path(source)
            try FileManager.default.createDirectory(atPath: (path as NSString).deletingLastPathComponent,
                                                    withIntermediateDirectories: true)
            try NotesFileIO.replace(path, with: document.data())
        }

        try write("""
        import Foundation

        // Harbor tables come in local time.
        struct TideClient {
            let station: String

            func nextHighTide() async throws -> Date {
                guard let table = try await load() else {
                    throw TideError.offline
                }
                return table.next(after: .now)
            }
        }

        """, to: tide + "/Sources/TideClient.swift")
        try write("""
        struct Dial {
            var hours = 12.4206
            func angle(_ t: Double) -> Double { t / hours * 360 }
        }
        """, to: tide + "/Sources/Dial.swift")
        try write("""
        export function glow(distance) {
          const falloff = 1 / (1 + distance * distance);
          return Math.min(1, falloff * 1.8);
        }
        """, to: lanterns + "/src/glow.js")

        try writeNotes([
            note("Return the library books", hoursAgo: 90, completed: 30),
            note("Packing for the cabin\n• headlamp\n• wool socks\n• the good coffee", hoursAgo: 70),
            note("Book the ferry before the 20th, the morning one is usually full.", hoursAgo: 26),
            note("Idea: a wall clock that only shows how long the light will last.", hoursAgo: 2),
        ], to: .general)
        try writeNotes([
            note("Minutes, not hours, or the dial runs backwards.", hoursAgo: 100, completed: 49,
                 CodePlace(file: "Sources/Dial.swift", line: 3, lineText: "func angle(_ t: Double) -> Double { t / hours * 360 }")),
            note("The moon's half day, not the sun's. Don't round it.", hoursAgo: 50,
                 CodePlace(file: "Sources/Dial.swift", line: 2, lineText: "var hours = 12.4206")),
            // Two lines were added above it since.
            note("Retry once before showing the error. The harbor's server drops the first call after midnight.", hoursAgo: 3,
                 CodePlace(file: "Sources/TideClient.swift", line: 7, lineText: "throw TideError.offline")),
            note("This table can go once the new one is in.", hoursAgo: 120,
                 CodePlace(file: "Sources/OldTable.swift", line: 12, lineText: "let rows: [Row]")),
        ], to: .project(tide))
        try writeNotes([
            note("1.8 looks right on paper, too bright on a phone. Try 1.5?", hoursAgo: 20,
                 CodePlace(file: "src/glow.js", line: 3, lineText: "return Math.min(1, falloff * 1.8);")),
        ], to: .project(lanterns))

        var projects = ProjectsDocument(data: nil)
        for path in [tide, lanterns, folder + "/garden-map"] { try projects.add(path) }
        try NotesFileIO.replace(files.projects, with: projects.data())
        return files
    }
}
