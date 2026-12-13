import Foundation
import Testing
@testable import UnderlayCore

@Suite struct SpotifyModelsTests {
    @Test func positionRunsOnWhilePlaying() {
        let start = Date(timeIntervalSince1970: 1000)
        var playback = SpotifyPlayback(item: .song("a", seconds: 200), isPlaying: true, position: 10, readAt: start)
        #expect(playback.position(at: start + 5) == 15)
        #expect(playback.position(at: start - 5) == 10) // the clock was set back
        #expect(playback.position(at: start + 900) == 200)
        playback.isPlaying = false
        #expect(playback.position(at: start + 5) == 10)
    }

    @Test func readsURIs() {
        #expect(SpotifyURI("spotify:track:4iV5")?.kind == .track)
        #expect(SpotifyURI("spotify:track:4iV5")?.id == "4iV5")
        #expect(SpotifyURI("spotify:episode:e1")?.kind == .episode)
        #expect(SpotifyURI("spotify:local:a:b:c:12")?.kind == nil)
        #expect(SpotifyURI("https://example.com") == nil)
        #expect(SpotifyURI("spotify:") == nil)
    }

    @Test func formatsTimes() {
        #expect(spotifyTime(0) == "0:00")
        #expect(spotifyTime(65.9) == "1:05")
        #expect(spotifyTime(3725) == "1:02:05")
        #expect(spotifyTime(-4) == "0:00")
    }

    @Test func subtitlesNameWhatMattersForEachKind() {
        #expect(SpotifyItem.song("a", artists: ["X", "Y"], album: "Z").subtitle == "X, Y")
        let playlist = SpotifyItem(kind: .playlist, id: "p", uri: "spotify:playlist:p", name: "P", ownerID: "me", ownerName: "Me", total: 1)
        #expect(playlist.subtitle == "Me · 1 song")
        #expect(SpotifyItem(kind: .playlist, id: "p", uri: "spotify:playlist:p", name: "P", ownerName: "Me", total: 12).subtitle == "Me · 12 songs")
        #expect(SpotifyItem(kind: .artist, id: "r", uri: "spotify:artist:r", name: "R").subtitle == "")
    }
}
