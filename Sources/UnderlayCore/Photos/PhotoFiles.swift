import Foundation
import os

/// The name and type of the file that is dragged or copied.
public struct PhotoFileInfo: Equatable, Sendable {
    public let name: String
    /// A uniform type identifier.
    public let type: String

    public init(name: String, type: String) {
        self.name = name
        self.type = type
    }
}

/// One of the files the library keeps for an item. An edited photo has its original and a finished one.
public struct PhotoResource: Equatable, Sendable {
    public enum Kind: Sendable {
        case photo, editedPhoto, video, editedVideo, motion, editedMotion, other
    }

    public let kind: Kind
    public let name: String
    public let type: String

    public init(kind: Kind, name: String, type: String) {
        self.kind = kind
        self.name = name
        self.type = type
    }
}

extension [PhotoResource] {
    /// The index of the file to hand out: the photo or video as it looks in the panel, at full quality.
    public func indexOfFile(forVideo isVideo: Bool) -> Int? {
        firstIndex(ofKinds: isVideo ? [.editedVideo, .video] : [.editedPhoto, .photo])
    }

    public var indexOfMotion: Int? { firstIndex(ofKinds: [.editedMotion, .motion]) }

    private func firstIndex(ofKinds kinds: [PhotoResource.Kind]) -> Int? {
        kinds.lazy.compactMap { kind in self.firstIndex { $0.kind == kind } }.first
    }

    /// Its name and type. Finished files are all called the same in the library, so they get the original's name.
    public func fileInfo(forVideo isVideo: Bool) -> PhotoFileInfo {
        guard let index = indexOfFile(forVideo: isVideo) else {
            return PhotoFileInfo(name: isVideo ? "Video.mov" : "Photo.jpg", type: isVideo ? "com.apple.quicktime-movie" : "public.jpeg")
        }
        let file = self[index]
        let original = first { $0.kind == (isVideo ? .video : .photo) } ?? file
        let base = ((original.name as NSString).lastPathComponent as NSString).deletingPathExtension
        let ending = (file.name as NSString).pathExtension
        let name = base.isEmpty ? (isVideo ? "Video" : "Photo") : base
        return PhotoFileInfo(name: ending.isEmpty ? name : "\(name).\(ending)", type: file.type)
    }
}

/// Copies of photos that other apps may still read. They last until Underlay quits or the panel is turned off.
public final class PhotoFiles: Sendable {
    let folder: URL
    private let hasEnded = OSAllocatedUnfairLock(initialState: false)

    public init(folder: URL = .temporaryDirectory.appending(path: "Underlay-photos-\(UUID().uuidString)")) {
        self.folder = folder
    }

    /// A place for a new file of this name, with nothing there yet. Fails after `removeAll()`.
    public func place(for name: String) throws -> URL {
        let own = folder.appending(path: UUID().uuidString)
        try hasEnded.withLock { hasEnded in
            if hasEnded { throw CancellationError() }
            try FileManager.default.createDirectory(at: own, withIntermediateDirectories: true)
        }
        return own.appending(path: name.replacingOccurrences(of: "/", with: "-"), directoryHint: .notDirectory)
    }

    /// Takes a place that `place(for:)` gave.
    public func remove(_ file: URL) {
        try? FileManager.default.removeItem(at: file.deletingLastPathComponent())
    }

    /// Nothing can be put there any more, so that work that ends late leaves nothing behind.
    public func removeAll() {
        hasEnded.withLock { hasEnded in
            hasEnded = true
            try? FileManager.default.removeItem(at: folder)
        }
    }
}
