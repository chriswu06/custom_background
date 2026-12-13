import Foundation
import Testing
@testable import UnderlayCore

@MainActor @Suite struct SpotifyLibraryTests {
    private let service = FakeSpotifyService()
    private let clock = TestClock()
    private let mine = SpotifyItem.ownPlaylist("p")

    private func library() async -> SpotifyLibrary {
        let clock = clock
        let session = await SpotifySession.fake(service)
        await session.loadProfile()
        return SpotifyLibrary(session: session, now: { clock.now })
    }

    @Test func loadsPageByPage() async {
        service.edit { $0.sizes[.likedSongs] = 120 }
        let library = await library()
        let list = library.list(.likedSongs)
        await list.loadMore()
        #expect(list.entries.count == 50 && list.hasMore)
        await list.loadMore()
        await list.loadMore()
        await list.loadMore()
        #expect(list.entries.count == 120 && !list.hasMore)
        #expect(Set(list.entries.map(\.id)).count == 120)
        #expect(service.calls.filter { $0.hasPrefix("page") } == ["page likedSongs 0", "page likedSongs 50", "page likedSongs 100"])
    }

    @Test func askingTwiceAtOnceLoadsOnce() async {
        service.edit { $0.sizes[.likedSongs] = 120 }
        let library = await library()
        let list = library.list(.likedSongs)
        async let first: Void = list.loadMore()
        async let second: Void = list.loadMore()
        _ = await (first, second)
        #expect(list.entries.count == 50)
    }

    @Test func aListIsKeptForAWhileInsteadOfAskedForAgain() async {
        let library = await library()
        let list = library.list(.albums)
        await list.loadMore()
        clock.advance(300)
        #expect(library.list(.albums) === list)
        clock.advance(400)
        #expect(library.list(.albums) !== list)
    }

    @Test func aFailureKeepsWhatIsThereAndCanBeTriedAgain() async {
        service.edit { $0.sizes[.likedSongs] = 60 }
        let library = await library()
        let list = library.list(.likedSongs)
        await list.loadMore()
        service.edit { $0.failure = .http(status: 500, message: "") }
        await list.loadMore()
        #expect(list.entries.count == 50 && list.failure != nil && list.hasMore)
        service.edit { $0.failure = nil }
        await list.loadMore()
        #expect(list.entries.count == 60 && list.failure == nil)
    }

    @Test func savingIsShownEverywhere() async throws {
        service.edit { $0.sizes[.likedSongs] = 3; $0.saved = ["spotify:track:0", "spotify:track:1", "spotify:track:2"] }
        let library = await library()
        let list = library.list(.likedSongs)
        await list.loadMore()
        #expect(library.isSaved(.song("1")) == true) // it is in the list of saved ones
        try await library.setSaved(.song("1"), false)
        #expect(library.isSaved(.song("1")) == false)
        #expect(list.entries.map(\.item.name) == ["Song 0", "Song 2"])
        try await library.setSaved(.song("9"), true)
        #expect(library.list(.likedSongs).entries.map(\.item.name) == ["Song 9", "Song 0", "Song 2"])
        #expect(service.calls.suffix(2) == ["remove spotify:track:1", "save spotify:track:9"])
    }

    @Test func asksOnceWhetherSomethingIsSaved() async {
        service.edit { $0.saved = ["spotify:track:a"] }
        let library = await library()
        #expect(library.isSaved(.song("a")) == nil)
        await library.checkSaved([.song("a"), .song("b")] + (0..<60).map { .song("\($0)") })
        await library.checkSaved([.song("a"), SpotifyItem(kind: .track, id: nil, uri: "spotify:local:x", name: "x")])
        #expect(library.isSaved(.song("a")) == true && library.isSaved(.song("b")) == false)
        #expect(service.calls.filter { $0.hasPrefix("areSaved") } == ["areSaved 40"]) // the most it takes at once
    }

    @Test func onlyOwnPlaylistsCanBeEdited() async {
        let library = await library()
        #expect(library.canEdit(mine))
        #expect(!library.canEdit(.ownPlaylist("q", owner: "somebody")))
        #expect(!library.canEdit(.song("a")))
    }

