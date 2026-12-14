import Foundation
import Observation

public struct NewsSource: Codable, Equatable, Identifiable, Sendable {
    public let name: String
    public let feed: URL

    public var id: URL { feed }

    public init(name: String, feed: URL) {
        self.name = name
        self.feed = feed
    }

    /// Offered to choose from. All of them answered on 2026-12-14.
    public static let known = [
        ("Al Jazeera", "https://www.aljazeera.com/xml/rss/all.xml"),
        ("Ars Technica", "https://feeds.arstechnica.com/arstechnica/index"),
        ("BBC News", "https://feeds.bbci.co.uk/news/rss.xml"),
        ("Deutsche Welle", "https://rss.dw.com/rdf/rss-en-top"),
        ("The Guardian", "https://www.theguardian.com/international/rss"),
        ("Hacker News", "https://news.ycombinator.com/rss"),
        ("Nature", "https://www.nature.com/nature.rss"),
        ("The New York Times", "https://rss.nytimes.com/services/xml/rss/nyt/HomePage.xml"),
        ("NPR", "https://feeds.npr.org/1001/rss.xml"),
        ("tagesschau", "https://www.tagesschau.de/index~rss2.xml"),
        ("The Verge", "https://www.theverge.com/rss/index.xml"),
        ("The Wall Street Journal", "https://feeds.content.dowjones.io/public/rss/RSSWorldNews"),
    ].map { NewsSource(name: $0.0, feed: URL(string: $0.1)!) }
}

private enum NewsError: LocalizedError {
    case noFeed, status(Int)

    var errorDescription: String? {
        switch self {
        case .noFeed: "There is no news feed at this address."
        case .status(let code): "It answered with error \(code)."
        }
    }
}

/// A few headlines from the sources the user chose.
@MainActor @Observable
public final class NewsModel {
    public struct Group: Equatable, Identifiable, Sendable {
        public let source: NewsSource
        public let headlines: [Headline]
        /// Why there is nothing newer.
        public let problem: String?
        public var id: URL { source.id }
    }

    private struct Loaded {
        var headlines: [Headline] = []
        var problem: String?
        /// When it was asked the last time.
        var asked: Date?
    }

    private static let key = "newsSources"
    private static let freshness: TimeInterval = 4 * 3600
    /// After a failure.
    private static let pause: TimeInterval = 10 * 60
    private static let most = 15, mostSources = 6
    /// More than any feed needs.
    private nonisolated static let largest = 8_000_000

    public private(set) var sources: [NewsSource] { didSet { defaults?.set(try? JSONEncoder().encode(sources), forKey: Self.key) } }
    public private(set) var isLoading = false
    public private(set) var isAdding = false
    /// Why the last address could not be added.
    public private(set) var addProblem: String?
    /// When headlines came in the last time.
    public private(set) var updated: Date?
    private var loaded: [URL: Loaded] = [:]

    @ObservationIgnored private let transport: any HTTPTransport
    /// Nil for the demo, which saves nothing.
    @ObservationIgnored private let defaults: UserDefaults?
    @ObservationIgnored private let now: () -> Date

    public init(transport: any HTTPTransport, defaults: UserDefaults?, now: @escaping () -> Date = { .now }) {
        self.transport = transport
        self.defaults = defaults
        self.now = now
        sources = defaults?.data(forKey: Self.key).flatMap { try? JSONDecoder().decode([NewsSource].self, from: $0) } ?? []
    }

    public var isFull: Bool { sources.count >= Self.mostSources }

    /// The known sources, and after them those the user added.
    public var choices: [NewsSource] { NewsSource.known + sources.filter { source in !NewsSource.known.contains { $0.feed == source.feed } } }

    public func isChosen(_ source: NewsSource) -> Bool { sources.contains { $0.feed == source.feed } }

    /// The fewer headlines of each source, the more sources there are.
    public var groups: [Group] {
        let count = max(1, Self.most / max(1, sources.count))
        return sources.map { source in
            let loaded = loaded[source.feed]
            return Group(source: source, headlines: Array((loaded?.headlines ?? []).prefix(count)), problem: loaded?.problem)
        }
    }

