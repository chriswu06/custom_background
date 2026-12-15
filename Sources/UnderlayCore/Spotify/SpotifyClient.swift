import Foundation

public final class SpotifyClient: SpotifyService {
    private static let root = URL(string: "https://api.spotify.com/v1")!
    /// What Spotify allows per page for most lists, for search and for an artist's albums.
    private static let pageSize = 50
    static let searchPageSize = 10

    private let connection: SpotifyConnection
    private let now: @Sendable () -> Date
    /// Builds plain REST addresses; nothing in it is Google's.
    private let requests = GoogleRequests(baseURL: root)

    public init(auth: SpotifyAuth, transport: any HTTPTransport, now: @escaping @Sendable () -> Date = Date.init,
                sleep: @escaping @Sendable (Duration) async throws -> Void = { try await Task.sleep(for: $0) }) {
        connection = SpotifyConnection(auth: auth, transport: transport, now: now, sleep: sleep)
        self.now = now
    }

    // MARK: The player

    public func profile() async throws -> SpotifyProfile {
        let me: SpotifyJSON.Owner = try await get(["me"])
        guard let id = me.id else { throw SpotifyError.notFound }
        return SpotifyProfile(id: id, name: me.display_name)
    }

    public func playback() async throws -> SpotifyPlayback? {
        let data = try await send("GET", ["me", "player"], [("additional_types", "track,episode")])
        guard !data.isEmpty else { return nil }
        return try JSONDecoder().decode(SpotifyJSON.Player.self, from: data).playback(now: now())
    }

    public func perform(_ command: SpotifyCommand) async throws {
        let player = ["me", "player"]
        switch command {
        case .resume: try await send("PUT", player + ["play"])
        case .pause: try await send("PUT", player + ["pause"])
        case .next: try await send("POST", player + ["next"])
        case .previous: try await send("POST", player + ["previous"])
        case .seek(let seconds): try await send("PUT", player + ["seek"], [("position_ms", "\(Int(seconds * 1000))")])
        case .volume(let percent): try await send("PUT", player + ["volume"], [("volume_percent", "\(percent)")])
        case .shuffle(let isOn): try await send("PUT", player + ["shuffle"], [("state", "\(isOn)")])
        case .repeats(let mode): try await send("PUT", player + ["repeat"], [("state", mode.rawValue)])
        case .play(let request): try await send("PUT", player + ["play"], body: PlayBody(request))
        }
    }

    public func devices() async throws -> [SpotifyDevice] {
        let answer: SpotifyJSON.Devices = try await get(["me", "player", "devices"])
        return answer.devices.map(\.device)
    }

    public func transfer(to deviceID: String) async throws {
        try await send("PUT", ["me", "player"], body: ["device_ids": [deviceID]])
    }

    public func queue() async throws -> [SpotifyItem] {
        let answer: SpotifyJSON.Queue = try await get(["me", "player", "queue"])
        return (answer.queue ?? []).compactMap { $0.value?.item }
    }

    public func recentlyPlayed() async throws -> [SpotifyItem] {
        let answer: SpotifyJSON.Recent = try await get(["me", "player", "recently-played"], [("limit", "30")])
        var seen = Set<String>()
        return (answer.items ?? []).compactMap { $0.value?.item }.filter { seen.insert($0.uri).inserted }
    }

    public func addToQueue(_ uri: String) async throws {
        try await send("POST", ["me", "player", "queue"], [("uri", uri)])
    }

    // MARK: Lists

    public func page(_ source: SpotifyListSource, next: URL?) async throws -> SpotifyPage {
        let request: URLRequest
        if let next {
            // The address comes from an answer, and the token must not go anywhere else.
            guard next.scheme == "https", next.host() == Self.root.host() else { throw SpotifyError.notFound }
            request = URLRequest(url: next)
        } else {
            let (path, query) = try Self.address(of: source)
            request = requests.request("GET", path, query: query.map { URLQueryItem(name: $0.0, value: $0.1) })
        }
        let data = try await connection.send(request)
        if source == .artists { return try JSONDecoder().decode(SpotifyJSON.Following.self, from: data).artists.page() }
        var parent: SpotifyItem?
        if case .contents(let item) = source { parent = item }
        return try JSONDecoder().decode(SpotifyJSON.Page.self, from: data).page(filling: parent)
    }

    private static func address(of source: SpotifyListSource) throws -> (path: [String], query: [(String, String)]) {
        let limit = [("limit", "\(pageSize)")]
        switch source {
        case .playlists: return (["me", "playlists"], limit)
        case .likedSongs: return (["me", "tracks"], limit)
        case .albums: return (["me", "albums"], limit)
        case .artists: return (["me", "following"], [("type", "artist")] + limit)
        case .podcasts: return (["me", "shows"], limit)
        case .episodes: return (["me", "episodes"], limit)
        case .contents(let item):
            guard let id = item.id else { throw SpotifyError.notFound }
            switch item.kind {
            case .album: return (["albums", id, "tracks"], limit)
            case .artist: return (["artists", id, "albums"], [("limit", "10"), ("include_groups", "album,single")])
            case .playlist: return (["playlists", id, "items"], limit + [("additional_types", "track,episode")])
            case .show: return (["shows", id, "episodes"], limit)
            case .track, .episode: throw SpotifyError.notFound
            }
        }
    }

