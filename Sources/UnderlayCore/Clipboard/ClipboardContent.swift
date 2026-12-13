import CryptoKit
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// What was on the clipboard, in every format it came in. Most things are one part; several files are several.
public struct ClipboardContent: Codable, Equatable, Sendable {
    public struct Format: Codable, Equatable, Sendable {
        /// A uniform type identifier.
        public let type: String
        public let data: Data
    }

    public struct Part: Codable, Equatable, Sendable {
        public var formats: [Format]
        /// It also came as a TIFF, which is the same picture without compression and so isn't kept.
        public var hadTIFF = false

        func data(_ type: String) -> Data? { formats.first { $0.type == type }?.data }
    }

    public var parts: [Part]

    static let sizeLimit = 10_000_000
    static let tiff = UTType.tiff.identifier, png = UTType.png.identifier

    public var size: Int { parts.reduce(0) { $0 + $1.formats.reduce(0) { $0 + $1.data.count } } }

    /// With any TIFF as a PNG. Nil if it is too large even so. This takes a while for a large picture.
    func compacted() -> ClipboardContent? {
        var result = self
        for index in result.parts.indices {
            guard let place = result.parts[index].formats.firstIndex(where: { $0.type == Self.tiff }),
                  let data = Self.picture(result.parts[index].formats[place].data, as: .png) else { continue }
            result.parts[index].formats[place] = Format(type: Self.png, data: data)
            result.parts[index].hadTIFF = true
        }
        return result.size <= Self.sizeLimit ? result : nil
    }

    /// With the TIFF again, for apps that take nothing else.
    func restored() -> ClipboardContent {
        var result = self
        for index in result.parts.indices where result.parts[index].hadTIFF {
            let picture = result.parts[index].formats.first { Self.compressed.contains($0.type) }
            if let data = picture.flatMap({ Self.picture($0.data, as: .tiff) }) {
                result.parts[index].formats.append(Format(type: Self.tiff, data: data))
            }
        }
        return result
    }

    static let compressed = [png, UTType.jpeg.identifier, UTType.heic.identifier, UTType.gif.identifier]

    private static func picture(_ data: Data, as type: UTType) -> Data? {
        let result = NSMutableData()
        guard let source = CGImageSourceCreateWithData(data as CFData, nil), CGImageSourceGetCount(source) > 0,
              let target = CGImageDestinationCreateWithData(result, type.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImageFromSource(target, source, 0, nil)
        return CGImageDestinationFinalize(target) ? result as Data : nil
    }

    /// The first picture in it.
    var picture: Data? {
        for type in Self.compressed + [Self.tiff] {
            if let data = parts.lazy.compactMap({ $0.data(type) }).first { return data }
        }
        return nil
    }

    var digest: String {
        var hash = SHA256()
        for format in parts.flatMap(\.formats) {
            hash.update(data: Data("\(format.type) \(format.data.count)\n".utf8))
            hash.update(data: format.data)
        }
        return hash.finalize().map { String(format: "%02x", $0) }.joined()
    }
}
