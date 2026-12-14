import Foundation

public struct Headline: Equatable, Identifiable, Sendable {
    public let title: String
    public let url: URL
    public let date: Date?

    public var id: URL { url }

    public init(title: String, url: URL, date: Date?) {
        self.title = title
        self.url = url
        self.date = date
    }
}

/// What is in an RSS, RDF or Atom file, in its own order.
public struct NewsFeed: Equatable, Sendable {
    public let title: String
    public let headlines: [Headline]

    /// Nil if this isn't a feed.
    public init?(_ data: Data) {
        let reader = FeedReader(), parser = XMLParser(data: data)
        parser.delegate = reader
        parser.shouldResolveExternalEntities = false
        // If the file is damaged, what came before the damage is still good.
        parser.parse()
        guard reader.isFeed else { return nil }
        var seen = Set<URL>()
        title = reader.title.plainText
        headlines = reader.items.compactMap { item in
            let title = item.title.plainText
            guard !title.isEmpty, let url = URL(string: item.link.trimmingCharacters(in: .whitespacesAndNewlines)),
                  ["https", "http"].contains(url.scheme?.lowercased()), url.host()?.isEmpty == false, seen.insert(url).inserted else { return nil }
            return Headline(title: title, url: url, date: Self.date(item.date))
        }
    }

    /// The feed a web page names for itself.
    public static func address(in page: Data, of url: URL) -> URL? {
        let text = String(decoding: page.prefix(500_000), as: UTF8.self)
        for tag in text.matches(of: #/<link\b[^>]*>/#.ignoresCase()) {
            func value(_ name: String) -> String? {
                let quoted = try? Regex("\\b\(name)\\s*=\\s*(?:\"([^\"]*)\"|'([^']*)')", as: (Substring, Substring?, Substring?).self).ignoresCase()
                return quoted.flatMap { tag.output.firstMatch(of: $0) }.flatMap { $0.output.1 ?? $0.output.2 }.map(String.init)
            }
            guard ["application/rss+xml", "application/atom+xml"].contains(value("type")?.lowercased()), let address = value("href")?.plainText,
                  let found = URL(string: address, relativeTo: url)?.absoluteURL, ["https", "http"].contains(found.scheme) else { continue }
            return found
        }
        return nil
    }

    private static func date(_ text: String) -> Date? {
        for style in [Date.ISO8601FormatStyle(), Date.ISO8601FormatStyle(includingFractionalSeconds: true)] {
            if let date = try? Date(text, strategy: style) { return date }
        }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = .gmt
        for format in ["EEE, d MMM yyyy HH:mm:ss zzz", "EEE, d MMM yyyy HH:mm zzz", "d MMM yyyy HH:mm:ss zzz", "yyyy-MM-dd"] {
            formatter.dateFormat = format
            if let date = formatter.date(from: text) { return date }
        }
        return nil
    }
}

private final class FeedReader: NSObject, XMLParserDelegate {
    struct Item {
        var title = "", link = ""
        /// By the element's name. Some feeds say it twice.
        var dates: [String: String] = [:]
        var date: String {
            // A story that was changed later was published at the other time.
            ["pubDate", "published", "dc:date", "updated"].lazy.compactMap { dates[$0]?.trimmingCharacters(in: .whitespacesAndNewlines) }.first { !$0.isEmpty } ?? ""
        }
    }

    private(set) var isFeed = false
    private(set) var title = ""
    private(set) var items: [Item] = []
    /// The elements that are open, with their prefixes.
    private var path: [String] = []
    private var item: Item?

    func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName: String?, attributes: [String: String]) {
        if path.isEmpty { isFeed = ["rss", "feed", "rdf:RDF"].contains(name) }
        guard isFeed else { return parser.abortParsing() }
        path.append(name)
        if name == "item" || name == "entry" { item = Item() }
        // Atom has the address in an attribute. Without a "rel" it is the story itself.
        if name == "link", isInItem, let address = attributes["href"], attributes["rel"] ?? "alternate" == "alternate", item?.link.isEmpty == true { item?.link = address }
    }

    /// Directly in an item, not in something that is part of it.
    private var isInItem: Bool { item != nil && path.count >= 2 && ["item", "entry"].contains(path[path.count - 2]) }

    func parser(_ parser: XMLParser, foundCharacters text: String) { add(text) }
    func parser(_ parser: XMLParser, foundCDATA data: Data) { add(String(decoding: data, as: UTF8.self)) }

    private func add(_ text: String) {
        guard let name = path.last else { return }
        if isInItem {
            switch name {
            case "title": item?.title += text
            case "link": item?.link += text
            case "pubDate", "dc:date", "published", "updated": item?.dates[name, default: ""] += text
            default: break
            }
        } else if item == nil, name == "title", path.count >= 2, ["channel", "feed"].contains(path[path.count - 2]) {
            title += text
        }
    }

    func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
        if name == "item" || name == "entry", let item {
            items.append(item)
            self.item = nil
        }
        path.removeLast()
    }
}

extension String {
    /// Without tags, and with characters instead of their codes.
    var plainText: String {
        var text = self
        // Codes first: Atom writes its tags with them. What was coded twice is a character of the title.
        text = text.decodingEntities.replacing(#/<\/?[a-zA-Z][^>]*>/#, with: "").decodingEntities
        return text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    private var decodingEntities: String {
        guard contains("&") else { return self }
        let names = ["amp": "&", "lt": "<", "gt": ">", "quot": "\"", "apos": "'", "nbsp": " ", "rsquo": "’", "lsquo": "‘", "rdquo": "”", "ldquo": "“",
                     "ndash": "–", "mdash": "—", "hellip": "…"]
        return replacing(#/&(?:#(\d{1,7})|#[xX]([0-9a-fA-F]{1,6})|([a-zA-Z]{2,8}));/#) { match in
            if let name = match.output.3 { return names[String(name)] ?? String(match.output.0) }
            let code = match.output.1.flatMap { UInt32($0) } ?? match.output.2.flatMap { UInt32($0, radix: 16) }
            return code.flatMap(Unicode.Scalar.init).map { String($0) } ?? String(match.output.0)
        }
    }
}
