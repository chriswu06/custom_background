import Foundation

enum NotesFileIO {
    /// Far more than any notes or source file. Reading is refused above it.
    private static let maxSize = 50_000_000

    /// Nil if the file does not exist. Only ordinary files are read: a pipe would never end.
    static func read(_ path: String) throws(NotesProblem) -> Data? {
        var info = stat()
        guard stat(path, &info) == 0 else {
            if errno == ENOENT || errno == ENOTDIR { return nil }
            throw .unreadable(reason(errno))
        }
        guard info.st_mode & S_IFMT == S_IFREG else { throw .unreadable("it isn't a file") }
        guard info.st_size <= maxSize else { throw .unreadable("it is too large") }
        do {
            return try Data(contentsOf: URL(filePath: path, directoryHint: .notDirectory))
        } catch {
            throw .unreadable("macOS doesn't allow it")
        }
    }

    /// Writes to a new file next to `path` and renames that over it, so that nobody ever sees half a file.
    static func replace(_ path: String, with data: Data) throws(NotesProblem) {
        let folder = (path as NSString).deletingLastPathComponent
        guard isFolder(folder) else { throw .notSaved("the folder “\((folder as NSString).lastPathComponent)” isn't there") }
        var info = stat()
        let exists = stat(path, &info) == 0
        // Renaming would get around the lock.
        guard !exists || access(path, W_OK) == 0 else { throw .notSaved("it is locked") }

        let temporary = folder + "/.underlay-\(UUID().uuidString).tmp"
        let file = open(temporary, O_WRONLY | O_CREAT | O_EXCL, 0o644)
        guard file >= 0 else { throw .notSaved(reason(errno)) }
        var problem: Int32 = exists && fchmod(file, info.st_mode & 0o7777) != 0 ? errno : 0
        if problem == 0 { problem = write(data, to: file) }
        if problem == 0, fsync(file) != 0 { problem = errno }
        close(file)
        if problem == 0, rename(temporary, path) != 0 { problem = errno }
        guard problem == 0 else {
            unlink(temporary)
            throw .notSaved(reason(problem))
        }
    }

    /// 0, or the error.
    private static func write(_ data: Data, to file: Int32) -> Int32 {
        data.withUnsafeBytes { buffer in
            var rest = buffer[...]
            while !rest.isEmpty {
                let count = Darwin.write(file, UnsafeRawBufferPointer(rebasing: rest).baseAddress, rest.count)
                if count < 0 {
                    if errno == EINTR { continue }
                    return errno
                }
                rest = rest.dropFirst(count)
            }
            return 0
        }
    }

    private static func reason(_ error: Int32) -> String {
        let text = String(cString: strerror(error))
        return text.prefix(1).lowercased() + text.dropFirst()
    }

    static func isFolder(_ path: String) -> Bool {
        var info = stat()
        return stat(path, &info) == 0 && info.st_mode & S_IFMT == S_IFDIR
    }

    static func isFile(_ path: String) -> Bool {
        var info = stat()
        return stat(path, &info) == 0 && info.st_mode & S_IFMT == S_IFREG
    }

    /// Where `path` really leads, with every link followed, also if its end does not exist.
    static func realPath(_ path: String) -> String { realPath(path, links: 0) }

    private static func realPath(_ path: String, links: Int) -> String {
        if let real = realpath(path, nil) {
            defer { free(real) }
            return String(cString: real)
        }
        let name = (path as NSString).lastPathComponent
        guard path != "/", !path.isEmpty, name != path else { return path }
        let parent = (path as NSString).deletingLastPathComponent
        // A link to something that does not exist.
        if links < 32, let target = try? FileManager.default.destinationOfSymbolicLink(atPath: path) {
            return realPath(target.hasPrefix("/") ? target : parent + "/" + target, links: links + 1)
        }
        let realParent = realPath(parent, links: links)
        return realParent == "/" ? "/" + name : realParent + "/" + name
    }

    /// Both real paths.
    static func contains(_ folder: String, _ path: String) -> Bool {
        folder == "/" || path == folder || path.utf8.starts(with: (folder + "/").utf8)
    }
}
