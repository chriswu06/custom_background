import Foundation

/// What the Claude panel keeps between launches. Conversations themselves are kept by Claude Code.
@MainActor
public final class ClaudeMemory {
    private enum Key {
        static let lastChat = "claude.lastChat"
        static let model = "claude.model"
        static let folders = "claude.recentFolders"
        static let duet = "claude.showsDuet"
    }

    private static let folderLimit = 8
    private let defaults: UserDefaults?

    /// The session ID of the last chat.
    public var lastChat: String? { didSet { defaults?.set(lastChat, forKey: Key.lastChat) } }
    public var model: ChatModel { didSet { defaults?.set(model.rawValue, forKey: Key.model) } }
    /// Whether the panel was on Claude Duet the last time.
    public var showsDuet: Bool { didSet { defaults?.set(showsDuet, forKey: Key.duet) } }
    /// Where sessions were started, the latest first.
    public private(set) var folders: [URL] {
        didSet { defaults?.set(folders.map { $0.path(percentEncoded: false) }, forKey: Key.folders) }
    }

    /// Without `defaults` it forgets everything when Underlay quits.
    public init(_ defaults: UserDefaults?) {
        self.defaults = defaults
        lastChat = defaults?.string(forKey: Key.lastChat).flatMap(sessionID)
        model = defaults?.string(forKey: Key.model).flatMap(ChatModel.init) ?? .standard
        showsDuet = defaults?.bool(forKey: Key.duet) ?? false
        folders = (defaults?.stringArray(forKey: Key.folders) ?? []).map { URL(filePath: $0, directoryHint: .isDirectory) }
    }

    public func remember(folder: URL) {
        let path = folder.standardizedFileURL.path
        folders = Array(([folder] + folders.filter { $0.standardizedFileURL.path != path }).prefix(Self.folderLimit))
    }
}

/// `text` if it can be an ID of Claude Code's, so that nothing else ends up among the command's arguments.
func sessionID(_ text: String) -> String? {
    let isID = !text.isEmpty && text.count <= 64 && text.first != "-"
        && text.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-" || $0 == "_") }
    return isID ? text : nil
}
