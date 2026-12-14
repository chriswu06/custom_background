import Foundation

public enum AppSearch {
    /// The apps whose name matches, best first. Equally good ones keep their order. Nothing typed
    /// matches every app.
    public static func results(for query: String, in apps: [InstalledApp]) -> [InstalledApp] {
        results(for: query, in: apps, name: \.name)
    }

    /// The same for anything else that has a name.
    static func results<Item>(for query: String, in items: [Item], name: (Item) -> String) -> [Item] {
        let query = fold(query.trimmingCharacters(in: .whitespaces))
        guard !query.isEmpty else { return items }
        let ranked = items.compactMap { item in rank(name(item), for: query).map { ($0, item) } }
        return Rank.allCases.flatMap { rank in ranked.filter { $0.0 == rank }.map(\.1) }
    }

    /// Whether a key pressed while nothing is typed in begins a search.
    public static func starts(with characters: String, modifiers: Shortcut.Modifiers) -> Bool {
        guard modifiers.isDisjoint(with: [.command, .control]), characters.count == 1,
              let character = characters.first else { return false }
        return character.isLetter || character.isNumber
    }

    private enum Rank: CaseIterable { case nameStart, wordStart, part, initials }

    private static func rank(_ name: String, for query: String) -> Rank? {
        let folded = fold(name)
        if folded.hasPrefix(query) { return .nameStart }
        let words = wordStarts(in: name, compounds: true)
        if words.contains(where: { fold(String(name[$0...])).hasPrefix(query) }) { return .wordStart }
        if folded.contains(query) { return .part }
        // Both "ipm" and "im" are the initials of "iPhone Mirroring".
        let initials = [words, wordStarts(in: name, compounds: false)].map { fold(String($0.map { name[$0] })) }
        return initials.contains { $0.contains(query) } ? .initials : nil
    }

    /// Where the words begin. With `compounds` also the "T" of "FaceTime".
    private static func wordStarts(in name: String, compounds: Bool) -> [String.Index] {
        var previous: Character = " "
        return name.indices.filter { index in
            let character = name[index]
            defer { previous = character }
            guard character.isLetter || character.isNumber else { return false }
            return !(previous.isLetter || previous.isNumber) || (compounds && previous.isLowercase && character.isUppercase)
        }
    }

    private static func fold(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
    }
}
