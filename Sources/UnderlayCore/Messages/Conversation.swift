import Foundation

/// A person or group the user exchanges texts with.
public struct Conversation: Identifiable, Equatable, Sendable {
    public struct Last: Equatable, Sendable {
        public let text: String
        /// Nil for the user.
        public let sender: String?
        public let date: Date
    }

    /// Stays the same, also when another chat with the same person becomes the newest.
    public let id: String
    /// The chats in the database it consists of.
    let chats: [Int]
    /// The one to answer in.
    public let chatGUID: String
    public let isGroup: Bool
    /// What a group was named.
    public let name: String?
    /// Phone numbers and email addresses, without the user's.
    public let people: [String]
    public var last: Last?
    public var unread: Int
    /// Alerts are hidden for it in Messages.
    public var isMuted = false
    /// Its place among the conversations pinned in Messages.
    public var pin: Int?
    /// The names under which Messages may remember that it is muted.
    let groupIDs: Set<String>
    /// The names under which it may be pinned.
    var pinIDs: Set<String> = []

    public func title(_ names: ContactNames) -> String {
        if let name { return name }
        // Short, as Messages does it, if there are several.
        let titles = people.map { address in
            let title = names.title(for: address)
            return people.count > 1 && names.name(for: address) != nil ? title.split(separator: " ").first.map(String.init) ?? title : title
        }
        return titles.isEmpty ? "Unknown" : titles.formatted(.list(type: .and).locale(Locale(identifier: "en")))
    }
}

public struct MessageReaction: Equatable, Sendable {
    public enum Kind: Equatable, Hashable, Sendable {
        case love, like, dislike, laugh, emphasize, question, emoji(String), sticker
    }

    public let kind: Kind
    /// Nil for the user.
    public let sender: String?
}

public struct MessageAttachment: Identifiable, Equatable, Sendable {
    public enum Kind: Equatable, Sendable { case picture, video, audio, file }

    public let id: Int
    public let name: String
    public let kind: Kind
    public let path: String?
    public let size: Int
    /// False if Messages never downloaded it to this Mac.
    public let isHere: Bool
}

/// A text, or something that happened in a group.
public struct ChatMessage: Identifiable, Equatable, Sendable {
    public enum Content: Equatable, Sendable {
        /// Maybe only with attachments.
        case text
        /// Something from an app inside Messages, such as a game.
        case app
        case unsent, unreadable
        case renamed(String?), added(String), removed(String), left, photoChanged

        public var isEvent: Bool {
            switch self {
            case .text, .app, .unreadable: false
            default: true
            }
        }
    }

    public enum State: Equatable, Sendable { case received, sending, sent, delivered, read, failed }

    public struct Reply: Equatable, Sendable {
        public let id: String
        public let text: String
        /// Nil for the user.
        public let sender: String?
    }

    public let id: String
    let row: Int
    public let content: Content
    public internal(set) var text: String
    /// Nil for the user.
    public let sender: String?
    public let date: Date
    /// Not SMS or RCS.
    public let isIMessage: Bool
    public let state: State
    public var isEdited: Bool
    public var reply: Reply?
    public var attachments: [MessageAttachment] = []
    public var reactions: [MessageReaction] = []

    public var myReaction: MessageReaction.Kind? { reactions.first { $0.sender == nil }?.kind }

    /// In a list of conversations or an alert.
    public var summary: String {
        switch content {
        case .text:
            if !text.isEmpty { return text }
            guard let first = attachments.first else { return "" }
            if attachments.count > 1 { return "\(attachments.count) attachments" }
            return switch first.kind {
            case .picture: "Picture"
            case .video: "Video"
            case .audio: "Audio message"
            case .file: first.name
            }
        case .app: return "Message from an app"
        case .unreadable: return "A message Underlay can’t show"
        case .unsent: return "Unsent message"
        case .renamed, .added, .removed, .left, .photoChanged: return ""
        }
    }
}
