import Foundation

/// Finds command line tools. An app started from Finder has a short `PATH`, without the places where
/// people's own tools are.
public enum ToolLocator {
    /// The first runnable file called `name`, looking in `extra` before `directories`.
    public static func find(_ name: String, extra: [URL] = [], in directories: [URL] = directories()) -> URL? {
        (extra + directories).map { $0.appending(path: name, directoryHint: .notDirectory) }.first { file in
            var isDirectory: ObjCBool = false
            let path = file.path(percentEncoded: false)
            return FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory) && !isDirectory.boolValue
                && FileManager.default.isExecutableFile(atPath: path)
        }
    }

    /// `PATH`, then the usual places it may lack.
    public static func directories(path: String? = ProcessInfo.processInfo.environment["PATH"],
                                   home: URL = .homeDirectory) -> [URL] {
        let inPath = (path ?? "").split(separator: ":").map { URL(filePath: String($0), directoryHint: .isDirectory) }
        let usual = [home.appending(path: ".local/bin", directoryHint: .isDirectory),
                     home.appending(path: "bin", directoryHint: .isDirectory),
                     URL(filePath: "/opt/homebrew/bin", directoryHint: .isDirectory),
                     URL(filePath: "/usr/local/bin", directoryHint: .isDirectory)]
        var seen = Set<String>()
        return (inPath + usual).filter { seen.insert($0.path(percentEncoded: false)).inserted }
    }
}
