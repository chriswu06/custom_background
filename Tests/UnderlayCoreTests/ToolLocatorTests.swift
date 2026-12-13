import Foundation
import Testing
@testable import UnderlayCore

@Suite struct ToolLocatorTests {
    let root: URL

    init() throws {
        root = FileManager.default.temporaryDirectory.appending(path: "tools-\(UUID().uuidString)")
        for name in ["a", "b", "extra"] {
            try FileManager.default.createDirectory(at: directory(name), withIntermediateDirectories: true)
        }
    }

    func directory(_ name: String) -> URL { root.appending(path: name, directoryHint: .isDirectory) }

    func add(_ tool: String, to name: String, permissions: Int = 0o755) throws {
        let file = directory(name).appending(path: tool)
        try Data("#!/bin/sh\n".utf8).write(to: file)
        try FileManager.default.setAttributes([.posixPermissions: permissions], ofItemAtPath: file.path)
    }

    func find(_ tool: String, extra: [URL] = []) -> String? {
        ToolLocator.find(tool, extra: extra, in: [directory("a"), directory("b")])?.path
            .replacingOccurrences(of: root.path + "/", with: "")
    }

    @Test func theFirstDirectoryWins() throws {
        try add("code", to: "b")
        #expect(find("code") == "b/code")
        try add("code", to: "a")
        #expect(find("code") == "a/code")
    }

    @Test func extraPlacesComeFirst() throws {
        try add("code", to: "a")
        try add("code", to: "extra")
        #expect(find("code", extra: [directory("extra")]) == "extra/code")
    }

    @Test func filesThatCannotRunAndFoldersAreSkipped() throws {
        try add("code", to: "a", permissions: 0o644)
        #expect(find("code") == nil)
        try FileManager.default.createDirectory(at: directory("b").appending(path: "code"), withIntermediateDirectories: true)
        #expect(find("code") == nil)
    }

    @Test func theUsualPlacesAreSearchedEvenIfPathLacksThem() {
        // An app started from Finder gets only the system's directories in PATH.
        let home = URL(filePath: "/Users/someone", directoryHint: .isDirectory)
        let paths = ToolLocator.directories(path: "/usr/bin:/bin:/usr/bin", home: home).map { $0.path(percentEncoded: false) }
        #expect(paths.map { $0.hasSuffix("/") ? String($0.dropLast()) : $0 } == [
            "/usr/bin", "/bin", "/Users/someone/.local/bin", "/Users/someone/bin", "/opt/homebrew/bin", "/usr/local/bin",
        ])
    }
}
