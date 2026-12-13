import Foundation

/// How one stretch of a line looks. The characters themselves stay as they were typed.
public struct JournalStyle: Equatable, Sendable {
    public enum Kind: Equatable, Sendable {
        /// 1 to 6, for the whole line.
        case heading(Int)
        case bold
        case italic
        /// Characters that only mean something to Markdown.
        case mark
        /// A list item's start, with the space before and after it.
        case listMarker
    }

    public let kind: Kind
    /// In UTF-16 units from the start of the line, as text views count.
    public let range: NSRange
}

private let headingPattern = pattern(#"^(#{1,6})[ \t]+(?=\S)"#)
private let listPattern = pattern(#"^[ \t]*(?:[-*+]|\d{1,9}[.)])[ \t]+"#)
/// What is between the marks holds no such mark itself, so that looking for the end stays quick.
private let bothPattern = pattern(#"(?<![\\*\w])(\*{3})(?=[^\s*])([^*\n]+)(?<=[^\s*])\*{3}(?![*\w])|(?<![\\\w])(_{3})(?=[^\s_])([^_\n]+)(?<=[^\s_])_{3}(?!\w)"#)
private let boldPattern = pattern(#"(?<![\\*])(\*\*)(?=[^\s*])((?:[^*\n]|(?<!\*)\*(?!\*))+)(?<=[^\s*]|[^\s*]\*)\*\*(?!\*)|(?<![\\\w])(__)(?=[^\s_])((?:[^_\n]|(?<!_)_(?!_))+)(?<=\S)__(?!\w)"#)
private let italicPattern = pattern(#"(?<![\\*\w])(\*)(?=[^\s*])((?:[^*\n]|\*\*[^*\n]+\*\*)+)(?<=\S)\*(?![*\w])|(?<![\\\w])(_)(?=[^\s_])((?:[^_\n]|__[^_\n]+__)+)(?<=\S)_(?!\w)"#)

private func pattern(_ text: String) -> NSRegularExpression {
    try! NSRegularExpression(pattern: text) // all of them are constants above
}

/// The light Markdown of the journal: headings, bold, italic and lists.
public func journalStyles(in line: String) -> [JournalStyle] {
    let all = NSRange(location: 0, length: (line as NSString).length)
    var styles: [JournalStyle] = []
    var rest = all
    func skip(_ match: NSTextCheckingResult) {
        rest = NSRange(location: match.range.upperBound, length: all.length - match.range.upperBound)
    }
    if let match = headingPattern.firstMatch(in: line, range: all) {
        styles.append(JournalStyle(kind: .heading(match.range(at: 1).length), range: all))
        styles.append(JournalStyle(kind: .mark, range: match.range))
        skip(match)
    } else if let match = listPattern.firstMatch(in: line, range: all) {
        styles.append(JournalStyle(kind: .listMarker, range: match.range))
        skip(match)
    }
    for (pattern, kinds) in [(bothPattern, [JournalStyle.Kind.bold, .italic]), (boldPattern, [.bold]), (italicPattern, [.italic])] {
        // Transparent: what is before `rest` still counts as before a mark.
        for match in pattern.matches(in: line, options: .withTransparentBounds, range: rest) {
            let alternative = match.range(at: 1).location == NSNotFound ? 3 : 1
            let mark = match.range(at: alternative), text = match.range(at: alternative + 1)
            styles += kinds.map { JournalStyle(kind: $0, range: text) }
            styles.append(JournalStyle(kind: .mark, range: mark))
            styles.append(JournalStyle(kind: .mark, range: NSRange(location: text.upperBound, length: mark.length)))
        }
    }
    return styles
}
