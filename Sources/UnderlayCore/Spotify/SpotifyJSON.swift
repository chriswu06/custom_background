import Foundation

/// The Web API's answers. Everything is optional: Spotify leaves fields out, and a single odd item must not
/// hide the rest of a list.
enum SpotifyJSON {
    struct Named: Decodable { let name: String? }

    struct Image: Decodable {
        let url: URL?
        let width: Int?
    }

    struct Collection: Decodable {
        let name: String?
        let images: [Image]?
    }

    struct Owner: Decodable {
        let id: String?
        let display_name: String?
    }

    struct Total: Decodable { let total: Int? }

    /// A track, artist, album, playlist, show or episode.
    struct Object: Decodable {
        let type, id, uri, name, description, release_date: String?
        let artists: [Named]?
        let album, show: Collection?
        let images: [Image]?
        let duration_ms: Double?
        let explicit, is_playable: Bool?
        let owner: Owner?
        let `public`: Bool?
        let items, tracks: Total?

        var item: SpotifyItem? {
            guard let type, let kind = SpotifyKind(rawValue: type), let uri else { return nil }
            let isPlaylist = kind == .playlist
            return SpotifyItem(
                kind: kind, id: id, uri: uri, name: name ?? "", artists: (artists ?? []).compactMap(\.name),
                collection: album?.name ?? show?.name, duration: duration_ms.map { $0 / 1000 },
                artwork: Self.largest(images ?? album?.images ?? show?.images ?? []),
                isExplicit: explicit ?? false, isPlayable: is_playable ?? true, released: release_date,
                ownerID: owner?.id, ownerName: owner?.display_name ?? owner?.id,
                about: isPlaylist ? description.map(Self.plain) : nil, isPublic: isPlaylist ? `public` : nil,
                total: isPlaylist ? items?.total ?? tracks?.total : nil)
        }

        /// They come largest first, and some have no width.
        private static func largest(_ images: [Image]) -> URL? {
            (images.max { ($0.width ?? 0) < ($1.width ?? 0) } ?? images.first)?.url
        }

        /// Descriptions come escaped for web pages.
        private static func plain(_ text: String) -> String {
            [("&lt;", "<"), ("&gt;", ">"), ("&quot;", "\""), ("&#x27;", "'"), ("&#39;", "'"), ("&#x2F;", "/"), ("&amp;", "&")]
                .reduce(text) { $0.replacingOccurrences(of: $1.0, with: $1.1) }
        }
    }

    /// An object as it is, or inside what says when it was added.
    struct Entry: Decodable {
        let item: SpotifyItem?

        private enum Keys: String, CodingKey, CaseIterable { case type, item, track, album, show, episode }

        init(from decoder: any Decoder) throws {
            let container = try decoder.container(keyedBy: Keys.self)
            if container.contains(.type) {
                item = try Object(from: decoder).item
            } else {
                // `track` is the older name of `item`; Spotify sends both.
                item = Keys.allCases.dropFirst().lazy.compactMap { try? container.decode(Object.self, forKey: $0) }.first?.item
            }
        }
    }

    /// An element that may be null or odd.
    struct Lossy<Value: Decodable>: Decodable {
        let value: Value?
        init(from decoder: any Decoder) { value = try? Value(from: decoder) }
    }

    struct Page: Decodable {
        let items: [Lossy<Entry>]?
        let next: URL?
        let offset, total: Int?

        func page(filling parent: SpotifyItem? = nil) -> SpotifyPage {
            var page = SpotifyPage(next: next, total: total)
            for (place, entry) in (items ?? []).enumerated() {
                guard var item = entry.value?.item else { continue }
                if let parent, parent.kind == .album || parent.kind == .show {
                    // These lists leave out what all their items have in common.
                    item.collection = item.collection ?? parent.name
                    item.artwork = item.artwork ?? parent.artwork
                }
                page.items.append(item)
                page.positions.append((offset ?? 0) + place)
            }
            return page
        }
    }

    struct Following: Decodable { let artists: Page }

    struct Search: Decodable {
        let tracks, artists, albums, playlists, shows, episodes: Page?

        subscript(kind: SpotifyKind) -> Page? {
            switch kind {
            case .track: tracks
            case .artist: artists
            case .album: albums
            case .playlist: playlists
            case .show: shows
            case .episode: episodes
            }
        }
    }

    struct Queue: Decodable { let queue: [Lossy<Entry>]? }
    /// Each played item has a `track` and when it was played.
    struct Recent: Decodable { let items: [Lossy<Entry>]? }

    struct Device: Decodable {
        let id, name, type: String?
        let is_active, is_restricted, supports_volume: Bool?
        let volume_percent: Int?

        var device: SpotifyDevice {
            SpotifyDevice(id: id, name: name ?? "Unnamed device", type: type ?? "", isActive: is_active ?? false,
                          isRestricted: is_restricted ?? false)
        }
    }

    struct Devices: Decodable { let devices: [Device] }

    struct Player: Decodable {
        struct Disallows: Decodable {
            let pausing, resuming, seeking, skipping_next, skipping_prev: Bool?
            let toggling_repeat_context, toggling_repeat_track, toggling_shuffle: Bool?
        }
        struct Actions: Decodable { let disallows: Disallows? }

        let device: Device?
        let repeat_state: String?
        let shuffle_state, is_playing: Bool?
        let progress_ms: Double?
        let item: Lossy<Entry>?
        let actions: Actions?

        func playback(now: Date) -> SpotifyPlayback {
            let isPlaying = is_playing ?? false
            let volume = device?.supports_volume == false ? nil : device?.volume_percent
            return SpotifyPlayback(
                item: item?.value?.item, isPlaying: isPlaying, position: (progress_ms ?? 0) / 1000, readAt: now, volume: volume,
                isShuffling: shuffle_state ?? false, repeats: repeat_state.flatMap(SpotifyRepeat.init) ?? .off,
                limits: limits(isPlaying: isPlaying, hasVolume: volume != nil), device: device?.name)
        }

        private func limits(isPlaying: Bool, hasVolume: Bool) -> SpotifyLimits {
            if device?.is_restricted == true { return [.playPause, .next, .previous, .seek, .shuffle, .repeat, .volume] }
            var limits: SpotifyLimits = hasVolume ? [] : .volume
            guard let no = actions?.disallows else { return limits }
            // Resuming is also "not allowed" simply because the music plays already.
            if (isPlaying ? no.pausing : no.resuming) == true { limits.insert(.playPause) }
            if no.seeking == true { limits.insert(.seek) }
            if no.skipping_next == true { limits.insert(.next) }
            if no.skipping_prev == true { limits.insert(.previous) }
            if no.toggling_shuffle == true { limits.insert(.shuffle) }
            if no.toggling_repeat_context == true, no.toggling_repeat_track == true { limits.insert(.repeat) }
            return limits
        }
    }

    struct Snapshot: Decodable { let snapshot_id: String? }
}
