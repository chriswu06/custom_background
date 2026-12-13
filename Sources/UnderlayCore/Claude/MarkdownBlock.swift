import Foundation

/// One block of an answer. The texts still hold inline markup; see `InlineRun`.
public enum MarkdownBlock: Equatable, Sendable {
    case heading(level: Int, String)
    case paragraph(String)
    /// `depth` counts from 0. The marker is "•", a number, or empty for a further paragraph of the item before.
    case item(depth: Int, marker: String, String)
    case quote(String)
    case code(language: String, String)

    /// Never fails: whatever isn't markup is a paragraph. Works on unfinished text too.
    public static func parse(_ text: String) -> [MarkdownBlock] {
        var parser = Parser()
        text.split(separator: "\n", omittingEmptySubsequences: false).forEach { parser.read($0) }
        parser.finish()
        return parser.blocks
    }
}

private struct Parser {
    var blocks: [MarkdownBlock] = []
    private var lines: [String] = []
    private var wrap: (String) -> MarkdownBlock = MarkdownBlock.paragraph
    private var fence: Fence?
    /// Where the text of each open list item starts.
    private var items: [Int] = []
    private var wasBlank = false

    private struct Fence {
        let mark: Substring
        let indent: Int
        let language: String
        var lines: [Substring] = []
    }

    mutating func read(_ line: Substring) {
        let indent = line.prefix(while: \.isWhitespace).reduce(0) { $0 + ($1 == "\t" ? 4 : 1) }
        let content = line.drop(while: \.isWhitespace)
        if fence != nil {
            readCode(line, content: content)
            return
        }
        if content.isEmpty {
            finish()
            wasBlank = true
            return
        }
        let afterBlank = wasBlank
        wasBlank = false

        if let mark = Self.fenceMark(content) {
            finish()
            let language = content.dropFirst(mark.count).split(separator: " ").first ?? ""
            fence = Fence(mark: mark, indent: indent, language: String(language))
        } else if Self.isRule(content) {
            finish()
            items = []
        } else if let (level, title) = Self.heading(content) {
            finish()
            items = []
            blocks.append(.heading(level: level, title))
        } else if let (marker, text, width) = Self.item(content) {
            finish()
            // An item is inside the ones whose text starts no further right than its marker.
            items.removeAll { $0 > indent }
            let depth = items.count
            items.append(indent + width)
            begin(text) { .item(depth: depth, marker: marker, $0) }
        } else if content.hasPrefix(">") {
            if !Self.isQuote(wrap("")) { finish() }
            let text = content.dropFirst().trimmingPrefix(" ")
            if lines.isEmpty { begin(String(text), as: MarkdownBlock.quote) } else { lines.append(String(text)) }
        } else if lines.isEmpty {
            if afterBlank, indent == 0 { items = [] } else { items.removeAll { $0 > indent } }
            if items.isEmpty {
                begin(String(content), as: MarkdownBlock.paragraph)
            } else {
                let depth = items.count - 1
                begin(String(content)) { .item(depth: depth, marker: "", $0) }
            }
        } else {
            lines.append(String(content))
        }
    }

    mutating func finish() {
        if let fence {
            blocks.append(.code(language: fence.language, fence.lines.joined(separator: "\n")))
            self.fence = nil
        }
        if !lines.isEmpty { blocks.append(wrap(lines.joined(separator: "\n").trimmingCharacters(in: .whitespaces))) }
        lines = []
        wrap = MarkdownBlock.paragraph
    }

    private mutating func begin(_ text: String, as wrap: @escaping (String) -> MarkdownBlock) {
        lines = [text]
        self.wrap = wrap
    }

    private mutating func readCode(_ line: Substring, content: Substring) {
        guard let open = fence else { return }
        if content.hasPrefix(open.mark), content.allSatisfy({ $0 == open.mark.first || $0.isWhitespace }) {
            finish()
        } else {
            // The block may be inside a list; only its own indent is part of the code.
            let outer = line.prefix(open.indent).prefix(while: \.isWhitespace).count
            fence?.lines.append(line.dropFirst(outer))
        }
    }

    private static func fenceMark(_ content: Substring) -> Substring? {
        guard let first = content.first, first == "`" || first == "~" else { return nil }
        let mark = content.prefix { $0 == first }
        return mark.count >= 3 && !content.dropFirst(mark.count).contains("`") ? mark : nil
    }

    private static func isRule(_ content: Substring) -> Bool {
        let marks = content.filter { !$0.isWhitespace }
        return marks.count >= 3 && ["-", "*", "_"].contains(marks.first) && Set(marks).count == 1
    }

    private static func heading(_ content: Substring) -> (Int, String)? {
        let level = content.prefix { $0 == "#" }.count
        guard 1...6 ~= level, content.dropFirst(level).first == " " else { return nil }
        return (level, content.dropFirst(level).trimmingCharacters(in: .whitespaces))
    }

    /// The marker to show, the text, and how far after the marker's start the text begins.
    private static func item(_ content: Substring) -> (String, String, Int)? {
        let number = content.prefix { $0.isASCII && $0.isNumber }
        let isNumbered = !number.isEmpty && number.count < 10
        let after = isNumbered ? content.dropFirst(number.count) : content
        guard let sign = after.first, (isNumbered ? [".", ")"] : ["-", "*", "+"]).contains(sign) else { return nil }
        let rest = after.dropFirst()
        guard rest.first == " " || rest.isEmpty else { return nil }
        return (isNumbered ? "\(number)." : "•", rest.trimmingCharacters(in: .whitespaces), number.count + 2)
    }

    private static func isQuote(_ block: MarkdownBlock) -> Bool {
        if case .quote = block { true } else { false }
    }
}