    public func search(_ text: String, kinds: [SpotifyKind], offset: Int) async throws -> [SpotifyKind: SpotifyPage] {
        let answer: SpotifyJSON.Search = try await get(["search"], [
            ("q", String(text.prefix(250))), ("type", kinds.map(\.rawValue).joined(separator: ",")),
            ("limit", "\(Self.searchPageSize)"), ("offset", "\(offset)"),
        ])
        return Dictionary(uniqueKeysWithValues: kinds.compactMap { kind in answer[kind].map { (kind, $0.page()) } })
    }

    // MARK: The library

    public func areSaved(_ uris: [String]) async throws -> [Bool] {
        try await get(["me", "library", "contains"], [("uris", uris.joined(separator: ","))])
    }

    public func save(_ uris: [String]) async throws {
        try await send("PUT", ["me", "library"], [("uris", uris.joined(separator: ","))])
    }

    public func remove(_ uris: [String]) async throws {
        try await send("DELETE", ["me", "library"], [("uris", uris.joined(separator: ","))])
    }

    // MARK: Playlists

    public func createPlaylist(_ details: SpotifyPlaylistDetails) async throws -> SpotifyItem {
        let body = PlaylistBody(name: details.name, description: details.about.isEmpty ? nil : details.about, public: details.isPublic)
        let data = try await send("POST", ["me", "playlists"], body: body)
        guard let item = try JSONDecoder().decode(SpotifyJSON.Object.self, from: data).item else { throw SpotifyError.notFound }
        return item
    }

    public func updatePlaylist(_ id: String, to new: SpotifyPlaylistDetails, from old: SpotifyPlaylistDetails) async throws {
        try await send("PUT", ["playlists", id], body: PlaylistBody(
            name: new.name == old.name ? nil : new.name, description: new.about == old.about ? nil : new.about,
            public: new.isPublic == old.isPublic ? nil : new.isPublic))
    }

    public func add(_ uris: [String], toPlaylist id: String) async throws {
        try await send("POST", ["playlists", id, "items"], body: ["uris": uris])
    }

    public func remove(_ uri: String, fromPlaylist id: String, snapshot: String?) async throws -> String? {
        try await changeItems("DELETE", id, RemoveBody(items: [.init(uri: uri)], snapshot_id: snapshot))
    }

    public func moveItem(from: Int, to: Int, inPlaylist id: String, snapshot: String?) async throws -> String? {
        // Spotify counts the place before the item is taken out.
        try await changeItems("PUT", id, MoveBody(range_start: from, insert_before: to > from ? to + 1 : to, snapshot_id: snapshot))
    }

    private func changeItems(_ method: String, _ id: String, _ body: some Encodable) async throws -> String? {
        let data = try await send(method, ["playlists", id, "items"], body: body)
        return try? JSONDecoder().decode(SpotifyJSON.Snapshot.self, from: data).snapshot_id
    }

    // MARK: Requests

    private struct PlayBody: Encodable {
        struct Offset: Encodable { let position: Int }
        var context_uri: String?
        var offset: Offset?
        var uris: [String]?

        init(_ request: SpotifyPlayRequest) {
            if let context = request.context {
                context_uri = context
                offset = request.index.map(Offset.init)
            } else if SpotifyURI(request.uri)?.kind.map({ $0 != .track && $0 != .episode }) ?? false {
                context_uri = request.uri
            } else {
                uris = [request.uri] + request.following
            }
        }
    }

    private struct PlaylistBody: Encodable {
        var name, description: String?
        var `public`: Bool?
    }

    private struct RemoveBody: Encodable {
        struct Item: Encodable { let uri: String }
        let items: [Item]
        let snapshot_id: String?
    }

    private struct MoveBody: Encodable {
        let range_start, insert_before: Int
        let snapshot_id: String?
    }

    private func get<Value: Decodable>(_ path: [String], _ query: [(String, String)] = []) async throws -> Value {
        try JSONDecoder().decode(Value.self, from: try await send("GET", path, query))
    }

    @discardableResult
    private func send(_ method: String, _ path: [String], _ query: [(String, String)] = []) async throws -> Data {
        try await connection.send(requests.request(method, path, query: query.map { URLQueryItem(name: $0.0, value: $0.1) }))
    }

    @discardableResult
    private func send(_ method: String, _ path: [String], body: some Encodable) async throws -> Data {
        var request = requests.request(method, path)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        request.httpBody = try encoder.encode(body)
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        return try await connection.send(request)
    }
}