    // MARK: Loading

    /// Asks the sources that weren't asked for some hours, or all of them.
    public func refresh(always: Bool = false) async {
        guard !isLoading else { return }
        let due = sources.filter { source in
            guard !always, let last = loaded[source.feed], let asked = last.asked else { return true }
            return now().timeIntervalSince(asked) >= (last.problem == nil ? Self.freshness : Self.pause)
        }
        guard !due.isEmpty else { return }
        isLoading = true
        defer { isLoading = false }
        let transport = transport
        await withTaskGroup(of: (URL, Result<NewsFeed, any Error>).self) { group in
            for source in due {
                group.addTask {
                    do { return (source.feed, .success(try await Self.feed(at: source.feed, transport).feed)) } catch { return (source.feed, .failure(error)) }
                }
            }
            for await (url, result) in group {
                // Leaving the tab stops the request, which says nothing about the source.
                if case .failure(let error) = result, error is CancellationError || (error as? URLError)?.code == .cancelled { continue }
                take(result, for: url)
            }
        }
    }

    private func take(_ result: Result<NewsFeed, any Error>, for url: URL) {
        var entry = loaded[url] ?? Loaded()
        entry.asked = now()
        switch result {
        case .success(let feed):
            (entry.headlines, entry.problem) = (Array(feed.headlines.prefix(Self.most)), nil)
            updated = now()
        case .failure(let error): entry.problem = error.localizedDescription
        }
        loaded[url] = entry
    }

    /// The feed at this address, or the one the page there names.
    private nonisolated static func feed(at url: URL, _ transport: any HTTPTransport, mayLookFurther: Bool = false) async throws -> (url: URL, feed: NewsFeed) {
        var request = URLRequest(url: url, timeoutInterval: 20)
        request.setValue("application/rss+xml, application/atom+xml, application/xml;q=0.9, */*;q=0.5", forHTTPHeaderField: "Accept")
        let (data, response) = try await transport.send(request)
        guard response.statusCode == 200 else { throw NewsError.status(response.statusCode) }
        guard data.count <= largest else { throw NewsError.noFeed }
        if let feed = NewsFeed(data) { return (url, feed) }
        guard mayLookFurther, let address = NewsFeed.address(in: data, of: response.url ?? url) else { throw NewsError.noFeed }
        return try await Self.feed(at: address, transport)
    }

    // MARK: Choosing

    public func toggle(_ source: NewsSource) async {
        if isChosen(source) {
            sources.removeAll { $0.feed == source.feed }
            loaded[source.feed] = nil
        } else if !isFull {
            sources.append(source)
            await refresh()
        }
    }

    /// True if the source at this address is in the list now.
    public func add(_ typed: String) async -> Bool {
        guard !isAdding else { return false }
        addProblem = nil
        guard let url = Self.address(typed) else {
            addProblem = "This is not a web address."
            return false
        }
        if sources.contains(where: { $0.feed == url }) { return true }
        guard !isFull else { return false }
        isAdding = true
        defer { isAdding = false }
        do {
            let (address, feed) = try await Self.feed(at: url, transport, mayLookFurther: true)
            guard !sources.contains(where: { $0.feed == address }) else { return true }
            sources.append(NewsSource(name: feed.title.isEmpty ? address.host() ?? "Feed" : String(feed.title.prefix(60)), feed: address))
            take(.success(feed), for: address)
            return true
        } catch {
            addProblem = error.localizedDescription
            return false
        }
    }

    /// Only over a secure connection.
    private static func address(_ typed: String) -> URL? {
        var text = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        for scheme in ["feed://", "http://", "https://"] where text.lowercased().hasPrefix(scheme) { text.removeFirst(scheme.count) }
        guard !text.contains(where: \.isWhitespace), let url = URL(string: "https://" + text), let host = url.host(), host.contains(".") else { return nil }
        return url.path().isEmpty ? url.appending(path: "/") : url
    }
}
