import Foundation
import os

/// Made-up music for the demo mode. Nothing in it exists, and nothing leaves the app.
public final class DemoSpotify: Sendable {
    fileprivate struct State: Sendable {
        var status = SpotifyAppStatus.running
        var playing = 0
        var order: [String] = []
        var isPlaying = true
        var position = 64.0
        var readAt: Date
        var volume = 45
        var isShuffling = false
        var repeats = SpotifyRepeat.off
        var device = "demo-mac"
        var added: [String] = []
        var library: [SpotifyListSource: [String]] = [:]
        var playlists: [String: [String]] = [:]
        var items: [String: SpotifyItem] = [:]
        var made = 0
    }

    fileprivate let state: OSAllocatedUnfairLock<State>
    fileprivate let now: @Sendable () -> Date

    public init(now: @escaping @Sendable () -> Date = Date.init) {
        self.now = now
        state = OSAllocatedUnfairLock(initialState: Self.start(at: now()))
    }

    public var app: DemoSpotifyApp { DemoSpotifyApp(world: self) }
    public var service: any SpotifyService { DemoSpotifyService(world: self) }

    // MARK: What there is

    private static let records: [(album: String, artist: String, year: String, songs: [String])] = [
        ("Harbor at Noon", "Velvet Tram", "2024", ["Salt on the Window", "Nine Small Boats", "Copper Weather", "Low Tide Letters", "The Ferryman's Radio", "Gull Street"]),
        ("Paper Orchard", "Nora Feldt Trio", "2021", ["Pear Tree Waltz", "Ink and Plums", "A Ladder for Two", "Quiet Machinery", "Windfall"]),
        ("Slow Satellites", "Moth & Meridian", "2026", ["Blinking Back", "Dust Choir", "Orbit, Please", "Antenna Song", "Goodnight, Relay Nine", "Half a Moon Over the Car Park"]),
        ("Kitchen Disco", "The Spoon Republic", "2019", ["Butter Side Up", "Colander Hat", "Who Moved the Moon", "Two Left Slippers", "Boil Over"]),
    ]
    private static let podcasts = [("Small Bridges", ["The One in the Garden", "Who Counts the Planks?", "A Very Long Footnote About Rope, Rust and the People Who Look After Both"]),
                                   ("Lamp Post Hour", ["Why Moths?", "The Town That Dimmed Its Lights"])]

    private static func start(at now: Date) -> State {
        var state = State(readAt: now)
        func put(_ item: SpotifyItem) -> String {
            state.items[item.uri] = item
            return item.uri
        }
        var songs: [String] = []
        for (number, record) in records.enumerated() {
            let cover = URL(string: "demo:artwork/\(number)")
            let uris = record.songs.map { name in
                let id = "demo\(songs.count)"
                songs.append("spotify:track:\(id)")
                return put(SpotifyItem(kind: .track, id: id, uri: "spotify:track:\(id)", name: name, artists: [record.artist], collection: record.album,
                                       duration: Double(150 + songs.count * 37 % 120), artwork: cover, isExplicit: songs.count % 9 == 4))
            }
            state.library[.albums, default: []].append(put(SpotifyItem(
                kind: .album, id: "demo\(number)", uri: "spotify:album:demo\(number)", name: record.album, artists: [record.artist], artwork: cover, released: record.year)))
            state.playlists["spotify:album:demo\(number)"] = uris
            state.library[.artists, default: []].append(put(SpotifyItem(
                kind: .artist, id: "demo\(number)", uri: "spotify:artist:demo\(number)", name: record.artist, artwork: cover)))
            state.playlists["spotify:artist:demo\(number)"] = ["spotify:album:demo\(number)"]
        }
        for (number, podcast) in podcasts.enumerated() {
            let cover = URL(string: "demo:artwork/\(number + 4)"), show = "spotify:show:demo\(number)"
            state.playlists[show] = podcast.1.enumerated().map { index, name in
                let id = "demo\(number)\(index)"
                return put(SpotifyItem(kind: .episode, id: id, uri: "spotify:episode:\(id)", name: name, collection: podcast.0,
                                       duration: Double(1500 + 700 * index), artwork: cover, released: "2026-1\(index)-04"))
            }
            state.library[.podcasts, default: []].append(put(SpotifyItem(kind: .show, id: "demo\(number)", uri: show, name: podcast.0, artwork: cover)))
        }
        state.library[.episodes] = ["spotify:episode:demo00", "spotify:episode:demo11"]
        // Enough for a second and third page.
        state.library[.likedSongs] = songs + (0..<110).map { number in
            var copy = state.items[songs[number % songs.count]]!
            (copy.id, copy.uri) = ("take\(number)", "spotify:track:take\(number)")
            copy.name += " (Take \(number / songs.count + 2))"
            return put(copy)
        }
        for (id, name, owner, about, count) in [("mine1", "Rainy Day Biscuits", "demo", "For when the kettle is on", 8), ("mine2", "Long Way Home", "demo", "", 12),
                                                ("theirs", "Songs for Lighthouses", "Ida", "Kept by Ida", 15)] {
            let uri = "spotify:playlist:\(id)"
            state.library[.playlists, default: []].append(put(SpotifyItem(
                kind: .playlist, id: id, uri: uri, name: name, artwork: URL(string: "demo:artwork/1"), ownerID: owner, ownerName: owner == "demo" ? "You" : owner,
                about: about, isPublic: id != "mine1", total: count)))
            state.playlists[uri] = (0..<count).map { songs[($0 * 5 + id.count) % songs.count] }
        }
        state.order = songs
        return state
    }
}