    @Test func removesEveryCopyOfASongFromAPlaylist() async throws {
        service.edit { [mine] in $0.lists[.contents(mine)] = ["0", "1", "2", "3", "1", "4"].map { .song($0) } }
        let library = await library()
        let list = library.list(.contents(mine))
        await list.loadMore()
        #expect(try await library.remove(list.entries[1].item, from: mine) == 2)
        #expect(list.entries.map(\.item.id) == ["0", "2", "3", "4"])
        #expect(list.entries.map(\.position) == [0, 1, 2, 3])
        #expect(service.calls.last == "removeItem spotify:track:1 -")
    }

    @Test func movesASongAndUsesTheNewVersionNext() async throws {
        service.edit { [mine] in $0.sizes[.contents(mine)] = 5 }
        let library = await library()
        let list = library.list(.contents(mine))
        await list.loadMore()
        try await library.move(from: 0, to: 3, in: mine)
        #expect(list.entries.map(\.item.id) == ["1", "2", "3", "0", "4"])
        #expect(list.entries.map(\.position) == [0, 1, 2, 3, 4])
        try await library.move(from: 4, to: 1, in: mine)
        #expect(list.entries.map(\.item.id) == ["1", "4", "2", "3", "0"])
        #expect(service.calls.suffix(2) == ["move 0>3 -", "move 4>1 s2"])
    }

    @Test func aRefusedMoveIsTakenBack() async {
        service.edit { [mine] in $0.sizes[.contents(mine)] = 3 }
        let library = await library()
        let list = library.list(.contents(mine))
        await list.loadMore()
        service.edit { $0.failure = .notAllowed }
        await #expect(throws: SpotifyError.notAllowed) { try await library.move(from: 0, to: 2, in: mine) }
        #expect(list.entries.map(\.item.id) == ["0", "1", "2"])
    }

    @Test func newAndChangedPlaylistsShowInTheList() async throws {
        service.edit { [mine] in $0.lists[.playlists] = [mine] }
        let library = await library()
        let list = library.list(.playlists)
        await list.loadMore()
        let made = try await library.createPlaylist(.init(name: "Fresh"))
        #expect(list.entries.map(\.item.name) == ["Fresh", "Mine"])
        try await library.add(.song("x"), to: made)
        let changed = try await library.updatePlaylist(mine, to: .init(name: "Better", about: "", isPublic: true))
        #expect(changed.name == "Better" && changed.isPublic == true)
        #expect(list.entries.map(\.item.name) == ["Fresh", "Better"])
        #expect(service.calls.suffix(3) == ["create Fresh false", "add spotify:track:x to new", "update p Mine>Better"])
    }
}

@MainActor @Suite struct SpotifySearchTests {
    private let service = FakeSpotifyService()

    private func search() async -> SpotifySearch {
        let session = await SpotifySession.fake(service)
        return SpotifySearch(session: session, sleep: { _ in try await Task.sleep(for: .milliseconds(5)) })
    }

    @Test func searchesOnlyWhatIsTypedLast() async {
        let search = await search()
        for text in ["m", "mo", "moo", "moon "] { search.text = text }
        await eventually { search.results != nil }
        #expect(service.calls.filter { $0.hasPrefix("search") } == ["search moon 6 0"])
        #expect(search.results?.entries.count == 10)
    }

    @Test func otherKindsAreThereWithoutAskingAgain() async {
        let search = await search()
        search.text = "moon"
        await eventually { search.results != nil }
        search.kind = .album
        #expect(search.results?.entries.first?.item.kind == .album)
        #expect(service.calls.filter { $0.hasPrefix("search") }.count == 1)
    }

    /// Spotify wants at most 20 of a kind, and then a link into its app.
    @Test func thereAreTenMoreAndThenTheLink() async throws {
        let search = await search()
        search.text = "moon"
        await eventually { search.results != nil }
        let results = try #require(search.results)
        #expect(results.hasMore)
        await results.loadMore()
        #expect(results.entries.count == 20 && !results.hasMore && results.isCutOff)
        #expect(service.calls.last == "search moon 1 10")
    }

    @Test func anEmptyFieldFindsNothing() async {
        let search = await search()
        search.text = "moon"
        await eventually { search.results != nil }
        search.text = "  "
        #expect(search.results == nil && !search.isSearching)
    }

    @Test func saysWhatWentWrong() async {
        let search = await search()
        service.edit { $0.failure = .notAllowed }
        search.text = "moon"
        await eventually { search.failure != nil }
        service.edit { $0.failure = nil }
        search.tryAgain()
        await eventually { search.results != nil }
        #expect(search.failure == nil)
    }
}
