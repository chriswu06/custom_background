import Foundation
import Testing
@testable import UnderlayCore

@Suite struct SpotifyDemoTests {
    private let clock = TestClock()
    private var world: DemoSpotify { DemoSpotify(now: { [clock] in clock.now }) }

    @Test func playsOnByItself() async throws {
        let app = world.app
        let first = try #require(try await app.playback(known: nil))
        #expect(first.isPlaying && first.item?.kind == .track)
        clock.advance(first.item!.duration! - first.position + 1)
        let second = try #require(try await app.playback(known: nil))
        #expect(second.item?.uri != first.item?.uri && second.position < 2)
    }

    @Test func obeysTheControls() async throws {
        let world = world
        try await world.app.perform(.pause)
        try await world.app.perform(.seek(42))
        try await world.app.perform(.volume(7))
        try await world.app.perform(.play(.init(uri: "spotify:track:demo5")))
        let playback = try #require(try await world.app.playback(known: nil))
        #expect(playback.item?.uri == "spotify:track:demo5" && playback.isPlaying && playback.position == 0 && playback.volume == 7)
    }

    @Test func hasSomethingOnEveryScreen() async throws {
        let service = world.service
        let mine = try await service.profile().id
        for source in [SpotifyListSource.playlists, .likedSongs, .albums, .artists, .podcasts, .episodes] {
            let items = try await service.page(source, next: nil).items
            #expect(!items.isEmpty)
            for item in items.prefix(3) where !item.isPlayedAlone && (item.ownerID ?? mine) == mine {
                #expect(try await !service.page(.contents(item), next: nil).items.isEmpty)
            }
        }
        #expect(try await service.page(.likedSongs, next: nil).next != nil)
        #expect(try await service.search("a", kinds: [.track, .album], offset: 0).count == 2)
        #expect(try await service.queue().count > 3)
        #expect(try await service.devices().count > 1)
    }

    @Test func remembersChanges() async throws {
        let service = world.service
        let made = try await service.createPlaylist(.init(name: "Fresh"))
        try await service.add(["spotify:track:demo1", "spotify:track:demo2"], toPlaylist: made.id!)
        _ = try await service.moveItem(from: 0, to: 1, inPlaylist: made.id!, snapshot: nil)
        _ = try await service.remove("spotify:track:demo1", fromPlaylist: made.id!, snapshot: nil)
        #expect(try await service.page(.contents(made), next: nil).items.map(\.uri) == ["spotify:track:demo2"])
        try await service.remove([made.uri])
        #expect(try await !service.page(.playlists, next: nil).items.contains { $0.uri == made.uri })
    }

    @Test func madeUpLyricsHaveTimes() async throws {
        let client = LyricsClient(transport: DemoLyrics(), version: "1", sleep: { _ in })
        let songs = try await world.service.page(.contents(world.service.page(.albums, next: nil).items[0]), next: nil).items
        guard case .timed(let lyrics) = try await client.lyrics(for: songs[0]) else { Issue.record("no lyrics"); return }
        #expect(lyrics.lines.count > 10)
        #expect(lyrics.lines.last!.start < songs[0].duration!)
    }
}
