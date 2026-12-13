import Foundation

public enum ClipboardKind: String, Codable, Sendable {
    case text, link, picture, files
    /// Something only some apps understand, such as a shape from a drawing app.
    case other
}

/// The app something was copied in.
public struct ClipboardSource: Codable, Equatable, Sendable {
    public let bundleID: String?
    public let name: String

    public init(bundleID: String?, name: String) {
        self.bundleID = bundleID
        self.name = name
    }
}

/// One entry of the history, without its content.
public struct ClipboardItem: Codable, Equatable, Identifiable, Sendable {
    public let id: UUID
    public var date: Date
    public let kind: ClipboardKind
    /// The beginning of the text.
    public let text: String
    /// How many characters the whole text has.
    public let length: Int
    /// Where the files were.
    public let paths: [String]
    public var source: ClipboardSource?
    public var size: Int
    /// The same for the same thing.
    let identity: String

    static let textLimit = 1000
}
