import Foundation

public enum MessageChangeError: Error, Equatable, Sendable {
    /// Underlay has no Accessibility permission.
    case notPermitted
    /// Messages isn't there or didn't start.
    case notAvailable
    /// The text can't be told apart from others in the window of Messages.
    case notFound
    /// Messages has no such command for this text.
    case notOffered
    /// Messages didn't do it.
    case failed
    /// It was done, but doesn't show up.
    case unconfirmed
    /// Messages has a text of its own waiting in the field to write in, which an answer would mix with.
    case busy
    /// The answer went out, but as a text of its own instead of a reply to the one chosen.
    case notThreaded
}

/// Reacts to texts, answers and edits them, and hides the alerts of conversations.
public protocol MessageChanging: Sendable {
    /// The same reaction again takes it back. Any emoji can be one.
    func react(_ kind: MessageReaction.Kind, to place: MessagePlace) async throws(MessageChangeError)
    /// Sends `text` as a reply to the text at `place`, in its thread. `.unconfirmed` if it may have gone out; any other error means it certainly didn't.
    func reply(_ text: String, to place: MessagePlace) async throws(MessageChangeError)
    func edit(_ place: MessagePlace, to text: String) async throws(MessageChangeError)
    /// In the conversation of the text at `place`, which proves that Messages shows that one.
    func setAlerts(hidden: Bool, showing place: MessagePlace) async throws(MessageChangeError)
}

/// What tells a text apart from the others in the window of Messages, which shows no number for it.
public struct MessagePlace: Equatable, Sendable {
    /// A text as that window describes it.
    public struct Seen: Equatable, Sendable {
        public let text: String
        /// Such as "Your iMessage, see you there, 19:17".
        public let label: String

        public init(text: String, label: String) {
            self.text = text
            self.label = label
        }
    }

    public let id: ChatMessage.ID
    public let text: String
    public let isMine: Bool
    public let date: Date
    /// The texts next to it, if there are any.
    public let before: String?
    public let after: String?

    /// `messages` are the conversation's, oldest first.
    public init?(_ id: ChatMessage.ID, in messages: [ChatMessage]) {
        let texts = messages.filter { $0.content == .text && !$0.text.isEmpty }
        guard let place = texts.firstIndex(where: { $0.id == id }) else { return nil }
        self.id = id
        text = texts[place].text
        isMine = texts[place].sender == nil
        date = texts[place].date
        before = place > 0 ? texts[place - 1].text : nil
        after = place + 1 < texts.count ? texts[place + 1].text : nil
    }

    /// Which one of them it is, from top to bottom. Nil if there is any doubt, since the wrong one must never be changed.
    public func find(in seen: [Seen], calendar: Calendar = .current) -> Int? {
        let texts = seen.map { Self.plain($0.text) }
        let found = seen.indices.filter { index in
            guard texts[index] == Self.plain(text), seen[index].label.hasPrefix("Your ") == isMine, isTime(of: seen[index].label, calendar) else { return false }
            if before == nil, after == nil { return true }
            let isAfter = index > 0 && before.map { Self.plain($0) == texts[index - 1] } ?? false
            let isBefore = index + 1 < seen.count && after.map { Self.plain($0) == texts[index + 1] } ?? false
            return isAfter || isBefore
        }
        return found.count == 1 ? found[0] : nil
    }

    private func isTime(of label: String, _ calendar: Calendar) -> Bool {
        guard let found = label.firstMatch(of: /(\d{1,2})[:.](\d{2})\D{0,4}$/), let hour = Int(found.1), let minute = Int(found.2) else { return false }
        let time = calendar.dateComponents([.hour, .minute], from: date)
        return time.minute == minute && time.hour! % 12 == hour % 12
    }

    private static func plain(_ text: String) -> String {
        text.replacingOccurrences(of: "\u{FFFC}", with: "").trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

extension MessageReaction.Kind {
    /// Those that Messages offers for every text.
    public static let standard: [Self] = [.love, .like, .dislike, .laugh, .emphasize, .question]

    /// The name of the command in Messages. Only in English so far.
    public var command: String? {
        switch self {
        case .love: "Heart"
        case .like: "Thumbs up"
        case .dislike: "Thumbs down"
        case .laugh: "Ha ha!"
        case .emphasize: "Exclamation mark"
        case .question: "Question mark"
        case .emoji(let emoji): emoji.isEmpty ? nil : emoji
        case .sticker: nil
        }
    }
}
