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
    public struct Story: Equatable, Identifiable, Sendable {
        public let headline: Headline
        /// Whose it is.
        public let source: String
        public var id: URL { headline.url }
    }

    /// A topic or a source.
    public struct Group: Equatable, Identifiable, Sendable {
        public let id: String
        public let title: String
        /// Whether the stories are from different sources.
        public let isMixed: Bool
        /// The newest first.
        public let stories: [Story]
        /// Why there is nothing newer.
        public let problem: String?
    }

    private struct Loaded {
        var headlines: [Headline] = []
        var problem: String?
        /// When it was asked the last time.
        var asked: Date?
    }

    private static let key = "newsSources", topicsKey = "newsTopics"
    private static let freshness: TimeInterval = 4 * 3600
    /// After a failure.
    private static let pause: TimeInterval = 10 * 60
    /// In the overview, kept of one source, and groups.
    private static let most = 18, mostOfSource = 40, mostGroups = 12
    /// More than any feed needs.
    private nonisolated static let largest = 8_000_000

    public private(set) var sources: [NewsSource] { didSet { defaults?.set(try? JSONEncoder().encode(sources), forKey: Self.key) } }
    private var topics: [String] { didSet { defaults?.set(topics, forKey: Self.topicsKey) } }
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
        topics = (defaults?.stringArray(forKey: Self.topicsKey) ?? []).filter { name in NewsTopic.all.contains { $0.id == name } }
    }

    public var isFull: Bool { sources.count + topics.count >= Self.mostGroups }
    /// Whether nothing is chosen.
    public var isEmpty: Bool { sources.isEmpty && topics.isEmpty }

    /// The known sources, and after them those the user added.
    public var choices: [NewsSource] { NewsSource.known + sources.filter { source in !NewsSource.known.contains { $0.feed == source.feed } } }

    public func isChosen(_ topic: NewsTopic) -> Bool { topics.contains(topic.id) }
    public func isChosen(_ source: NewsSource) -> Bool { sources.contains { $0.feed == source.feed } }

    /// Topics first, in their own order. The more there are, the fewer stories of each.
    public var groups: [Group] {
        let count = max(2, Self.most / max(1, sources.count + topics.count))
        return chosenTopics.map { topic in
            let problems = topic.sources.compactMap { loaded[$0.feed]?.problem }
            return Group(id: topic.id, title: topic.name, isMixed: true, stories: mixed(topic.sources, count),
                         // One of several may fail without a word.
                         problem: problems.count == topic.sources.count ? problems.first : nil)
        } + sources.map { source in
            Group(id: source.feed.absoluteString, title: source.name, isMixed: false, stories: Array(stories(of: source).prefix(count)), problem: loaded[source.feed]?.problem)
        }
    }

    /// Everything there is in one group.
    public func stories(in group: String) -> [Story] {
        if let topic = chosenTopics.first(where: { $0.id == group }) { return Self.newestFirst(unique(topic.sources.flatMap(stories))) }
        return sources.first { $0.feed.absoluteString == group }.map(stories) ?? []
    }

    private var chosenTopics: [NewsTopic] { NewsTopic.all.filter(isChosen) }

    private func stories(of source: NewsSource) -> [Story] { (loaded[source.feed]?.headlines ?? []).map { Story(headline: $0, source: source.name) } }

    /// In turns, so that a source with a new story every few minutes doesn't take all the room.
    private func mixed(_ sources: [NewsSource], _ count: Int) -> [Story] {
        let lists = sources.map { Self.newestFirst(stories(of: $0)) }
        let turns = (0..<(lists.map(\.count).max() ?? 0)).flatMap { turn in lists.compactMap { $0.indices.contains(turn) ? $0[turn] : nil } }
        return Self.newestFirst(Array(unique(turns).prefix(count)))
    }

    private func unique(_ stories: [Story]) -> [Story] {
        var links = Set<URL>(), titles = Set<String>()
        return stories.filter { links.insert($0.id).inserted && titles.insert($0.headline.title.lowercased()).inserted }
    }

    /// Those without a date keep their order, at the end.
    private static func newestFirst(_ stories: [Story]) -> [Story] {
        stories.enumerated().sorted { ($0.element.headline.date ?? .distantPast, $1.offset) > ($1.element.headline.date ?? .distantPast, $0.offset) }.map(\.element)
    }

    /// Each once.
    private var feeds: [URL] {
        var seen = Set<URL>()
        return (chosenTopics.flatMap(\.sources) + sources).map(\.feed).filter { seen.insert($0).inserted }
    }

    // MARK: Loading

    /// Asks the sources that weren't asked for some hours, or all of them.
    public func refresh(always: Bool = false) async {
        guard !isLoading else { return }
        let due = feeds.filter { feed in
            guard !always, let last = loaded[feed], let asked = last.asked else { return true }
            return now().timeIntervalSince(asked) >= (last.problem == nil ? Self.freshness : Self.pause)
        }
        guard !due.isEmpty else { return }
        isLoading = true
        defer { isLoading = false }
        let transport = transport
        await withTaskGroup(of: (URL, Result<NewsFeed, any Error>).self) { group in
            for feed in due {
                group.addTask {
                    do { return (feed, .success(try await Self.feed(at: feed, transport).feed)) } catch { return (feed, .failure(error)) }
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
            (entry.headlines, entry.problem) = (Array(feed.headlines.prefix(Self.mostOfSource)), nil)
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
            forgetUnused()
        } else if !isFull {
            sources.append(source)
            await refresh()
        }
    }

    public func toggle(_ topic: NewsTopic) async {
        if isChosen(topic) {
            topics.removeAll { $0 == topic.id }
            forgetUnused()
        } else if !isFull {
            topics.append(topic.id)
            await refresh()
        }
    }

    private func forgetUnused() {
        let used = Set(feeds)
        loaded = loaded.filter { used.contains($0.key) }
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
