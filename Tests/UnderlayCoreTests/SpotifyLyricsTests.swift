import Foundation
import Testing
@testable import UnderlayCore

private let none: SpotifyTransport.Answer = (404, [:], #"{"message":"Failed to find specified track","name":"TrackNotFound","statusCode":404}"#)


private func record(title: String = "Song a", artist: String = "Ann", duration: Double = 233, synced: String? = nil, plain: String? = nil,
                    instrumental: Bool = false) -> String {
    func json(_ text: String?) -> String { text.map { "\"\($0)\"" } ?? "null" }
    return #"{"trackName":"\#(title)","artistName":"\#(artist)","duration":\#(duration),"instrumental":\#(instrumental),"plainLyrics":\#(json(plain)),"syncedLyrics":\#(json(synced))}"#
}

@MainActor @Suite struct SpotifyLyricsTests {
    private let clock = TestClock()
    private let song = SpotifyItem.song("a", seconds: 233.4, artists: ["Ann", "Bo"], album: "Disc & Co")

    private func store(_ transport: SpotifyTransport) -> LyricsStore {
        let clock = clock
        return LyricsStore(client: LyricsClient(transport: transport, version: "1.2", now: { clock.now }, sleep: { _ in try Task.checkCancellation() }),
                           now: { clock.now })
    }

    @Test func asksWithTheSongAndNothingElse() async throws {
        let transport = SpotifyTransport([(200, [:], record(synced: "[00:01.00] la", plain: "la"))])
        let store = store(transport)
        store.show(song)
        #expect(store.state == .loading)
        await eventually { store.state != .loading }
        #expect(store.state == .timed(TimedLyrics(lrc: "[00:01.00] la")!))
        let request = transport.requests[0]
        #expect(queryDict(request) == ["track_name": "Song a", "artist_name": "Ann, Bo", "album_name": "Disc & Co", "duration": "233"])
        #expect(request.url!.absoluteString.hasPrefix("https://lrclib.net/api/get?"))
        #expect(request.value(forHTTPHeaderField: "User-Agent") == "Underlay/1.2")
        #expect(request.allHTTPHeaderFields?.count == 1)
    }

    @Test func remembersWhatItFound() async {
        let transport = SpotifyTransport([(200, [:], record(plain: "one\\ntwo"))])
        let store = store(transport)
        store.show(song)
        await eventually { store.state == .plain(["one", "two"]) }
        store.show(nil)
        #expect(store.state == .idle)
        store.show(song)
        #expect(store.state == .plain(["one", "two"]))
        #expect(transport.requests.count == 1)
    }

    @Test func triesWithoutTheAlbumThenSearchesOnce() async {
        let transport = SpotifyTransport { request, count in
            count < 3 ? none : (200, [:], "[" + [
                record(title: "Song a (Live)", synced: "[00:01.00] wrong title"),
                record(artist: "Somebody", synced: "[00:01.00] wrong artist"),
                record(duration: 240, synced: "[00:01.00] wrong length"),
                record(title: "SONG Á", artist: "ann", duration: 235, plain: "only plain"),
                record(title: "song a", artist: "Ann, Bo", duration: 232, synced: "[00:01.00] right"),
            ].joined(separator: ",") + "]")
        }
        let store = store(transport)
        store.show(song)
        await eventually { store.state != .loading }
        #expect(store.state == .timed(TimedLyrics(lrc: "[00:01.00] right")!))
        #expect(transport.requests.map { $0.url!.path } == ["/api/get", "/api/get", "/api/search"])
        #expect(queryDict(transport.requests[1])["album_name"] == nil)
        #expect(queryDict(transport.requests[2]) == ["track_name": "Song a", "artist_name": "Ann"])
    }

    @Test func nothingFoundIsNotAnError() async {
        let transport = SpotifyTransport { _, count in count < 3 ? none : (200, [:], "[]") }
        let store = store(transport)
        store.show(song)
        await eventually { store.state == .notFound }
        store.show(nil)
        store.show(song)
        #expect(store.state == .notFound)
        #expect(transport.requests.count == 3)
    }

    @Test func instrumentalAndEmptyRecords() async {
        let first = store(SpotifyTransport([(200, [:], record(instrumental: true))]))
        first.show(song)
        await eventually { first.state == .instrumental }
        let second = store(SpotifyTransport([(200, [:], record(synced: "", plain: " "))]))
        second.show(song)
        await eventually { second.state == .notFound }
    }

    @Test func aFailedConnectionCanBeTriedAgain() async {
        let transport = SpotifyTransport { _, count in
            if count == 1 { throw URLError(.notConnectedToInternet) }
            return (200, [:], record(plain: "la"))
        }
        let store = store(transport)
        store.show(song)
        await eventually { if case .failed = store.state { true } else { false } }
        store.tryAgain()
        await eventually { store.state == .plain(["la"]) }
    }

    @Test func waitsAsLongAsTheServerAsks() async {
        let transport = SpotifyTransport { _, count in
            count == 1 ? (503, ["Retry-After": "90"], "") : (200, [:], record(plain: "la"))
        }
        let store = store(transport)
        store.show(song)
        await eventually { if case .failed = store.state { true } else { false } }
        store.tryAgain()
        await eventually { if case .failed = store.state { true } else { false } }
        #expect(transport.requests.count == 1)
        clock.advance(130) // 90 s and up to 30% more, so that not everybody comes back at once
        store.tryAgain()
        await eventually { store.state == .plain(["la"]) }
    }

    @Test func aNewSongEndsTheOldLookup() async {
        let transport = SpotifyTransport { request, _ in
            if queryDict(request)["track_name"] == "Song a" {
                try await Task.sleep(for: .seconds(60))
            }
            return (200, [:], record(plain: "second"))
        }
        let store = store(transport)
        store.show(song)
        await eventually { transport.requests.count == 1 }
        store.show(.song("b"))
        await eventually { store.state == .plain(["second"]) }
        #expect(transport.requests.count == 2)
    }

    @Test func episodesAndFilesWithoutANameAreNotLookedUp() {
        let transport = SpotifyTransport([none])
        let store = store(transport)
        store.show(SpotifyItem(kind: .episode, id: "e", uri: "spotify:episode:e", name: "Talk", artists: ["Pod"]))
        #expect(store.state == .podcast)
        store.show(SpotifyItem(kind: .track, id: nil, uri: "spotify:local:x", name: "Track 1"))
        #expect(store.state == .notFound)
        #expect(transport.requests.isEmpty)
    }
}
