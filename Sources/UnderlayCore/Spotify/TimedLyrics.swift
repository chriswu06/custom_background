import Foundation

/// Lyrics with a time for each line, read from the LRC format.
public struct TimedLyrics: Equatable, Sendable {
    public struct Line: Equatable, Sendable {
        /// Seconds into the song.
        public let start: Double
        /// Empty during a pause.
        public let text: String
    }

    /// In the order they are sung.
    public let lines: [Line]

    /// Nil if `lrc` has no text with a time.
    public init?(lrc: String) {
        var offset = 0.0
        var found: [Line] = []
        for raw in lrc.split(whereSeparator: \.isNewline) {
            var rest = raw.drop(while: \.isWhitespace)
            var starts: [Double] = []
            while let match = rest.prefixMatch(of: Self.stamp) {
                let fraction = match.3.flatMap { Double("0.\($0)") } ?? 0
                starts.append((Double(match.1) ?? 0) * 60 + (Double(match.2) ?? 0) + fraction)
                rest = rest[match.range.upperBound...].drop(while: \.isWhitespace)
            }
            if starts.isEmpty, let match = rest.prefixMatch(of: Self.offsetTag) { offset = (Double(match.1) ?? 0) / 1000 }
            let text = String(rest).replacing(Self.wordStamp, with: "").trimmingCharacters(in: .whitespaces)
            found += starts.map { Line(start: $0, text: text) }
        }
        guard found.contains(where: { !$0.text.isEmpty }) else { return nil }
        // Sorting is stable only with the index, and two lines may share a time.
        let sorted = found.enumerated().sorted { ($0.element.start, $0.offset) < ($1.element.start, $1.offset) }.map(\.element)
        var lines: [Line] = []
        for line in sorted where !(line.text.isEmpty && lines.last?.text.isEmpty == true) {
            // A positive offset means the lines are to appear earlier.
            lines.append(Line(start: max(0, line.start - offset), text: line.text))
        }
        self.lines = lines
    }

    /// The line sung at `position`, or nil before the first one.
    public func index(at position: Double) -> Int? {
        lines.lastIndex { $0.start <= position }
    }

    // `Regex` is not Sendable, so these can't be stored.
    private static var stamp: Regex<(Substring, Substring, Substring, Substring?)> { /\[(\d{1,3}):(\d{1,2})(?:[.:](\d{1,3}))?\]/ }
    private static var offsetTag: Regex<(Substring, Substring)> { /\[offset:\s*([+-]?\d+)\s*\]/.ignoresCase() }
    private static var wordStamp: Regex<Substring> { /<\d{1,3}:\d{1,2}(?:[.:]\d{1,3})?>/ }
}
