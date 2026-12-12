import Foundation

extension CalendarEvent {
    /// Everyone invited except the user.
    public var otherGuests: [Attendee] { (attendees ?? []).filter { $0.isSelf != true } }

    /// "Fri, Dec 11 · 10:00 – 11:00 AM", or the days and "All day". An all-day event's end date is
    /// exclusive, so its label ends on the day before.
    public func timeLabel(calendar: Calendar, locale: Locale) -> String {
        let base = Date.FormatStyle(locale: locale, calendar: calendar, timeZone: calendar.timeZone)
        let day = base.weekday(.abbreviated).month(.abbreviated).day()
        let first = start.resolvedDate(in: calendar)
        let last = max(first, end.resolvedDate(in: calendar))

        if isAllDay {
            let lastDay = max(first, calendar.date(byAdding: .day, value: -1, to: last) ?? first)
            let days = lastDay == first ? first.formatted(day)
                : "\(first.formatted(day)) – \(lastDay.formatted(day))"
            return "\(days) · All day"
        }
        if calendar.isDate(first, inSameDayAs: last) {
            let times = Date.IntervalFormatStyle(locale: locale, calendar: calendar, timeZone: calendar.timeZone)
                .hour().minute()
            return "\(first.formatted(day)) · \((first..<last).formatted(times))"
        }
        let time = base.hour().minute()
        return "\(first.formatted(day)), \(first.formatted(time)) – \(last.formatted(day)), \(last.formatted(time))"
    }
}

/// An event description as plain text. Google's web editor stores descriptions as HTML, while other
/// clients store plain text, which is returned unchanged.
public func plainDescription(_ text: String) -> String {
    let tag = #"(?i)</?(a|b|i|u|s|p|br|ul|ol|li|div|span|strong|em|h[1-6]|html-blob)(\s[^>]*)?/?>"#
    guard text.range(of: tag, options: .regularExpression) != nil else { return text }

    // Marks a block edge. Adjacent edges collapse into one line break; a <br> stays its own.
    let edge = "\u{1}"
    var result = replacingLinks(in: text)
    let rules = [
        (#"(?i)<br(\s[^>]*)?/?>"#, "\n"),
        (#"(?i)<li(\s[^>]*)?>"#, "\(edge)• "),
        (#"(?i)</?(p|ul|ol|li|div|h[1-6])(\s[^>]*)?>"#, edge),
        (tag, ""),
        ("\(edge)+", "\n"),
    ]
    for (pattern, replacement) in rules {
        result = result.replacingOccurrences(of: pattern, with: replacement, options: .regularExpression)
    }
    // "&amp;" last, so an escaped entity such as "&amp;lt;" is decoded only once.
    let entities = [("&nbsp;", " "), ("&lt;", "<"), ("&gt;", ">"), ("&quot;", "\""), ("&#39;", "'"), ("&amp;", "&")]
    for (entity, character) in entities {
        result = result.replacingOccurrences(of: entity, with: character)
    }
    return result.trimmingCharacters(in: .whitespacesAndNewlines)
}

/// `<a href="url">label</a>` → `label (url)`, or just the URL when the label repeats it.
private func replacingLinks(in html: String) -> String {
    let pattern = #"<a\s[^>]*?href="([^"]*)"[^>]*>(.*?)</a>"#
    guard let regex = try? NSRegularExpression(pattern: pattern,
                                               options: [.caseInsensitive, .dotMatchesLineSeparators]) else { return html }
    var result = ""
    var copied = html.startIndex
    for match in regex.matches(in: html, range: NSRange(html.startIndex..., in: html)) {
        guard let whole = Range(match.range, in: html), let url = Range(match.range(at: 1), in: html),
              let label = Range(match.range(at: 2), in: html) else { continue }
        result += html[copied..<whole.lowerBound]
        result += html[label] == html[url] ? String(html[url]) : "\(html[label]) (\(html[url]))"
        copied = whole.upperBound
    }
    return result + html[copied...]
}
