import Foundation

public enum SpotifyKind: String, CaseIterable, Codable, Sendable {
    case track, artist, album, playlist, show, episode
}

/// An address such as `spotify:track:4iV5W9uYEdYUVa79Axb7Rh`.
public struct SpotifyURI: Equatable, Sendable {
    /// Nil for what the API has no kind for, such as a file on the user's disk or an advertisement.
    public let kind: SpotifyKind?
    public let id: String

    public init?(_ text: String) {
        let parts = text.split(separator: ":", maxSplits: 2, omittingEmptySubsequences: false)
        guard parts.count == 3, parts[0] == "spotify", !parts[2].isEmpty else { return nil }
        kind = SpotifyKind(rawValue: String(parts[1]))
        id = String(parts[2])
    }
}

/// A song, an episode, or something that holds them.
public struct SpotifyItem: Hashable, Sendable {
    public var kind: SpotifyKind
    /// Nil for a file on the user's disk.
    public var id: String?
    public var uri: String
    public var name: String
    public var artists: [String]
    /// The album of a song, or the podcast of an episode.
    public var collection: String?
    /// In seconds.
    public var duration: Double?
    public var artwork: URL?
    public var isExplicit: Bool
    public var isPlayable: Bool
    /// When an album or episode came out, as Spotify writes it: `2026`, `2026-11` or `2026-11-30`.
    public var released: String?

    // Playlists only.
    public var ownerID: String?
    public var ownerName: String?
    public var about: String?
    public var isPublic: Bool?
    /// How many songs it has.
    public var total: Int?

    public init(kind: SpotifyKind, id: String?, uri: String, name: String, artists: [String] = [], collection: String? = nil,
                duration: Double? = nil, artwork: URL? = nil, isExplicit: Bool = false, isPlayable: Bool = true,
                released: String? = nil, ownerID: String? = nil, ownerName: String? = nil, about: String? = nil,
                isPublic: Bool? = nil, total: Int? = nil) {
        self.kind = kind
        self.id = id
        self.uri = uri
        self.name = name
        self.artists = artists
        self.collection = collection
        self.duration = duration
        self.artwork = artwork
        self.isExplicit = isExplicit
        self.isPlayable = isPlayable
        self.released = released
        self.ownerID = ownerID
        self.ownerName = ownerName
        self.about = about
        self.isPublic = isPublic
        self.total = total
    }

    /// Whether it plays by itself rather than opening to a list.
    public var isPlayedAlone: Bool { kind == .track || kind == .episode }

    /// The line below its name.
    public var subtitle: String {
        switch kind {
        case .track: artists.joined(separator: ", ")
        case .album: [artists.joined(separator: ", "), released.map { String($0.prefix(4)) } ?? ""]
            .filter { !$0.isEmpty }.joined(separator: " · ")
        case .episode: [collection ?? "", released ?? ""].filter { !$0.isEmpty }.joined(separator: " · ")
        case .playlist: [ownerName ?? "", total.map { $0 == 1 ? "1 song" : "\($0) songs" } ?? ""]
            .filter { !$0.isEmpty }.joined(separator: " · ")
        case .artist, .show: ""
        }
    }
}

public enum SpotifyRepeat: String, Sendable {
    case off, context, track
}

/// What Spotify doesn't allow right now, for example without Premium or during an advertisement.
public struct SpotifyLimits: OptionSet, Sendable {
    public let rawValue: Int
    public init(rawValue: Int) { self.rawValue = rawValue }

    public static let seek = SpotifyLimits(rawValue: 1)
    public static let next = SpotifyLimits(rawValue: 2)
    public static let previous = SpotifyLimits(rawValue: 4)
    public static let shuffle = SpotifyLimits(rawValue: 8)
    public static let `repeat` = SpotifyLimits(rawValue: 16)
    public static let volume = SpotifyLimits(rawValue: 32)
    public static let playPause = SpotifyLimits(rawValue: 64)
}

/// What is playing, as it was when it was read.
public struct SpotifyPlayback: Equatable, Sendable {
    public var item: SpotifyItem?
    public var isPlaying: Bool
    /// Seconds into the song at `readAt`.
    public var position: Double
    public var readAt: Date
    /// From 0 to 100; nil if the device has none to set.
    public var volume: Int?
    public var isShuffling: Bool
    public var repeats: SpotifyRepeat
    public var limits: SpotifyLimits
    /// The device's name; nil for the Spotify app on this Mac.
    public var device: String?

    public init(item: SpotifyItem?, isPlaying: Bool, position: Double, readAt: Date, volume: Int? = nil, isShuffling: Bool = false,
                repeats: SpotifyRepeat = .off, limits: SpotifyLimits = [], device: String? = nil) {
        self.item = item
        self.isPlaying = isPlaying
        self.position = position
        self.readAt = readAt
        self.volume = volume
        self.isShuffling = isShuffling
        self.repeats = repeats
        self.limits = limits
        self.device = device
    }

    /// Counted on from the last reading, so that Spotify isn't asked every second.
    public func position(at date: Date) -> Double {
        let now = isPlaying ? position + max(0, date.timeIntervalSince(readAt)) : position
        return min(max(0, now), item?.duration ?? .infinity)
    }
}

public struct SpotifyDevice: Equatable, Identifiable, Sendable {
    /// Nil for a device that can't be chosen.
    public var id: String?
    public var name: String
    public var type: String
    public var isActive: Bool
    /// It takes no commands from other apps.
    public var isRestricted: Bool

    public init(id: String?, name: String, type: String, isActive: Bool = false, isRestricted: Bool = false) {
        self.id = id
        self.name = name
        self.type = type
        self.isActive = isActive
        self.isRestricted = isRestricted
    }
}

/// What to start playing.
public struct SpotifyPlayRequest: Equatable, Sendable {
    /// The song, or the album, artist or playlist to play as a whole.
    public var uri: String
    /// The album or playlist the song is played from, and its place in it.
    public var context: String?
    public var index: Int?
    /// The songs after it, for a list that Spotify has no address for.
    public var following: [String]

    public init(uri: String, context: String? = nil, index: Int? = nil, following: [String] = []) {
        self.uri = uri
        self.context = context
        self.index = index
        self.following = following
    }
}

public enum SpotifyCommand: Equatable, Sendable {
    case resume, pause, next, previous
    /// In seconds.
    case seek(Double)
    case volume(Int)
    case shuffle(Bool)
    case repeats(SpotifyRepeat)
    case play(SpotifyPlayRequest)
}

public struct SpotifyPlaylistDetails: Equatable, Sendable {
    public var name: String
    public var about: String
    public var isPublic: Bool

    public init(name: String = "", about: String = "", isPublic: Bool = false) {
        self.name = name
        self.about = about
        self.isPublic = isPublic
    }
}

/// As on a player: `1:05`, or `1:02:05` from an hour on.
public func spotifyTime(_ seconds: Double) -> String {
    let total = Int(max(0, seconds.isFinite ? seconds : 0))
    let (hours, minutes, rest) = (total / 3600, total / 60 % 60, total % 60)
    let padded = rest < 10 ? "0\(rest)" : "\(rest)"
    guard hours > 0 else { return "\(minutes):\(padded)" }
    return "\(hours):\(minutes < 10 ? "0" : "")\(minutes):\(padded)"
}
