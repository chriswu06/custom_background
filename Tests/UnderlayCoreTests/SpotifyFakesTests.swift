import Foundation
import os
@testable import UnderlayCore

/// The Spotify app on this Mac, without one.
final class FakeSpotifyControl: SpotifyAppControl {
    struct State: Sendable {
        var status = SpotifyAppStatus.running
        var playback: SpotifyPlayback?
        var failure: SpotifyAppError?
        var commands: [SpotifyCommand] = []
        var reads = 0
        var launches = 0
        /// How many commands a Spotify that was just started doesn't hear yet. Nil: it has nothing to play.
        var deafFor: Int? = 0
    }
    private let state = OSAllocatedUnfairLock(initialState: State())
    private let clock: TestClock

    init(clock: TestClock, playback: SpotifyPlayback? = nil, status: SpotifyAppStatus = .running) {
        self.clock = clock
        edit { $0.playback = playback; $0.status = status }
    }

    var current: State { state.withLock { $0 } }
    func edit(_ change: @Sendable (inout State) -> Void) { state.withLock { change(&$0) } }

    func status() -> SpotifyAppStatus { current.status }

    func playback(known: SpotifyItem?) async throws -> SpotifyPlayback? {
        let state = state.withLock { $0.reads += 1; return $0 }
        if let failure = state.failure { throw failure }
        var playback = state.playback
        playback?.readAt = clock.now
        return playback
    }

    func perform(_ command: SpotifyCommand) async throws {
        try state.withLock {
            if let failure = $0.failure { throw failure }
            $0.commands.append(command)
            if $0.launches > 0, let deaf = $0.deafFor, $0.commands.count > deaf {
                $0.playback = SpotifyPlayback(item: .song("started"), isPlaying: true, position: 0, readAt: clock.now, volume: 50, device: nil)
            }
        }
    }

    func launch() async throws { edit { $0.launches += 1; $0.status = .running } }
}

/// The Web API, without one. Lists have as many items as `sizes` says, in pages of 50.
final class FakeSpotifyService: SpotifyService {
    struct State: Sendable {
        var playback: SpotifyPlayback?
        var failure: SpotifyError?
        /// Only for Recently Played, as for a sign-in from before it was asked for.
        var recentFailure: SpotifyError?
        /// Only for commands to the player; reading still works.
        var commandFailure: SpotifyError?
        var calls: [String] = []
        var saved: Set<String> = []
        var sizes: [SpotifyListSource: Int] = [:]
        /// Short lists by name.
        var lists: [SpotifyListSource: [SpotifyItem]] = [:]
    }
    private let state = OSAllocatedUnfairLock(initialState: State())

    var current: State { state.withLock { $0 } }
    var calls: [String] { current.calls }
    func edit(_ change: @Sendable (inout State) -> Void) { state.withLock { change(&$0) } }

    @discardableResult
    private func log(_ call: String) throws -> State {
        try state.withLock {
            $0.calls.append(call)
            if let failure = $0.failure { throw failure }
            return $0
        }
    }

    func profile() async throws -> SpotifyProfile { try log("profile"); return SpotifyProfile(id: "me", name: "Me") }
    func playback() async throws -> SpotifyPlayback? { try log("playback").playback }
    func perform(_ command: SpotifyCommand) async throws { if let failure = try log("\(command)").commandFailure { throw failure } }
    func devices() async throws -> [SpotifyDevice] {
        try log("devices")
        return [SpotifyDevice(id: "d1", name: "Mac", type: "Computer", isActive: true), SpotifyDevice(id: "d2", name: "Kitchen", type: "Speaker"),
                SpotifyDevice(id: nil, name: "TV", type: "TV", isRestricted: true)]
    }
    func transfer(to deviceID: String) async throws { try log("transfer \(deviceID)") }
    func queue() async throws -> [SpotifyItem] { try log("queue"); return [.song("q1"), .song("q2")] }
    func recentlyPlayed() async throws -> [SpotifyItem] {
        if let failure = try log("recent").recentFailure { throw failure }
        return [.song("now"), .song("r1"), .song("r2")]
    }
    func addToQueue(_ uri: String) async throws { try log("addToQueue \(uri)") }

