import Foundation

/// One emoji of the catalog, with its English name from Unicode.
public struct Emoji: Hashable, Sendable {
    public let text: String
    public let name: String
    /// Light to dark, or empty if it has none.
    public let tones: [String]

    /// 0 is the emoji as it is, 1 to 5 the skin tones from light to dark.
    public func toned(_ tone: Int) -> String { (1...5).contains(tone) && tones.count == 5 ? tones[tone - 1] : text }
}

public struct EmojiGroup: Identifiable, Sendable {
    /// Unicode's name for it, such as "Smileys & Emotion".
    public let id: String
    public let emoji: [Emoji]
}

/// Every emoji, in the order of an emoji keyboard, to react with. Made from Unicode's list by scripts/emoji-catalog.py.
public enum EmojiCatalog {
    public static let groups: [EmojiGroup] = parse(data)

    static func parse(_ data: String) -> [EmojiGroup] {
        var groups: [(String, [Emoji])] = []
        for line in data.split(separator: "\n") {
            if line.hasPrefix("#") {
                groups.append((String(line.dropFirst()), []))
                continue
            }
            let parts = line.split(separator: "\t", omittingEmptySubsequences: false)
            guard parts.count >= 2, !groups.isEmpty else { continue }
            let tones = parts.count > 2 ? parts[2].split(separator: " ").map(String.init) : []
            groups[groups.count - 1].1.append(Emoji(text: String(parts[0]), name: String(parts[1]), tones: tones.count == 5 ? tones : []))
        }
        return groups.map { EmojiGroup(id: $0.0, emoji: $0.1) }
    }

    /// Those whose name has every word of `text`, each at the start of one of its words, or the emoji itself.
    public static func search(_ text: String) -> [Emoji] {
        let words = text.lowercased().split(whereSeparator: \.isWhitespace).map(String.init)
        guard !words.isEmpty else { return [] }
        return groups.flatMap(\.emoji).filter { emoji in
            if words.count == 1, same(words[0], emoji.text) || emoji.tones.contains(where: { same(words[0], $0) }) { return true }
            let names = emoji.name.lowercased().split { !$0.isLetter && !$0.isNumber }
            return words.allSatisfy { word in names.contains { $0.hasPrefix(word) } }
        }
    }

    /// The same emoji, also if one has the sign that asks for color (U+FE0F) and the other doesn't, as Messages leaves it out at times.
    public static func same(_ one: String, _ other: String) -> Bool { plain(one) == plain(other) }

    static func plain(_ emoji: String) -> String { String(String.UnicodeScalarView(emoji.unicodeScalars.filter { $0.value != 0xFE0F })) }

    /// The emoji's entry, also for one of its tones.
    public static func find(_ emoji: String) -> Emoji? {
        groups.lazy.flatMap(\.emoji).first { same($0.text, emoji) || $0.tones.contains { same($0, emoji) } }
    }
}
