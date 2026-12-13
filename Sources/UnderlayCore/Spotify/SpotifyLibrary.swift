import Foundation
import Observation

/// The user's own lists and what can be changed in them. Lists are kept for a while, because Spotify counts
/// every request.
@MainActor @Observable
public final class SpotifyLibrary {
    private static let keepFor: TimeInterval = 600
    /// The most Spotify takes at once.
    private static let batch = 40

    /// By URI. What isn't here hasn't been asked for.
    private var saved: [String: Bool] = [:]
    private var lists: [SpotifyListSource: (list: SpotifyList, since: Date)] = [:]

    @ObservationIgnored private let session: SpotifySession
    @ObservationIgnored private let now: () -> Date
    /// By playlist.
    @ObservationIgnored private var snapshots: [String: String] = [:]

    public init(session: SpotifySession, now: @escaping () -> Date = Date.init) {
        self.session = session
        self.now = now
    }

    private func service() throws -> any SpotifyService {
        guard let service = session.service else { throw SpotifyError.signedOut }
        return service
    }

    /// After signing out.
    func forget() {
        saved = [:]
        lists = [:]
        snapshots = [:]
    }

    // MARK: Lists

    /// Empty at first; `loadMore` fills it.
    public func list(_ source: SpotifyListSource) -> SpotifyList {
        if let known = lists[source], now().timeIntervalSince(known.since) < Self.keepFor { return known.list }
        let list = SpotifyList { [weak self] next, _ in
            guard let self else { throw CancellationError() }
            let page = try await service().page(source, next: next)
            if source.isLibrary { for item in page.items { saved[item.uri] = true } }
            return page
        }
        lists[source] = (list, now())
        return list
    }

    // MARK: Saved items

    /// Nil if it isn't known yet.
    public func isSaved(_ item: SpotifyItem) -> Bool? { saved[item.uri] }

    /// Asks about those of `items` that aren't known yet, as many as fit in one request.
    public func checkSaved(_ items: [SpotifyItem]) async {
        var seen = Set<String>()
        let uris = items.filter { $0.id != nil && saved[$0.uri] == nil && seen.insert($0.uri).inserted }.prefix(Self.batch).map(\.uri)
        guard !uris.isEmpty, let service = session.service else { return }
        do {
            for (uri, isSaved) in zip(uris, try await service.areSaved(uris)) where saved[uri] == nil { saved[uri] = isSaved }
        } catch {
            session.handle(error) // it only decides between two menu titles
        }
    }

    public func setSaved(_ item: SpotifyItem, _ isSaved: Bool) async throws {
        let service = try service()
        if isSaved { try await service.save([item.uri]) } else { try await service.remove([item.uri]) }
        saved[item.uri] = isSaved
        guard let list = lists[SpotifyListSource.library(for: item.kind)]?.list else { return }
        list.remove(item.uri)
        if isSaved { list.insertFirst(item) }
    }

    // MARK: Playlists

    /// Spotify lets only the owner change a playlist.
    public func canEdit(_ item: SpotifyItem) -> Bool {
        item.kind == .playlist && item.ownerID != nil && item.ownerID == session.profile?.id
    }

    public func createPlaylist(_ details: SpotifyPlaylistDetails) async throws -> SpotifyItem {
        var playlist = try await service().createPlaylist(details)
        playlist.total = playlist.total ?? 0
        saved[playlist.uri] = true
        lists[.playlists]?.list.insertFirst(playlist)
        return playlist
    }

    public func updatePlaylist(_ playlist: SpotifyItem, to details: SpotifyPlaylistDetails) async throws -> SpotifyItem {
        let old = SpotifyPlaylistDetails(playlist)
        guard let id = playlist.id, details != old else { return playlist }
        try await service().updatePlaylist(id, to: details, from: old)
        var changed = playlist
        (changed.name, changed.about, changed.isPublic) = (details.name, details.about, details.isPublic)
        lists[.playlists]?.list.replace(changed)
        if let contents = lists.removeValue(forKey: .contents(playlist)) { lists[.contents(changed)] = contents }
        return changed
    }

    public func add(_ item: SpotifyItem, to playlist: SpotifyItem) async throws {
        guard let id = playlist.id else { throw SpotifyError.notFound }
        try await service().add([item.uri], toPlaylist: id)
        changeTotal(of: playlist, by: 1)
        lists[.contents(playlist)] = nil // the next look loads it with the new song
        snapshots[id] = nil
    }

    /// Returns how many copies were removed: Spotify takes out all of them.
    public func remove(_ item: SpotifyItem, from playlist: SpotifyItem) async throws -> Int {
        guard let id = playlist.id else { throw SpotifyError.notFound }
        snapshots[id] = try await service().remove(item.uri, fromPlaylist: id, snapshot: snapshots[id])
        let count = lists[.contents(playlist)]?.list.remove(item.uri) ?? 1
        changeTotal(of: playlist, by: -count)
        return count
    }

    /// Both are indexes in the playlist's list.
    public func move(from: Int, to: Int, in playlist: SpotifyItem) async throws {
        guard let id = playlist.id, let list = lists[.contents(playlist)]?.list, from != to else { return }
        let (start, end) = (list.entries[from].position, list.entries[to].position)
        list.move(from: from, to: to)
        do {
            snapshots[id] = try await service().moveItem(from: start, to: end, inPlaylist: id, snapshot: snapshots[id])
        } catch {
            list.move(from: to, to: from)
            throw error
        }
    }

    private func changeTotal(of playlist: SpotifyItem, by amount: Int) {
        guard let list = lists[.playlists]?.list, var item = list.entries.first(where: { $0.item.uri == playlist.uri })?.item else { return }
        item.total = item.total.map { max(0, $0 + amount) }
        list.replace(item)
    }
}

extension SpotifyPlaylistDetails {
    public init(_ playlist: SpotifyItem) {
        self.init(name: playlist.name, about: playlist.about ?? "", isPublic: playlist.isPublic ?? false)
    }
}

extension SpotifyListSource {
    /// Whether everything in it is something the user saved.
    var isLibrary: Bool { if case .contents = self { false } else { true } }

    static func library(for kind: SpotifyKind) -> SpotifyListSource {
        switch kind {
        case .track: .likedSongs
        case .album: .albums
        case .artist: .artists
        case .playlist: .playlists
        case .show: .podcasts
        case .episode: .episodes
        }
    }
}
