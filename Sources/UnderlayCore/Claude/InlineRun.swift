import Foundation

/// A stretch of text in one style.
public struct InlineRun: Equatable, Sendable {
    public struct Style: OptionSet, Sendable {
        public let rawValue: Int
        public init(rawValue: Int) { self.rawValue = rawValue }
        public static let bold = Style(rawValue: 1)
        public static let italic = Style(rawValue: 2)
        public static let code = Style(rawValue: 4)
        public static let struck = Style(rawValue: 8)
    }

    public var text: String
    public var style: Style
    /// Always a web address.
    public var link: URL?

    public init(_ text: String, _ style: Style = [], link: URL? = nil) {
        self.text = text
        self.style = style
        self.link = link
    }

    /// The text of one block without its markup. Links to anything but web pages are plain text.
    public static func parse(_ markdown: String) -> [InlineRun] {
        let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace,
                                                             failurePolicy: .returnPartiallyParsedIfPossible)
        guard let parsed = try? AttributedString(markdown: markdown, options: options) else { return [InlineRun(markdown)] }
        var runs: [InlineRun] = []
        for part in parsed.runs {
            let intent = part.inlinePresentationIntent ?? []
            var style: Style = []
            if intent.contains(.stronglyEmphasized) { style.insert(.bold) }
            if intent.contains(.emphasized) { style.insert(.italic) }
            if intent.contains(.code) { style.insert(.code) }
            if intent.contains(.strikethrough) { style.insert(.struck) }
            let run = InlineRun(String(parsed[part.range].characters), style, link: part.link.flatMap { webLink($0.absoluteString) })
            // The parser splits where nothing visible changes, such as at a refused link.
            if let last = runs.last, last.style == run.style, last.link == run.link {
                runs[runs.count - 1].text += run.text
            } else {
                runs.append(run)
            }
        }
        return runs.flatMap(\.withBareLinks)
    }

    /// Splits out addresses written without any markup.
    private var withBareLinks: [InlineRun] {
        guard link == nil, !style.contains(.code), text.contains("://"),
              let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) else { return [self] }
        var result: [InlineRun] = []
        var position = text.startIndex
        for match in detector.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
            guard let range = Range(match.range, in: text), text[range].contains("://"),
                  let url = webLink(String(text[range])) else { continue }
            if position < range.lowerBound { result.append(InlineRun(String(text[position..<range.lowerBound]), style)) }
            result.append(InlineRun(String(text[range]), style, link: url))
            position = range.upperBound
        }
        if position < text.endIndex { result.append(InlineRun(String(text[position...]), style)) }
        return result
    }
}