extension DemoSpotify.State {
    /// Lets the music play on until `now`.
    mutating func advance(to now: Date) {
        if isPlaying { position += max(0, now.timeIntervalSince(readAt)) }
        readAt = now
        while let duration = items[order[playing]]?.duration, position >= duration {
            position -= duration
            if repeats != .track { playing = (playing + 1) % order.count }
        }
    }

    mutating func perform(_ command: SpotifyCommand) {
        switch command {
        case .resume: isPlaying = true
        case .pause: isPlaying = false
        case .next: (playing, position) = ((playing + 1) % order.count, 0)
        case .previous:
            if position < 3 { playing = (playing + order.count - 1) % order.count }
            position = 0
        case .seek(let seconds): position = seconds
        case .volume(let percent): volume = percent
        case .shuffle(let isOn): isShuffling = isOn
        case .repeats(let mode): repeats = mode
        case .play(let request):
            let songs = playlists[request.context ?? request.uri] ?? [request.uri] + request.following
            let songsOnly = songs.flatMap { playlists[$0] ?? [$0] }.filter { items[$0] != nil }
            guard !songsOnly.isEmpty else { return }
            order = songsOnly
            playing = request.index ?? songsOnly.firstIndex(of: request.uri) ?? 0
            (position, isPlaying) = (0, true)
        }
    }

    var playback: SpotifyPlayback {
        SpotifyPlayback(item: items[order[playing]], isPlaying: isPlaying, position: position, readAt: readAt, volume: volume,
                        isShuffling: isShuffling, repeats: repeats)
    }
}

public struct DemoSpotifyApp: SpotifyAppControl {
    fileprivate let world: DemoSpotify

    public func status() -> SpotifyAppStatus { world.state.withLock { $0.status } }
    public func setStatus(_ status: SpotifyAppStatus) { world.state.withLock { $0.status = status } }

    public func launch() async throws { setStatus(.running) }

    public func playback(known: SpotifyItem?) async throws -> SpotifyPlayback? {
        let now = world.now()
        return world.state.withLock {
            $0.advance(to: now)
            return $0.device == "demo-mac" ? $0.playback : nil
        }
    }

    public func perform(_ command: SpotifyCommand) async throws {
        let now = world.now()
        world.state.withLock {
            $0.advance(to: now)
            $0.perform(command)
        }
    }
}

private struct DemoSpotifyService: SpotifyService {
    let world: DemoSpotify
    private static let pageSize = 50
    private static let devices = [("demo-mac", "This Mac", "Computer"), ("demo-kitchen", "Kitchen Speaker", "Speaker"), ("demo-phone", "Phone", "Smartphone")]

