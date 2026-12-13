import Foundation

public enum SpotifyScreen: Hashable, Sendable {
    case menu, nowPlaying, lyrics, search, playlists, likedSongs, albums, artists, podcasts, episodes, queue, devices
    /// The songs, albums or episodes of something.
    case contents(SpotifyItem)
    /// Chooses the playlist that gets this song.
    case addToPlaylist(SpotifyItem)
    /// Nil for a new playlist, which then gets `adding`.
    case editPlaylist(SpotifyItem?, adding: SpotifyItem?)
    /// Asks before a playlist leaves the library.
    case confirmRemoval(SpotifyItem)

    public var title: String {
        switch self {
        case .menu: "Menu"
        case .nowPlaying: "Now Playing"
        case .lyrics: "Lyrics"
        case .search: "Search"
        case .playlists: "Playlists"
        case .likedSongs: "Liked Songs"
        case .albums: "Albums"
        case .artists: "Artists"
        case .podcasts: "Podcasts"
        case .episodes: "Saved Episodes"
        case .queue: "Queue"
        case .devices: "Devices"
        case .contents(let item): item.name
        case .addToPlaylist: "Add to Playlist"
        case .editPlaylist(nil, _): "New Playlist"
        case .editPlaylist: "Edit Playlist"
        case .confirmRemoval: "Remove Playlist"
        }
    }

    /// What works with only the Spotify app on this Mac.
    public var needsSignIn: Bool {
        switch self {
        case .menu, .nowPlaying, .lyrics: false
        default: true
        }
    }

    var source: SpotifyListSource? {
        switch self {
        case .playlists, .addToPlaylist: .playlists
        case .likedSongs: .likedSongs
        case .albums: .albums
        case .artists: .artists
        case .podcasts: .podcasts
        case .episodes: .episodes
        case .contents(let item): .contents(item)
        default: nil
        }
    }

    /// What opens the same thing in the Spotify app.
    public func address(searching text: String = "") -> String {
        switch self {
        case .contents(let item), .confirmRemoval(let item), .editPlaylist(let item?, _): item.uri
        case .likedSongs: "spotify:collection:tracks"
        case .albums: "spotify:collection:albums"
        case .artists: "spotify:collection:artists"
        case .podcasts, .episodes: "spotify:collection:podcasts"
        case .playlists, .addToPlaylist, .editPlaylist: "spotify:collection:playlists"
        case .search where !text.isEmpty: "spotify:search:\(text.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? "")"
        default: "spotify:"
        }
    }
}

/// One line that can be selected with the wheel.
public enum SpotifyRow: Identifiable, Equatable, Sendable {
    case screen(SpotifyScreen)
    case item(SpotifyList.Entry)
    case device(SpotifyDevice)
    case newPlaylist
    case addSongToQueue
    /// For a playlist whose songs other apps can't see.
    case playAll(SpotifyItem)
    case confirm, cancel

    public var id: String {
        switch self {
        case .screen(let screen): "screen \(screen.title)"
        case .item(let entry): "item \(entry.id)"
        case .device(let device): "device \(device.id ?? device.name)"
        default: "\(self)"
        }
    }

    public var title: String {
        switch self {
        case .screen(let screen): screen.title
        case .item(let entry): entry.item.name
        case .device(let device): device.name
        case .newPlaylist: "New Playlist…"
        case .addSongToQueue: "Add a Song…"
        case .playAll: "Play"
        case .confirm: "Remove"
        case .cancel: "Cancel"
        }
    }
}

/// What can be done with an item besides opening or playing it.
public enum SpotifyItemAction: Hashable, Sendable {
    case play, addToQueue, addToPlaylist, save, unsave, editDetails, move, removeFromPlaylist, openInSpotify

    public func title(for item: SpotifyItem) -> String {
        switch self {
        case .play: "Play"
        case .addToQueue: "Add to Queue"
        case .addToPlaylist: "Add to Playlist…"
        case .save: switch item.kind {
            case .track: "Add to Liked Songs"
            case .episode: "Save Episode"
            case .artist, .show: "Follow"
            case .album, .playlist: "Add to Library"
            }
        case .unsave: switch item.kind {
            case .track: "Remove from Liked Songs"
            case .episode: "Remove from Saved Episodes"
            case .artist, .show: "Unfollow"
            case .album: "Remove from Library"
            case .playlist: "Remove from Library…"
            }
        case .editDetails: "Edit Details…"
        case .move: "Move"
        case .removeFromPlaylist: "Remove from This Playlist"
        case .openInSpotify: "Open Spotify"
        }
    }
}
