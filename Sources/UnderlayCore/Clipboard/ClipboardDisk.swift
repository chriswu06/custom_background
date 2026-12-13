import CoreGraphics
import Foundation
import ImageIO

/// The history's files: a folder for each item, with what it is and its content. Everything happens in the order it
/// was asked for, and not on the main thread.
public final class ClipboardDisk: Sendable {
    let folder: URL
    private let queue = DispatchQueue(label: "Underlay.Clipboard", qos: .utility)

    public init(folder: URL) { self.folder = folder }

    public static var standardFolder: URL {
        .homeDirectory.appending(path: "Library/Application Support/Underlay/Clipboard", directoryHint: .isDirectory)
    }

    private func place(_ id: UUID) -> URL { folder.appending(path: id.uuidString, directoryHint: .isDirectory) }
    private func description(_ id: UUID) -> URL { place(id).appending(path: "item.json") }
    private func content(_ id: UUID) -> URL { place(id).appending(path: "content.plist") }

    private func run<Value: Sendable>(_ work: @escaping @Sendable () -> Value) async -> Value {
        await withCheckedContinuation { done in queue.async { done.resume(returning: work()) } }
    }

    /// Newest first. What can't be read is removed, since nobody could find it any more.
    func load() async -> [ClipboardItem] {
        await run { [self] in
            let names = (try? FileManager.default.contentsOfDirectory(atPath: folder.path(percentEncoded: false))) ?? []
            return names.compactMap(UUID.init).compactMap { id in
                if let data = try? Data(contentsOf: description(id)), let item = try? JSONDecoder().decode(ClipboardItem.self, from: data),
                   item.id == id, FileManager.default.fileExists(atPath: content(id).path(percentEncoded: false)) { return item }
                try? FileManager.default.removeItem(at: place(id))
                return nil
            }
            .sorted { $0.date > $1.date }
        }
    }

    /// False if it couldn't be saved. Then nothing of it is left.
    func save(_ item: ClipboardItem, _ content: ClipboardContent) async -> Bool {
        await run { [self] in
            do {
                try make(folder)
                var root = folder, values = URLResourceValues()
                values.isExcludedFromBackup = true
                try root.setResourceValues(values)
                try make(place(item.id))
                let encoder = PropertyListEncoder()
                encoder.outputFormat = .binary
                try write(encoder.encode(content), to: self.content(item.id))
                try write(JSONEncoder().encode(item), to: description(item.id))
                return true
            } catch {
                try? FileManager.default.removeItem(at: place(item.id))
                return false
            }
        }
    }

    /// Only what is known about it, such as another date.
    func update(_ item: ClipboardItem) {
        queue.async { [self] in
            if let data = try? JSONEncoder().encode(item) { try? write(data, to: description(item.id)) }
        }
    }

    func content(of id: UUID) async -> ClipboardContent? {
        await run { [self] in (try? Data(contentsOf: content(id))).flatMap { try? PropertyListDecoder().decode(ClipboardContent.self, from: $0) } }
    }

    /// For good, not into the Trash.
    func remove(_ ids: [UUID]) {
        queue.async { [self] in ids.forEach { try? FileManager.default.removeItem(at: place($0)) } }
    }

    func removeAll() {
        queue.async { [self] in try? FileManager.default.removeItem(at: folder) }
    }

    /// Waits until everything is written.
    func finish() { queue.sync {} }

    /// A small version of a picture.
    public func thumbnail(_ id: UUID, pixels: Int) async -> CGImage? {
        guard let data = await content(of: id)?.picture else { return nil }
        return await Self.thumbnail(data, pixels: pixels)
    }

    @concurrent private static func thumbnail(_ data: Data, pixels: Int) async -> CGImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        return CGImageSourceCreateThumbnailAtIndex(source, 0, [
            kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: pixels,
        ] as CFDictionary)
    }

    private func make(_ folder: URL) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        chmod(folder.path(percentEncoded: false), 0o700)
    }

    /// No one else could reach it before its mode is set, as the folder is the user's alone.
    private func write(_ data: Data, to file: URL) throws {
        try data.write(to: file, options: .atomic)
        chmod(file.path(percentEncoded: false), 0o600)
    }
}
