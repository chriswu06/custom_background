import Foundation
import Testing
@testable import UnderlayCore

private let song = #"{"type":"track","id":"t1","uri":"spotify:track:t1","name":"One","duration_ms":61500,"explicit":true,"artists":[{"name":"A"},{"name":"B"}],"album":{"name":"Disc","images":[{"url":"https://i.scdn.co/small","width":64},{"url":"https://i.scdn.co/large","width":640}]}}"#
private let episode = #"{"type":"episode","id":"e1","uri":"spotify:episode:e1","name":"Talk","duration_ms":1000,"release_date":"2026-11-30","show":{"name":"Pod"},"images":[{"url":"https://i.scdn.co/e","width":null}]}"#

@Suite struct SpotifyClientTests {
    private let clock = TestClock()

    private func client(_ answers: [SpotifyTransport.Answer]) -> (SpotifyClient, SpotifyTransport) {
        let transport = SpotifyTransport(answers)
        return (client(transport), transport)
    }

    private func client(_ transport: SpotifyTransport, token: String? = "R") -> SpotifyClient {
        let clock = clock
        // Every request needs a token first; the transport of the tests only sees the API's.
        let tokens = SpotifyTransport { _, count in (200, [:], Fixtures.tokenJSON(access: "A\(count)")) }
        let auth = SpotifyAuth(clientID: "c", store: InMemoryRefreshTokenStore(token: token), transport: tokens, now: { clock.now })
        return SpotifyClient(auth: auth, transport: transport, now: { clock.now },
                             sleep: { clock.advance(Double($0.components.seconds)) })
    }

    private func body(_ request: URLRequest) -> String { String(decoding: request.httpBody ?? Data(), as: UTF8.self) }

    // MARK: Reading