    /// Long enough to see that something is loading.
    private func wait() async throws { try await Task.sleep(for: .milliseconds(250)) }

    func profile() async throws -> SpotifyProfile { SpotifyProfile(id: "demo", name: "You") }

    func playback() async throws -> SpotifyPlayback? {
        let now = world.now()
        return world.state.withLock { state in
            state.advance(to: now)
            var playback = state.playback
            playback.device = Self.devices.first { $0.0 == state.device }?.1
            return playback
        }
    }

    func perform(_ command: SpotifyCommand) async throws { try await world.app.perform(command) }

    func devices() async throws -> [SpotifyDevice] {
        try await wait()
        let active = world.state.withLock { $0.device }
        return Self.devices.map { SpotifyDevice(id: $0.0, name: $0.1, type: $0.2, isActive: $0.0 == active) }
            + [SpotifyDevice(id: nil, name: "Living Room TV", type: "TV", isRestricted: true)]
    }

    func transfer(to deviceID: String) async throws { world.state.withLock { $0.device = deviceID } }

    func recentlyPlayed() async throws -> [SpotifyItem] {
        try await wait()
        return world.state.withLock { state in
            let before = state.order.prefix(state.playing).reversed() + state.order.dropFirst(state.playing + 1).reversed()
            return before.prefix(8).compactMap { state.items[$0] }
        }
    }

    func queue() async throws -> [SpotifyItem] {
        try await wait()
        return world.state.withLock { state in
            let rest = state.order.dropFirst(state.playing + 1) + state.order.prefix(state.playing)
            return (state.added + rest).prefix(20).compactMap { state.items[$0] }
        }
    }

    func addToQueue(_ uri: String) async throws { world.state.withLock { $0.added.append(uri) } }

    func page(_ source: SpotifyListSource, next: URL?) async throws -> SpotifyPage {
        try await wait()
        let offset = next.flatMap { Int($0.lastPathComponent) } ?? 0
        return try world.state.withLock { state in
            var uris = state.library[source] ?? []
            if case .contents(let item) = source {
                // As with Spotify, which shows only the user's own playlists to other apps.
                if item.kind == .playlist, item.ownerID != "demo" { throw SpotifyError.notFound }
                uris = state.playlists[item.uri] ?? []
            }
            let places = Array(uris.indices.dropFirst(offset).prefix(Self.pageSize))
            return SpotifyPage(items: places.compactMap { state.items[uris[$0]] }, positions: places,
                               next: offset + Self.pageSize < uris.count ? URL(string: "demo:/\(offset + Self.pageSize)") : nil, total: uris.count)
        }
    }

    func search(_ text: String, kinds: [SpotifyKind], offset: Int) async throws -> [SpotifyKind: SpotifyPage] {
        try await wait()
        return world.state.withLock { state in
            let found = state.items.values.sorted { $0.uri < $1.uri }.filter {
                ([$0.name, $0.collection ?? ""] + $0.artists).contains { $0.localizedCaseInsensitiveContains(text) }
            }
            return Dictionary(uniqueKeysWithValues: kinds.map { kind in
                let all = found.filter { $0.kind == kind }
                return (kind, SpotifyPage(items: Array(all.dropFirst(offset).prefix(10)), next: offset + 10 < all.count ? URL(string: "demo:/more") : nil))
            })
        }
    }

    func areSaved(_ uris: [String]) async throws -> [Bool] {
        world.state.withLock { state in
            let saved = Set(state.library.values.joined())
            return uris.map(saved.contains)
        }
    }

    func save(_ uris: [String]) async throws {
        world.state.withLock { state in
            for uri in uris { if let kind = SpotifyURI(uri)?.kind { state.library[.library(for: kind), default: []].insert(uri, at: 0) } }
        }
    }

    func remove(_ uris: [String]) async throws {
        world.state.withLock { state in
            for uri in uris { if let kind = SpotifyURI(uri)?.kind { state.library[.library(for: kind)]?.removeAll { $0 == uri } } }
        }
    }

