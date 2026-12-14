import AppKit
import UniformTypeIdentifiers

/// Files, or a picture that isn't a file yet, from the clipboard or a drag. A picture is written to a file of its own first.
enum PastedFiles {
    static func hasFiles(on board: NSPasteboard) -> Bool {
        board.canReadObject(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) || (board.string(forType: .string) == nil && board.canReadObject(forClasses: [NSImage.self]))
    }

    static func files(on board: NSPasteboard) -> [URL] {
        let files = board.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
        guard files.isEmpty, board.string(forType: .string) == nil else { return files }
        if let data = board.data(forType: .png) { return write(data, "png").map { [$0] } ?? [] }
        guard let data = board.data(forType: .tiff), let png = NSBitmapImageRep(data: data)?.representation(using: .png, properties: [:]) else { return [] }
        return write(png, "png").map { [$0] } ?? []
    }

    /// `done` is called on the main thread once everything that was dropped is there.
    @MainActor static func load(_ providers: [NSItemProvider], done: @escaping @MainActor ([URL]) -> Void) {
        Task { @MainActor in
            var files: [URL] = []
            for provider in providers { if let file = await file(provider) { files.append(file) } }
            done(files)
        }
    }

    @MainActor private static func file(_ provider: NSItemProvider) async -> URL? {
        if provider.canLoadObject(ofClass: URL.self) {
            let url: URL? = await withCheckedContinuation { done in _ = provider.loadObject(ofClass: URL.self) { url, _ in done.resume(returning: url) } }
            if let url, url.isFileURL { return url }
        }
        guard let type = provider.registeredTypeIdentifiers.first(where: { UTType($0)?.conforms(to: .image) == true || UTType($0)?.conforms(to: .movie) == true }) else { return nil }
        // What is dragged out of Photos or a web page is there only until this returns.
        return await withCheckedContinuation { done in
            _ = provider.loadFileRepresentation(forTypeIdentifier: type) { url, _ in
                done.resume(returning: url.flatMap { url in
                    guard let folder = folder() else { return nil }
                    let copy = folder.appending(path: url.lastPathComponent)
                    return (try? FileManager.default.copyItem(at: url, to: copy)) == nil ? nil : copy
                })
            }
        }
    }

    private static func write(_ data: Data, _ kind: String) -> URL? {
        guard let file = folder()?.appending(path: "Picture.\(kind)"), (try? data.write(to: file)) != nil else { return nil }
        return file
    }

    /// macOS empties the place it is in.
    private static func folder() -> URL? {
        let folder = URL.temporaryDirectory.appending(path: "Underlay/\(UUID().uuidString)")
        return (try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)) == nil ? nil : folder
    }
}