    func page(_ source: SpotifyListSource, next: URL?) async throws -> SpotifyPage {
        let offset = next.flatMap { Int($0.lastPathComponent) } ?? 0
        let state = try log("page \(Self.name(source)) \(offset)")
        if let items = state.lists[source] { return SpotifyPage(items: items, positions: Array(items.indices)) }
        let size = state.sizes[source] ?? 0
        let places = Array(offset..<min(size, offset + 50))
        return SpotifyPage(items: places.map { .song("\($0)") }, positions: places,
                           next: offset + 50 < size ? URL(string: "https://api.spotify.com/\(offset + 50)") : nil, total: size)
    }

    private static func name(_ source: SpotifyListSource) -> String {
        if case .contents(let item) = source { item.uri } else { "\(source)" }
    }

    func search(_ text: String, kinds: [SpotifyKind], offset: Int) async throws -> [SpotifyKind: SpotifyPage] {
        try log("search \(text) \(kinds.count) \(offset)")
        return Dictionary(uniqueKeysWithValues: kinds.map { kind in
            (kind, SpotifyPage(items: (offset..<offset + 10).map {
                SpotifyItem(kind: kind, id: "\($0)", uri: "spotify:\(kind.rawValue):\(text)\($0)", name: "\(kind) \($0)")
            }, next: URL(string: "https://api.spotify.com/more")))
        })
    }

    func areSaved(_ uris: [String]) async throws -> [Bool] {
        let saved = try log("areSaved \(uris.count)").saved
        return uris.map(saved.contains)
    }
    func save(_ uris: [String]) async throws { try log("save \(uris.joined(separator: ","))"); edit { $0.saved.formUnion(uris) } }
    func remove(_ uris: [String]) async throws { try log("remove \(uris.joined(separator: ","))"); edit { $0.saved.subtract(uris) } }

    func createPlaylist(_ details: SpotifyPlaylistDetails) async throws -> SpotifyItem {
        try log("create \(details.name) \(details.isPublic)")
        return .ownPlaylist("new", name: details.name)
    }
    func updatePlaylist(_ id: String, to new: SpotifyPlaylistDetails, from old: SpotifyPlaylistDetails) async throws { try log("update \(id) \(old.name)>\(new.name)") }
    func add(_ uris: [String], toPlaylist id: String) async throws { try log("add \(uris.joined(separator: ",")) to \(id)") }
    func remove(_ uri: String, fromPlaylist id: String, snapshot: String?) async throws -> String? { try log("removeItem \(uri) \(snapshot ?? "-")"); return "s1" }
    func moveItem(from: Int, to: Int, inPlaylist id: String, snapshot: String?) async throws -> String? { try log("move \(from)>\(to) \(snapshot ?? "-")"); return "s2" }
}

extension SpotifyItem {
    static func ownPlaylist(_ id: String, name: String = "Mine", owner: String = "me") -> SpotifyItem {
        SpotifyItem(kind: .playlist, id: id, uri: "spotify:playlist:\(id)", name: name, ownerID: owner, ownerName: owner, isPublic: false, total: 3)
    }
}

extension SpotifySession {
    /// Signed in to `service` from the start, or signed out if nil.
    static func fake(_ service: FakeSpotifyService?) async -> SpotifySession {
        let defaults = freshSuite()
        defaults.set(String(repeating: "a", count: 32), forKey: "spotify.clientID")
        let session = SpotifySession(defaults: defaults) { _ in
            SpotifyAccount(service: service ?? FakeSpotifyService(), isSignedIn: { service != nil }, signIn: {}, signOut: {})
        }
        await session.start()
        return session
    }
}