    @Test func readsSongsAndEpisodesOfAPlaylist() async throws {
        let (client, transport) = client([(200, [:], """
            {"items":[{"added_at":"2026-01-01T00:00:00Z","item":\(song)},{"item":null},{"item":\(episode)},
            {"is_local":true,"item":{"type":"track","id":null,"uri":"spotify:local:x:y:z:10","name":"Mine","is_local":true,"duration_ms":null,"artists":[{"name":null}],"album":{"name":null,"images":[]}}}],
            "next":"https://api.spotify.com/v1/playlists/p%201/items?offset=100","total":4}
            """)])
        let playlist = SpotifyItem(kind: .playlist, id: "p 1", uri: "spotify:playlist:p", name: "P")
        let page = try await client.page(.contents(playlist), next: nil)

        #expect(transport.requests[0].value(forHTTPHeaderField: "Authorization") == "Bearer A1")
        #expect(transport.lines == ["GET https://api.spotify.com/v1/playlists/p%201/items?limit=50&additional_types=track,episode"])
        #expect(page.items.map(\.name) == ["One", "Talk", "Mine"])
        #expect(page.items[0] == SpotifyItem(kind: .track, id: "t1", uri: "spotify:track:t1", name: "One", artists: ["A", "B"],
            collection: "Disc", duration: 61.5, artwork: URL(string: "https://i.scdn.co/large"), isExplicit: true))
        #expect(page.items[1].collection == "Pod")
        #expect(page.items[1].artwork == URL(string: "https://i.scdn.co/e"))
        #expect(page.items[2].id == nil && page.items[2].artists == [])
        #expect(page.next != nil)
        #expect(page.positions == [0, 2, 3]) // places in the playlist, which an unavailable song still takes
    }

    @Test func fetchesTheNextPageAsGivenButOnlyFromSpotify() async throws {
        let (client, transport) = client([(200, [:], #"{"items":[],"next":null}"#)])
        let next = URL(string: "https://api.spotify.com/v1/me/tracks?offset=50&limit=50")!
        let page = try await client.page(.likedSongs, next: next)
        #expect(page.next == nil)
        #expect(transport.requests[0].url == next)
        await #expect(throws: SpotifyError.self) {
            try await client.page(.likedSongs, next: URL(string: "https://example.com/v1/me/tracks")!)
        }
        #expect(transport.requests.count == 1)
    }

    @Test func readsTheLibrary() async throws {
        let transport = SpotifyTransport { request, _ in
            switch request.url!.path {
            case "/v1/me/tracks": (200, [:], #"{"items":[{"track":\#(song)}],"next":null}"#)
            case "/v1/me/albums": (200, [:], #"{"items":[{"album":{"type":"album","id":"a","uri":"spotify:album:a","name":"Disc","release_date":"2020-01-02","artists":[{"name":"A"}],"images":[],"tracks":{"total":3}}}],"next":null}"#)
            case "/v1/me/shows": (200, [:], #"{"items":[{"show":{"type":"show","id":"s","uri":"spotify:show:s","name":"Pod"}}],"next":null}"#)
            case "/v1/me/episodes": (200, [:], #"{"items":[{"episode":\#(episode)}],"next":null}"#)
            case "/v1/me/following": (200, [:], #"{"artists":{"items":[{"type":"artist","id":"r","uri":"spotify:artist:r","name":"A"}],"next":"https://api.spotify.com/v1/me/following?type=artist&after=r"}}"#)
            case "/v1/me/playlists": (200, [:], #"{"items":[{"type":"playlist","id":"p","uri":"spotify:playlist:p","name":"P","description":"Tea &amp; rain &#x27;n&#39; sun","public":false,"owner":{"id":"me","display_name":"Me"},"items":{"total":7}},null],"next":null}"#)
            default: (404, [:], "")
            }
        }
        let client = client(transport)
        #expect(try await client.page(.likedSongs, next: nil).items.map(\.name) == ["One"])
        #expect(try await client.page(.albums, next: nil).items.first?.subtitle == "A · 2020")
        #expect(try await client.page(.podcasts, next: nil).items.map(\.name) == ["Pod"])
        #expect(try await client.page(.episodes, next: nil).items.map(\.name) == ["Talk"])
        let artists = try await client.page(.artists, next: nil)
        #expect(artists.items.map(\.name) == ["A"] && artists.next != nil)
        let playlist = try await client.page(.playlists, next: nil).items[0]
        #expect(playlist.ownerID == "me" && playlist.total == 7 && playlist.isPublic == false)
        #expect(playlist.about == "Tea & rain 'n' sun")
        #expect(transport.lines.contains("GET https://api.spotify.com/v1/me/following?type=artist&limit=50"))
    }

    @Test func songsOfAnAlbumGetItsNameAndArtwork() async throws {
        let transport = SpotifyTransport([(200, [:], #"{"items":[{"type":"track","id":"t","uri":"spotify:track:t","name":"One","duration_ms":1000,"artists":[{"name":"A"}]}],"next":null}"#)])
        let cover = URL(string: "https://i.scdn.co/c")
        let album = SpotifyItem(kind: .album, id: "a", uri: "spotify:album:a", name: "Disc", artwork: cover)
        let track = try await client(transport).page(.contents(album), next: nil).items[0]
        #expect(track.collection == "Disc" && track.artwork == cover)
        #expect(transport.lines == ["GET https://api.spotify.com/v1/albums/a/tracks?limit=50"])
    }

    @Test func artistsAlbumsComeTenAtATime() async throws {
        let (client, transport) = client([(200, [:], #"{"items":[],"next":null}"#)])
        _ = try await client.page(.contents(SpotifyItem(kind: .artist, id: "r", uri: "spotify:artist:r", name: "R")), next: nil)
        _ = try await client.page(.contents(SpotifyItem(kind: .show, id: "s", uri: "spotify:show:s", name: "S")), next: nil)
        #expect(transport.lines == ["GET https://api.spotify.com/v1/artists/r/albums?limit=10&include_groups=album,single",
                                    "GET https://api.spotify.com/v1/shows/s/episodes?limit=50"])
    }

    @Test func searchesAllKindsAtOnce() async throws {
        let (client, transport) = client([(200, [:], #"{"tracks":{"items":[\#(song)],"next":"https://api.spotify.com/v1/search?x=1"},"artists":{"items":[null],"next":null}}"#)])
        let found = try await client.search("a+b & c", kinds: SpotifyKind.allCases, offset: 0)
        #expect(found[.track]?.items.count == 1)
        #expect(found[.track]?.next != nil)
        #expect(found[.artist]?.items == [])
        #expect(found[.album] == nil)
        #expect(transport.lines == ["GET https://api.spotify.com/v1/search?q=a%2Bb%20%26%20c&type=track,artist,album,playlist,show,episode&limit=10&offset=0"])
    }

    @Test func readsThePlayer() async throws {
        let (client, _) = client([(200, [:], """
            {"device":{"id":"d","name":"Kitchen","type":"Speaker","is_active":true,"is_restricted":false,"volume_percent":40,"supports_volume":true},
            "repeat_state":"track","shuffle_state":true,"progress_ms":30000,"is_playing":true,"item":\(song),
            "actions":{"disallows":{"resuming":true,"skipping_prev":true}}}
            """), (204, [:], "")])
        let playback = try #require(try await client.playback())
        #expect(playback.item?.name == "One")
        #expect(playback.position == 30 && playback.readAt == clock.now)
        #expect(playback.volume == 40 && playback.isShuffling && playback.repeats == .track)
        #expect(playback.device == "Kitchen")
        #expect(playback.limits == [.previous]) // it can't resume because it is already playing
        #expect(try await client.playback() == nil)
    }

    @Test func aRestrictedDeviceAllowsNothing() async throws {
        let (client, _) = client([(200, [:], #"{"device":{"id":null,"name":"TV","type":"TV","is_active":true,"is_restricted":true,"volume_percent":10},"is_playing":true,"item":null,"currently_playing_type":"ad"}"#)])
        let playback = try #require(try await client.playback())
        #expect(playback.item == nil)
        #expect(playback.limits.isSuperset(of: [.playPause, .next, .seek, .volume]))
    }

    @Test func readsQueueDevicesAndProfile() async throws {
        let transport = SpotifyTransport { request, _ in
            switch request.url!.path {
            case "/v1/me/player/queue": (200, [:], #"{"currently_playing":\#(song),"queue":[\#(episode),null,\#(song)]}"#)
            case "/v1/me/player/devices": (200, [:], #"{"devices":[{"id":"d","name":"Mac","type":"Computer","is_active":true,"is_restricted":false}]}"#)
            default: (200, [:], #"{"id":"me","display_name":"Me"}"#)
            }
        }
        let client = client(transport)
        #expect(try await client.queue().map(\.name) == ["Talk", "One"])
        #expect(try await client.devices() == [SpotifyDevice(id: "d", name: "Mac", type: "Computer", isActive: true)])
        #expect(try await client.profile() == SpotifyProfile(id: "me", name: "Me"))
    }

    // MARK: Writing

    @Test func sendsPlayerCommands() async throws {
        let (client, transport) = client([(204, [:], "")])
        for command in [SpotifyCommand.resume, .pause, .next, .previous, .seek(12.34), .volume(30), .shuffle(true), .repeats(.context)] {
            try await client.perform(command)
        }
        #expect(transport.lines.map { $0.replacingOccurrences(of: "https://api.spotify.com/v1/me/player/", with: "") } == [
            "PUT play", "PUT pause", "POST next", "POST previous", "PUT seek?position_ms=12340", "PUT volume?volume_percent=30",
            "PUT shuffle?state=true", "PUT repeat?state=context"])
    }

    @Test func playsFromAListOrByItself() async throws {
        let (client, transport) = client([(204, [:], "")])
        try await client.perform(.play(.init(uri: "spotify:track:a", context: "spotify:playlist:p", index: 3)))
        try await client.perform(.play(.init(uri: "spotify:track:a", following: ["spotify:track:b"])))
        try await client.perform(.play(.init(uri: "spotify:album:x")))
        #expect(transport.requests.map(body) == [
            #"{"context_uri":"spotify:playlist:p","offset":{"position":3}}"#,
            #"{"uris":["spotify:track:a","spotify:track:b"]}"#,
            #"{"context_uri":"spotify:album:x"}"#])
    }

    @Test func movesMusicAndAddsToTheQueue() async throws {
        let (client, transport) = client([(204, [:], "")])
        try await client.transfer(to: "d1")
        try await client.addToQueue("spotify:track:a")
        #expect(transport.lines == ["PUT https://api.spotify.com/v1/me/player",
                                    "POST https://api.spotify.com/v1/me/player/queue?uri=spotify:track:a"])
        #expect(body(transport.requests[0]) == #"{"device_ids":["d1"]}"#)
    }

    @Test func changesTheLibrary() async throws {
        let (client, transport) = client([(200, [:], "[true,false]"), (200, [:], "")])
        #expect(try await client.areSaved(["spotify:track:a", "spotify:album:b"]) == [true, false])
        try await client.save(["spotify:track:a"])
        try await client.remove(["spotify:playlist:p"])
        #expect(transport.lines == [
            "GET https://api.spotify.com/v1/me/library/contains?uris=spotify:track:a,spotify:album:b",
            "PUT https://api.spotify.com/v1/me/library?uris=spotify:track:a",
            "DELETE https://api.spotify.com/v1/me/library?uris=spotify:playlist:p"])
    }

    @Test func editsPlaylists() async throws {
        let transport = SpotifyTransport { request, count in
            count == 1 ? (201, [:], #"{"type":"playlist","id":"p","uri":"spotify:playlist:p","name":"New","public":false,"owner":{"id":"me"}}"#)
                : (200, [:], #"{"snapshot_id":"s\#(count)"}"#)
        }
        let client = client(transport)
        let made = try await client.createPlaylist(.init(name: "New", about: "", isPublic: false))
        #expect(made.ownerID == "me")
        try await client.updatePlaylist("p", to: .init(name: "N", about: "About", isPublic: true), from: .init(name: "N", about: "", isPublic: false))
        try await client.add(["spotify:track:a"], toPlaylist: "p")
        #expect(try await client.remove("spotify:track:a", fromPlaylist: "p", snapshot: nil) == "s4")
        #expect(try await client.moveItem(from: 5, to: 2, inPlaylist: "p", snapshot: "s4") == "s5")
        #expect(try await client.moveItem(from: 1, to: 4, inPlaylist: "p", snapshot: nil) == "s6")
        #expect(transport.lines.map { $0.replacingOccurrences(of: "https://api.spotify.com/v1", with: "") } == [
            "POST /me/playlists", "PUT /playlists/p", "POST /playlists/p/items", "DELETE /playlists/p/items",
            "PUT /playlists/p/items", "PUT /playlists/p/items"])
        #expect(transport.requests.map(body) == [
            #"{"name":"New","public":false}"#,
            #"{"description":"About","public":true}"#,
            #"{"uris":["spotify:track:a"]}"#,
            #"{"items":[{"uri":"spotify:track:a"}]}"#,
            #"{"insert_before":2,"range_start":5,"snapshot_id":"s4"}"#,
            #"{"insert_before":5,"range_start":1}"#]) // down: before the one after its new place
    }

    // MARK: Refusals

    @Test func anOldTokenIsRenewedOnce() async throws {
        let (client, transport) = client([(401, [:], ""), (200, [:], #"{"id":"me"}"#)])
        #expect(try await client.profile().id == "me")
        #expect(transport.requests.map { $0.value(forHTTPHeaderField: "Authorization") } == ["Bearer A1", "Bearer A2"])

        let (refused, _) = self.client([(401, [:], "")])
        await #expect(throws: SpotifyError.signedOut) { try await refused.profile() }
    }

    @Test func aUsedUpQuotaStopsEveryRequestUntilItIsOver() async throws {
        let (client, transport) = client([
            (429, ["Retry-After": "7200"], #"{"error":{"status":429,"message":"Too many requests","reason":"QUOTA_EXCEEDED"}}"#),
            (200, [:], #"{"id":"me"}"#)])
        let until = clock.now + 7200
        await #expect(throws: SpotifyError.quota(until: until)) { try await client.profile() }
        clock.advance(7100)
        await #expect(throws: SpotifyError.quota(until: until)) { try await client.perform(.next) }
        #expect(transport.requests.count == 1)
        clock.advance(101)
        #expect(try await client.profile().id == "me")
    }

    @Test func aShortRateLimitIsWaitedForAndALongOneIsReported() async throws {
        let start = clock.now
        let (client, transport) = client([
            (429, ["Retry-After": "3"], #"{"error":{"status":429,"message":"Too many requests"}}"#),
            (200, [:], #"{"id":"me"}"#),
            (429, ["retry-after": "60"], ""),
            (200, [:], #"{"id":"me"}"#)])
        #expect(try await client.profile().id == "me")
        #expect(clock.now == start + 3)
        await #expect(throws: SpotifyError.rateLimited(until: start + 63)) { try await client.profile() }
        await #expect(throws: SpotifyError.rateLimited(until: start + 63)) { try await client.profile() }
        #expect(transport.requests.count == 3)
    }

    @Test func keepsAskingOnlyAFewTimesWhenAlwaysLimited() async throws {
        let (client, transport) = client([(429, ["Retry-After": "1"], "")])
        await #expect(throws: SpotifyError.self) { try await client.profile() }
        #expect(transport.requests.count == 3)
    }

    @Test func tellsTheRefusalsApart() async throws {
        func error(_ status: Int, _ body: String, _ call: (SpotifyClient) async throws -> Void) async -> SpotifyError? {
            let (client, _) = client([(status, [:], body)])
            do { try await call(client) } catch { return error as? SpotifyError }
            return nil
        }
        let player: (SpotifyClient) async throws -> Void = { try await $0.perform(.next) }
        let library: (SpotifyClient) async throws -> Void = { _ = try await $0.page(.likedSongs, next: nil) }
        #expect(await error(403, #"{"error":{"status":403,"message":"x","reason":"PREMIUM_REQUIRED"}}"#, player) == .premiumNeeded)
        #expect(await error(403, #"{"error":{"status":403,"message":"Player command failed: Premium required"}}"#, player) == .premiumNeeded)
        #expect(await error(403, #"{"error":{"status":403,"message":"Restriction violated","reason":"UNKNOWN"}}"#, player) == .refusedByPlayer)
        #expect(await error(403, #"{"error":{"status":403,"message":"Insufficient client scope"}}"#, library) == .missingPermission)
        #expect(await error(403, "User not registered in the Developer Dashboard", library) == .notAllowed)
        #expect(await error(404, #"{"error":{"status":404,"message":"x","reason":"NO_ACTIVE_DEVICE"}}"#, player) == .noDevice)
        #expect(await error(404, #"{"error":{"status":404,"message":"Not found."}}"#, library) == .notFound)
        #expect(await error(502, #"{"error":{"status":502,"message":"Bad gateway."}}"#, library) == .http(status: 502, message: "Bad gateway."))
    }

    @Test func messagesSayWhatToDo() {
        let until = clock.now + 600
        #expect(SpotifyError.quota(until: until).message(now: clock.now).contains(until.formatted(date: .omitted, time: .shortened)))
        #expect(SpotifyError.quota(until: clock.now + 200_000).message(now: clock.now).contains("Dec"))
        #expect(SpotifyError.premiumNeeded.message(now: clock.now).contains("Premium"))
        #expect(SpotifyError.notAllowed.message(now: clock.now).contains("developer.spotify.com"))
        #expect(spotifyMessage(for: URLError(.notConnectedToInternet), now: clock.now).contains("internet"))
    }
}
