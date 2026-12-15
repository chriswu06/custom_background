import Foundation

/// A list in the user's library, or the contents of something.
public enum SpotifyListSource: Hashable, Sendable {
    case playlists, likedSongs, albums, artists, podcasts, episodes
    /// The songs of an album or playlist, the albums of an artist, the episodes of a podcast.
    case contents(SpotifyItem)
}

public struct SpotifyPage: Equatable, Sendable {
    public var items: [SpotifyItem]
    /// The items' places in the whole list. Places of songs that are no longer available are skipped.
    public var positions: [Int]
    /// Where the rest is; nil on the last page.
    public var next: URL?
    public var total: Int?

    public init(items: [SpotifyItem] = [], positions: [Int] = [], next: URL? = nil, total: Int? = nil) {
        self.items = items
        self.positions = positions
        self.next = next
        self.total = total
    }
}

public struct SpotifyProfile: Equatable, Sendable {
    public let id: String
    public let name: String?

    public init(id: String, name: String?) {
        self.id = id
        self.name = name
    }
}

/// What the Web API does for the panel. Every call needs a sign-in.
public protocol SpotifyService: Sendable {
    func profile() async throws -> SpotifyProfile

    /// Nil if nothing is open anywhere.
    func playback() async throws -> SpotifyPlayback?
    func perform(_ command: SpotifyCommand) async throws
    func devices() async throws -> [SpotifyDevice]
    func transfer(to deviceID: String) async throws
    func queue() async throws -> [SpotifyItem]
    /// The songs and episodes played last, the newest first, each once.
    func recentlyPlayed() async throws -> [SpotifyItem]
    func addToQueue(_ uri: String) async throws

    /// `next` is nil for the first page.
    func page(_ source: SpotifyListSource, next: URL?) async throws -> SpotifyPage
    func search(_ text: String, kinds: [SpotifyKind], offset: Int) async throws -> [SpotifyKind: SpotifyPage]

    /// At most 40 at a time.
    func areSaved(_ uris: [String]) async throws -> [Bool]
    func save(_ uris: [String]) async throws
    func remove(_ uris: [String]) async throws

    func createPlaylist(_ details: SpotifyPlaylistDetails) async throws -> SpotifyItem
    func updatePlaylist(_ id: String, to new: SpotifyPlaylistDetails, from old: SpotifyPlaylistDetails) async throws
    func add(_ uris: [String], toPlaylist id: String) async throws
    /// Removes every copy of the song. These return the playlist's new version.
    func remove(_ uri: String, fromPlaylist id: String, snapshot: String?) async throws -> String?
    /// `to` is the item's place afterwards.
    func moveItem(from: Int, to: Int, inPlaylist id: String, snapshot: String?) async throws -> String?
}
