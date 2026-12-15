import Foundation
import ImageIO
import UniformTypeIdentifiers

/// A song's cover for a notification: the bytes as they came, in a file named for what they are. macOS moves the file into
/// its own storage when the notification is made.
public enum CoverFile {
    /// Nil for anything that isn't a picture.
    public static func write(_ data: Data, in folder: URL) -> URL? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil), CGImageSourceGetCount(source) > 0,
              let type = CGImageSourceGetType(source).flatMap({ UTType($0 as String) }), type.conforms(to: .image),
              let ending = type.preferredFilenameExtension else { return nil }
        let file = folder.appending(path: "underlay-cover-\(UUID().uuidString).\(ending)")
        do { try data.write(to: file, options: .atomic) } catch { return nil }
        return file
    }
}
