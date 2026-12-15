import Foundation
import Testing
@testable import UnderlayCore

@MainActor @Suite struct SpotifyModelTests {
    @MainActor private final class Opened { var addresses: [String] = []; var pages: [URL] = []; var settings = 0 }

    private nonisolated let clock = TestClock()
    private let service = FakeSpotifyService()
    private let app: FakeSpotifyControl
    private let opened = Opened()

    init() {
        app = FakeSpotifyControl(clock: clock)
        app.edit { [clock] in
            $0.playback = SpotifyPlayback(item: .song("now", seconds: 100), isPlaying: true, position: 10, readAt: clock.now, volume: 50)
        }
    }

    private func model(signedIn: Bool = true, lyrics: String = "[00:01.00] one\\n[00:20.00] two\\n[00:30.00] three") async -> SpotifyModel {
        let session = await SpotifySession.fake(signedIn ? service : nil)
        await session.loadProfile()
        let (clock, opened) = (clock, opened)
        let quick: @Sendable (Duration) async throws -> Void = { _ in try await Task.sleep(for: .milliseconds(1)) }
        let feedback = SpotifyFeedback()
        let lines = SpotifyTransport([(200, [:], #"{"trackName":"x","artistName":"y","syncedLyrics":"\#(lyrics)"}"#)])
        let model = SpotifyModel(
            session: session, feedback: feedback,
            player: SpotifyPlayer(app: app, session: session, feedback: feedback, now: { clock.now }, sleep: quick),
            library: SpotifyLibrary(session: session, now: { clock.now }), search: SpotifySearch(session: session, sleep: quick),
            lyrics: LyricsStore(client: LyricsClient(transport: lines, version: "1", now: { clock.now }, sleep: quick)),
            outside: SpotifyOutside(openInSpotify: { opened.addresses.append($0) }, openSettings: { opened.settings += 1 }, openPage: { opened.pages.append($0) }))
        await model.player.refresh()
        return model
    }

    private func choose(_ title: String, in model: SpotifyModel) {
        guard let index = model.rows.firstIndex(where: { $0.title == title }) else {
            Issue.record("no row \(title)")
            return
        }
        model.click(index)
    }

    // MARK: Moving around

    @Test func theMenuIsComplete() async {
        let model = await model()
        #expect(model.rows.map(\.title) == ["Now Playing", "Lyrics", "Search", "Playlists", "Liked Songs", "Albums", "Artists", "Podcasts", "Queue", "Devices"])
        model.session.showsLyrics = false
        #expect(!model.rows.map(\.title).contains("Lyrics"))
    }

    @Test func theWheelStopsAtBothEnds() async {
        let model = await model()
        model.turn(-3)
        #expect(model.selection == 0)
        model.turn(3)
        #expect(model.selection == 3)
        model.turn(99)
        #expect(model.selection == 9)
    }

    @Test func goingBackReturnsToTheSamePlace() async {
        let model = await model()
        model.turn(4)
        model.press(.center)
        #expect(model.screen == .likedSongs && model.wentForward)
        model.press(.menu)
        #expect(model.screen == .menu && model.selection == 4 && !model.wentForward)
        #expect(!model.handle(.back)) // Esc then leaves Front
    }

    @Test func keysDoWhatTheWheelDoes() async {
        let model = await model()
        #expect(model.handle(.down) && model.handle(.down) && model.handle(.up))
        #expect(model.selection == 1)
        #expect(model.handle(.select))
        #expect(model.screen == .lyrics)
        #expect(model.handle(.back))
        #expect(model.handle(.space))
        await eventually { app.current.commands == [.pause] }
    }

    @Test func aLetterOpensSearchWithIt() async {
        let model = await model()
        #expect(model.handle(.letter("m")))
        #expect(model.screen == .search && model.search.text == "m")
        let requests = model.searchFocusRequests
        _ = model.handle(.letter("o"))
        #expect(model.search.text == "mo" && model.searchFocusRequests == requests + 1)
        #expect(model.levels.count == 2)
    }

    @Test func onNowPlayingTheWheelIsTheVolume() async {
        let model = await model()
        model.open(.nowPlaying)
        model.turn(5)
        #expect(model.player.playback?.volume == 60)
        _ = model.handle(.down)
        #expect(model.player.playback?.volume == 58)
    }

    @Test func withoutASignInTheRestLeadsToTheSetup() async {
        let model = await model(signedIn: false)
        #expect(model.rows.count == 10)
        choose("Albums", in: model)
        #expect(model.needsSetup && model.rows.isEmpty)
        model.session.clientID = ""
        model.press(.center)
        #expect(opened.settings == 1)
        model.back()
        choose("Now Playing", in: model)
        #expect(!model.needsSetup)
    }

    // MARK: Lists

    @Test func turningNearTheEndLoadsMore() async {
        service.edit { $0.sizes[.likedSongs] = 70 }
        let model = await model()
        choose("Liked Songs", in: model)
        await eventually { model.rows.count == 50 }
        model.turn(46)
        await eventually { model.rows.count == 70 }
        #expect(model.selection == 46)
    }

    @Test func likedSongsPlayOnFromTheChosenOne() async {
        service.edit { $0.sizes[.likedSongs] = 4 }
        let model = await model()
        choose("Liked Songs", in: model)
        await eventually { model.rows.count == 4 }
        model.click(1)
        #expect(model.screen == .nowPlaying)
        let request = SpotifyPlayRequest(uri: "spotify:track:1", following: ["spotify:track:2", "spotify:track:3"])
        await eventually { service.calls.contains("\(SpotifyCommand.play(request))") }
    }

    @Test func aPlaylistIsPlayedAsOne() async {
        let playlist = SpotifyItem.ownPlaylist("p")
        service.edit { $0.lists[.playlists] = [playlist]; $0.sizes[.contents(playlist)] = 3 }
        let model = await model()
        choose("Playlists", in: model)
        await eventually { model.rows.count == 2 }
        model.click(1)
        #expect(model.screen == .contents(playlist))
        await eventually { model.rows.count == 3 }
        model.click(2)
        await eventually { app.current.commands == [.play(.init(uri: "spotify:track:2", context: "spotify:playlist:p", index: 2))] }
    }

    @Test func aPlaylistThatOthersMayNotReadCanStillBePlayed() async {
        let playlist = SpotifyItem.ownPlaylist("q", owner: "spotify")
        let model = await model()
        service.edit { $0.failure = .notFound }
        model.open(.contents(playlist))
        await eventually { model.rows == [.playAll(playlist)] }
        service.edit { $0.failure = nil }
        model.press(.center)
        await eventually { app.current.commands == [.play(.init(uri: playlist.uri))] }
    }

    @Test func theQueueOnlySkipsOneSong() async {
        let model = await model()
        choose("Queue", in: model)
        await eventually { model.rows.count == 3 }
        #expect(model.rows[0] == .addSongToQueue)
        model.click(2)
        #expect(model.feedback.notice != nil && app.current.commands.isEmpty)
        model.click(1)
        await eventually { app.current.commands == [.next] }
    }

    @Test func choosingADeviceMovesTheMusic() async {
        let model = await model()
        choose("Devices", in: model)
        await eventually { model.rows.count == 3 }
        model.click(2) // the restricted one
        #expect(!service.calls.contains { $0.hasPrefix("transfer") })
        model.click(1)
        await eventually { model.devices?.map(\.isActive) == [false, true, false] }
        #expect(service.calls.contains("transfer d2"))
    }

    @Test func theWheelScrollsLyricsWithoutTimes() async {
        let session = await SpotifySession.fake(service)
        let transport = SpotifyTransport([(200, [:], #"{"trackName":"x","artistName":"y","plainLyrics":"one\ntwo\nthree"}"#)])
        let feedback = SpotifyFeedback()
        let model = SpotifyModel(
            session: session, feedback: feedback, player: SpotifyPlayer(app: app, session: session, feedback: feedback),
            library: SpotifyLibrary(session: session), search: SpotifySearch(session: session),
            lyrics: LyricsStore(client: LyricsClient(transport: transport, version: "1")),
            outside: SpotifyOutside(openInSpotify: { _ in }, openSettings: {}, openPage: { _ in }))
        model.didShow()
        model.open(.lyrics)
        await eventually { if case .plain = model.lyrics.state { true } else { false } }
        model.turn(2)
        #expect(model.lyricsLine == 2)
        model.turn(9)
        #expect(model.lyricsLine == 2)
        model.press(.center) // there is no time to go to
        #expect(app.current.commands.isEmpty)
        model.didHide()
    }

    @Test func tellsHowFarTheWheelIsTurned() async {
        let model = await model()
        #expect(model.wheelFraction == 0 && model.wheelValue == "Now Playing, 1 of 10")
        model.turn(99)
        #expect(model.wheelFraction == 1 && model.wheelValue == "Devices, 10 of 10")
        model.open(.nowPlaying)
        #expect(model.wheelFraction == 0.5 && model.wheelValue == "Volume 50 percent")
    }

    @Test func opensThePagesOutside() async {
        let model = await model()
        model.openPermissions()
        model.openDownloadPage()
        #expect(opened.pages.map(\.scheme) == ["x-apple.systempreferences", "https"])
    }

    // MARK: Changing things

    @Test func addsASongToAPlaylist() async {
        let mine = SpotifyItem.ownPlaylist("p"), other = SpotifyItem.ownPlaylist("q", name: "Theirs", owner: "x")
        service.edit { $0.lists[.playlists] = [other, mine] }
        let model = await model()
        model.perform(.addToPlaylist, on: .song("a"))
        await eventually { model.rows.map(\.title) == ["New Playlist…", "Mine"] }
        model.click(1)
        #expect(model.screen == .menu)
        await eventually { model.feedback.notice == "Added to Mine" }
        #expect(service.calls.contains("add spotify:track:a to p"))
    }

    @Test func makesAPlaylistForASong() async {
        let model = await model()
        model.perform(.addToPlaylist, on: .song("a"))
        model.click(0)
        model.draft.name = "  "
        model.saveDraft()
        #expect(model.feedback.notice == "Give the playlist a name.")
        model.draft.name = " Fresh "
        model.press(.center)
        await eventually { model.screen == .menu }
        #expect(service.calls.filter { $0.hasPrefix("create") || $0.hasPrefix("add ") } == ["create Fresh false", "add spotify:track:a to new"])
    }

    @Test func makesAnEmptyPlaylistFromTheListOfPlaylists() async {
        let model = await model()
        model.open(.playlists)
        #expect(model.rows == [.newPlaylist])
        model.press(.center)
        #expect(model.screen == .editPlaylist(nil, adding: nil))
        model.draft.name = "Fresh"
        model.saveDraft()
        await eventually { model.screen == .playlists && model.rows.map(\.title) == ["New Playlist…", "Fresh"] }
        #expect(!service.calls.contains { $0.hasPrefix("add ") })
    }

    @Test func removingAPlaylistAsksFirst() async {
        let playlist = SpotifyItem.ownPlaylist("p")
        let model = await model()
        model.open(.contents(playlist))
        model.perform(.unsave, on: playlist)
        #expect(model.screen == .confirmRemoval(playlist) && model.rows == [.cancel, .confirm])
        #expect(!service.calls.contains { $0.hasPrefix("remove") })
        model.click(1)
        #expect(model.screen == .menu)
        await eventually { model.feedback.notice == "Removed from Your Library" }
        #expect(service.calls.contains("remove spotify:playlist:p"))
    }

    @Test func movesASongWithTheWheel() async {
        let playlist = SpotifyItem.ownPlaylist("p")
        service.edit { $0.sizes[.contents(playlist)] = 5 }
        let model = await model()
        model.open(.contents(playlist))
        await eventually { model.rows.count == 5 }
        model.perform(.move, on: .song("1"), at: 1)
        model.turn(2)
        #expect(model.rows.map(\.title) == ["Song 0", "Song 2", "Song 3", "Song 1", "Song 4"])
        model.press(.center)
        #expect(model.moving == nil && model.screen == .contents(playlist))
        await eventually { service.calls.contains("move 1>3 -") }
        #expect(model.rows.map(\.title) == ["Song 0", "Song 2", "Song 3", "Song 1", "Song 4"])

        model.perform(.move, on: .song("4"), at: 4)
        model.turn(-4)
        model.press(.menu) // gives up
        #expect(model.rows.map(\.title) == ["Song 0", "Song 2", "Song 3", "Song 1", "Song 4"])
        #expect(model.screen == .contents(playlist))
        #expect(service.calls.filter { $0.hasPrefix("move") }.count == 1)
    }

    /// The list can change while a song's menu is open.
    @Test func aMenuActsOnItsSongEvenIfTheListChanged() async {
        let playlist = SpotifyItem.ownPlaylist("p")
        service.edit { $0.sizes[.contents(playlist)] = 3 }
        let model = await model()
        model.open(.contents(playlist))
        await eventually { model.rows.count == 3 }
        model.perform(.move, on: .song("9"), at: 1) // another song is there now
        #expect(model.moving == nil)
        model.perform(.move, on: .song("2"), at: 7) // the list is shorter now
        #expect(model.moving == nil)
        model.perform(.play, on: .song("9"), at: 1)
        await eventually { app.current.commands.contains(.play(SpotifyPlayRequest(uri: "spotify:track:9"))) }
    }

    @Test func offersOnlyWhatIsPossible() async {
        let mine = SpotifyItem.ownPlaylist("p"), theirs = SpotifyItem.ownPlaylist("q", owner: "x")
        let model = await model()
        model.open(.contents(theirs))
        #expect(model.actions(for: .song("a")) == [[.play, .addToQueue], [.addToPlaylist, .save], [.openInSpotify]])
        model.open(.contents(mine))
        #expect(model.actions(for: .song("a")).contains([.move, .removeFromPlaylist]))
        #expect(model.actions(for: SpotifyItem(kind: .track, id: nil, uri: "spotify:local:x", name: "x")) == [[.move]])
        #expect(model.actions(for: mine)[1] == [.save, .editDetails])
        #expect(model.actions(for: theirs)[1] == [.save])
    }

    @Test func likingSaysWhatSpotifyWants() async {
        let model = await model()
        model.toggleSaved(.song("a"))
        await eventually { model.feedback.notice == "Added to Liked Songs" }
        model.toggleSaved(.song("a"))
        await eventually { model.feedback.notice == "Removed from Liked Songs" }
    }

    @Test func failuresAreShown() async {
        let model = await model()
        service.edit { $0.failure = .premiumNeeded }
        model.perform(.addToQueue, on: .song("a"))
        await eventually { model.feedback.problem == SpotifyError.premiumNeeded.message() }
        service.edit { $0.failure = .signedOut }
        model.perform(.addToQueue, on: .song("a"))
        await eventually { model.session.phase == .signedOut }
    }

    // MARK: Beside the player

    @Test func upNextAndRecentlyPlayedAreBesideThePlayerWithoutTheSongThatPlays() async {
        let model = await model()
        model.didShow()
        await eventually { !model.upNext.isEmpty && !model.recent.isEmpty }
        #expect(model.upNext.map(\.id) == ["q1", "q2"])
        #expect(model.recent.map(\.id) == ["r1", "r2"])
        #expect(!model.recentNeedsSignIn)
    }

    @Test func aSignInFromBeforeRecentlyPlayedSaysSoAndUpNextStillShows() async {
        service.edit { $0.recentFailure = .missingPermission }
        let model = await model()
        model.didShow()
        await eventually { model.recentNeedsSignIn }
        #expect(model.recent.isEmpty && model.upNext.count == 2)
    }

    @Test func withoutASignInNothingIsBesideThePlayer() async {
        let model = await model(signedIn: false)
        model.didShow()
        try? await Task.sleep(for: .milliseconds(800))
        #expect(model.upNext.isEmpty && model.recent.isEmpty && !model.recentNeedsSignIn)
    }

    // MARK: Lyrics

    @Test func lyricsAreLookedUpOnlyOnTheirScreen() async {
        let model = await model(signedIn: false)
        model.didShow()
        try? await Task.sleep(for: .milliseconds(20))
        #expect(model.lyrics.state == .idle)
        model.open(.lyrics)
        await eventually { if case .timed = model.lyrics.state { true } else { false } }
        model.back()
        #expect(model.lyrics.state == .idle)
        model.open(.lyrics)
        model.didHide()
        #expect(model.lyrics.state == .idle)
    }

    @Test func turningStopsFollowingAndTheCenterGoesToTheLine() async {
        let model = await model(signedIn: false)
        model.didShow()
        model.open(.lyrics)
        await eventually { if case .timed = model.lyrics.state { true } else { false } }
        #expect(model.lyricsLine == nil)
        model.turn(2) // from the line sung at 10 s
        #expect(model.lyricsLine == 2)
        model.followSong()
        #expect(model.lyricsLine == nil)
        model.turn(1)
        model.press(.center)
        #expect(model.lyricsLine == nil && model.player.position == 20)
        await eventually { app.current.commands == [.seek(20)] }
        model.didHide()
    }

    @Test func turningLyricsOffLeavesTheirScreen() async {
        let model = await model(signedIn: false)
        model.didShow()
        model.open(.lyrics)
        model.session.showsLyrics = false
        model.settingsChanged()
        #expect(model.screen == .menu && model.lyrics.state == .idle)
        model.didHide()
    }

    // MARK: Links

    @Test func linksOpenTheSameThingInSpotify() async {
        let model = await model()
        model.open(.contents(.ownPlaylist("p")))
        model.openInSpotify()
        model.open(.search)
        model.search.text = "a b&c"
        model.openInSpotify()
        #expect(opened.addresses == ["spotify:playlist:p", "spotify:search:a%20b%26c"])
    }
}