    func createPlaylist(_ details: SpotifyPlaylistDetails) async throws -> SpotifyItem {
        try await wait()
        return world.state.withLock { state in
            state.made += 1
            let id = "made\(state.made)", uri = "spotify:playlist:\(id)"
            let item = SpotifyItem(kind: .playlist, id: id, uri: uri, name: details.name, ownerID: "demo", ownerName: "You", about: details.about,
                                   isPublic: details.isPublic, total: 0)
            state.items[uri] = item
            state.playlists[uri] = []
            state.library[.playlists]?.insert(uri, at: 0)
            return item
        }
    }

    func updatePlaylist(_ id: String, to new: SpotifyPlaylistDetails, from old: SpotifyPlaylistDetails) async throws {
        world.state.withLock { state in
            let uri = "spotify:playlist:\(id)"
            state.items[uri]?.name = new.name
            state.items[uri]?.about = new.about
            state.items[uri]?.isPublic = new.isPublic
        }
    }

    func add(_ uris: [String], toPlaylist id: String) async throws { world.state.withLock { $0.playlists["spotify:playlist:\(id)"]? += uris } }

    func remove(_ uri: String, fromPlaylist id: String, snapshot: String?) async throws -> String? {
        world.state.withLock { $0.playlists["spotify:playlist:\(id)"]?.removeAll { $0 == uri } }
        return nil
    }

    func moveItem(from: Int, to: Int, inPlaylist id: String, snapshot: String?) async throws -> String? {
        world.state.withLock { state in
            guard var uris = state.playlists["spotify:playlist:\(id)"], uris.indices.contains(from), uris.indices.contains(to) else { return }
            uris.insert(uris.remove(at: from), at: to)
            state.playlists["spotify:playlist:\(id)"] = uris
        }
        return nil
    }
}

/// Stands in for LRCLIB. The lines were written for this.
public struct DemoLyrics: HTTPTransport {
    private static let lines = [
        "The kettle hums a minor third", "And I forgot the second word", "There's a map inside my coat", "Folded like a paper boat", "",
        "Oh, carry on, small light", "The stairs are counting us tonight", "Oh, carry on, small light", "We'll paint the harbor out of sight", "",
        "Your umbrella knows my name", "It waits politely in the rain", "The moon has lost its other shoe", "I think it might have gone to you", "",
        "Oh, carry on, small light", "The stairs are counting us tonight", "Oh, carry on, small light", "And leave the window half alight", "",
        "Half alight", "Half alight",
    ]

    public init() {}

    public func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let query = URLComponents(url: request.url!, resolvingAgainstBaseURL: false)?.queryItems ?? []
        let title = query.first { $0.name == "track_name" }?.value ?? ""
        var answer: [String: Any] = ["trackName": title, "artistName": query.first { $0.name == "artist_name" }?.value ?? ""]
        var status = 200
        // One song for each thing the screen can say.
        switch title {
        case "Pear Tree Waltz": answer["instrumental"] = true
        case "Ink and Plums": (answer, status) = (["name": "TrackNotFound"], 404)
        case "A Ladder for Two": answer["plainLyrics"] = Self.lines.joined(separator: "\n")
        case "Quiet Machinery": throw URLError(.cannotConnectToHost)
        default:
            answer["syncedLyrics"] = Self.lines.enumerated().map { index, line in
                let time = 8 + index * 6
                return "[0\(time / 60):\(time % 60 < 10 ? "0" : "")\(time % 60).00] \(line)"
            }.joined(separator: "\n")
        }
        if request.url?.path.hasSuffix("search") == true { (answer, status) = ([:], 404) }
        return (try JSONSerialization.data(withJSONObject: answer),
                HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!)
    }
}

extension SpotifyAccount {
    /// Signs in and out without Spotify.
    public static func demo(_ world: DemoSpotify) -> SpotifyAccount {
        SpotifyAccount(service: world.service, isSignedIn: { true }, signIn: { try await Task.sleep(for: .seconds(1)) }, signOut: {})
    }
}
