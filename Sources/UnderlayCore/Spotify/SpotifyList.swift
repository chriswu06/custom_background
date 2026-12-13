import Foundation
import Observation

/// A list that is loaded page by page.
@MainActor @Observable
public final class SpotifyList {
    public struct Entry: Identifiable, Equatable, Sendable {
        /// A song can be in a playlist twice, so its URI is not enough.
        public let id: Int
        public var item: SpotifyItem
        /// Its place in Spotify's list, where songs that are gone still count.
        public var position: Int
    }

    typealias Loader = (_ next: URL?, _ page: Int) async throws -> SpotifyPage

    public private(set) var entries: [Entry] = []
    public private(set) var isLoading = false
    /// Why the last page didn't come.
    public private(set) var failure: (any Error)?
    /// True if there is more at Spotify than is ever shown here.
    public private(set) var isCutOff = false
    public private(set) var hasMore = true

    /// The most items to show.
    @ObservationIgnored private let limit: Int?
    @ObservationIgnored private let load: Loader
    @ObservationIgnored private var next: URL?
    @ObservationIgnored private var pages = 0
    @ObservationIgnored private var nextID = 0
    /// Bumped by `reload`, so that a page from before it is dropped.
    @ObservationIgnored private var generation = 0

    init(limit: Int? = nil, first: SpotifyPage? = nil, load: @escaping Loader) {
        self.limit = limit
        self.load = load
        if let first { append(first) }
    }

    public func loadMore() async {
        guard hasMore, !isLoading else { return }
        isLoading = true
        let started = generation
        do {
            let page = try await load(next, pages)
            guard started == generation else { return }
            failure = nil
            append(page)
        } catch {
            guard started == generation else { return }
            if !(error is CancellationError) { failure = error }
        }
        isLoading = false
    }

    public func reload() async {
        generation += 1
        (entries, next, pages, failure) = ([], nil, 0, nil)
        (isLoading, isCutOff, hasMore) = (false, false, true)
        await loadMore()
    }

    private func append(_ page: SpotifyPage) {
        pages += 1
        next = page.next
        for (index, item) in page.items.enumerated() {
            entries.append(Entry(id: nextID, item: item, position: page.positions.indices.contains(index) ? page.positions[index] : entries.count))
            nextID += 1
        }
        hasMore = next != nil
        if let limit, entries.count >= limit, hasMore || entries.count > limit {
            entries = Array(entries.prefix(limit))
            (hasMore, isCutOff) = (false, true)
        }
    }

    // MARK: Changes

    func insertFirst(_ item: SpotifyItem) {
        for index in entries.indices { entries[index].position += 1 }
        entries.insert(Entry(id: nextID, item: item, position: 0), at: 0)
        nextID += 1
    }

    func replace(_ item: SpotifyItem) {
        for index in entries.indices where entries[index].item.uri == item.uri { entries[index].item = item }
    }

    /// Returns how many there were.
    @discardableResult
    func remove(_ uri: String) -> Int {
        let gone = entries.filter { $0.item.uri == uri }.map(\.position)
        entries.removeAll { $0.item.uri == uri }
        for index in entries.indices { entries[index].position -= gone.count { $0 < entries[index].position } }
        return gone.count
    }

    /// Both are indexes in `entries`, `to` the one the entry has afterwards.
    func move(from: Int, to: Int) {
        guard from != to, entries.indices.contains(from), entries.indices.contains(to) else { return }
        let (start, end) = (entries[from].position, entries[to].position)
        for index in entries.indices {
            let position = entries[index].position
            if start < end, position > start, position <= end { entries[index].position -= 1 }
            if end < start, position >= end, position < start { entries[index].position += 1 }
        }
        var entry = entries.remove(at: from)
        entry.position = end
        entries.insert(entry, at: to)
    }
}
