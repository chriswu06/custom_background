import Foundation
import Observation

/// What the panel needs from outside: other apps, the browser and Underlay's settings.
@MainActor
public struct SpotifyOutside {
    /// Opens an address such as `spotify:album:…` in the Spotify app and brings it into view.
    let openInSpotify: (String) -> Void
    /// Starts the Spotify app behind the panel.
    let openSettings: () -> Void
    /// Opens a web page, or a page of System Settings.
    let openPage: (URL) -> Void

    public init(openInSpotify: @escaping (String) -> Void, openSettings: @escaping () -> Void,
                openPage: @escaping (URL) -> Void) {
        self.openInSpotify = openInSpotify
        self.openSettings = openSettings
        self.openPage = openPage
    }
}

public enum SpotifyKey: Equatable, Sendable {
    case up, down, select, back, space
    case letter(String)
}

/// The panel's screens, and what the wheel and the keys do on them.
@MainActor @Observable
public final class SpotifyModel {
    /// A screen on the way back to the menu, with its place in the list.
    public struct Level: Identifiable, Sendable {
        public let id: Int
        public var screen: SpotifyScreen
        public var selection = 0
    }

    public let session: SpotifySession
    public let feedback: SpotifyFeedback
    public let player: SpotifyPlayer
    public let library: SpotifyLibrary
    public let search: SpotifySearch
    public let lyrics: LyricsStore

    public private(set) var levels = [Level(id: 0, screen: .menu)]
    /// True if the last change of screen went deeper.
    public private(set) var wentForward = true
    /// Bumped to put the keyboard into the search field.
    public private(set) var searchFocusRequests = 0
    /// The entry that is being moved in a playlist, and where it came from.
    public private(set) var moving: (id: Int, from: Int)?
    /// The lyrics line chosen by hand; nil while the lyrics follow the song.
    public private(set) var lyricsLine: Int?
    /// Counts the turns of the wheel in the lyrics, so that the view follows it again after scrolling by hand.
    public private(set) var lyricsTurns = 0
    public private(set) var queue: SpotifyList
    /// Beside the player: the next few songs and the ones played last. Empty until known.
    public private(set) var upNext: [SpotifyItem] = []
    public private(set) var recent: [SpotifyItem] = []
    /// The sign-in is from before Underlay asked to see what was played.
    public private(set) var recentNeedsSignIn = false
    public private(set) var devices: [SpotifyDevice]?
    /// The form of the playlist screen.
    public var draft = SpotifyPlaylistDetails()
    public private(set) var isSaving = false

    @ObservationIgnored private let outside: SpotifyOutside
    @ObservationIgnored private var isShown = false
    @ObservationIgnored private var nextLevelID = 1
    @ObservationIgnored private var savedCheck: Task<Void, Never>?

    public init(session: SpotifySession, feedback: SpotifyFeedback, player: SpotifyPlayer, library: SpotifyLibrary, search: SpotifySearch,
                lyrics: LyricsStore, outside: SpotifyOutside) {
        self.session = session
        self.feedback = feedback
        self.player = player
        self.library = library
        self.search = search
        self.lyrics = lyrics
        self.outside = outside
        queue = SpotifyList { _, _ in SpotifyPage() }
        player.onItemChange = { [weak self] in self?.songChanged() }
    }

    // MARK: Showing

    public func didShow() {
        isShown = true
        player.start()
        Task {
            await session.start()
            await session.loadProfile()
            if session.phase == .signedIn { await player.check() }
            loadSides()
        }
        songChanged()
    }

    public func didHide() {
        isShown = false
        player.stop()
        followLyrics()
    }

    /// The settings window changed something.
    public func settingsChanged() {
        if session.service == nil { library.forget() }
        if !session.showsLyrics, levels.contains(where: { $0.screen == .lyrics }) {
            levels.removeAll { $0.screen == .lyrics }
            followLyrics()
        }
        if session.phase == .signedIn, isShown {
            loadScreen()
            Task { await player.check() }
        }
    }

    private func songChanged() {
        lyricsLine = nil
        followLyrics()
        checkCurrentSong()
        if screen == .queue { loadQueue() }
        loadSides()
    }

    @ObservationIgnored private var sides: Task<Void, Never>?

    /// What is beside the player, while the panel is on screen. Quietly empty without a sign-in or when Spotify says no.
    private func loadSides() {
        guard isShown, let service = session.service else {
            if session.service == nil { (upNext, recent, recentNeedsSignIn) = ([], [], false) }
            return
        }
        sides?.cancel()
        sides = Task {
            // Spotify needs a moment to move the queue on after a new song.
            try? await Task.sleep(for: .milliseconds(600))
            guard !Task.isCancelled else { return }
            async let next = try? service.queue()
            async let played: Result<[SpotifyItem], any Error> = { do { return .success(try await service.recentlyPlayed()) } catch { return .failure(error) } }()
            let (queue, history) = await (next, played)
            guard !Task.isCancelled else { return }
            upNext = Array((queue ?? []).prefix(6))
            switch history {
            case .success(let items):
                let playing = player.playback?.item?.uri
                (recent, recentNeedsSignIn) = (Array(items.filter { $0.uri != playing }.prefix(6)), false)
            case .failure(let error):
                (recent, recentNeedsSignIn) = ([], (error as? SpotifyError) == .missingPermission)
            }
        }
    }

    /// Plays a song from Recently Played.
    public func playAgain(_ item: SpotifyItem) { play(SpotifyPlayRequest(uri: item.uri)) }

    /// Lyrics are looked up only while their screen is open.
    private func followLyrics() {
        lyrics.show(isShown && screen == .lyrics && session.showsLyrics ? player.playback?.item : nil)
    }

    private func checkCurrentSong() {
        guard isShown, screen == .nowPlaying || screen == .menu, let item = player.playback?.item else { return }
        Task { await library.checkSaved([item]) }
    }

    // MARK: Screens

    public var level: Level { levels[levels.count - 1] }
    public var screen: SpotifyScreen { level.screen }
    /// True if the screen can't show anything before the user has signed in.
    public var needsSetup: Bool { screen.needsSignIn && session.service == nil }

    private var menu: [SpotifyScreen] {
        [.nowPlaying] + (session.showsLyrics ? [.lyrics] : [])
            + [.search, .playlists, .likedSongs, .albums, .artists, .podcasts, .queue, .devices]
    }

    /// The list on screen, if it shows one that is loaded page by page.
    public var list: SpotifyList? {
        guard !needsSetup else { return nil }
        return switch screen {
        case .search: search.results
        case .queue: queue
        default: screen.source.map(library.list)
        }
    }

    /// What the wheel can select.
    public var rows: [SpotifyRow] {
        if needsSetup { return [] }
        let items = (list?.entries ?? []).map(SpotifyRow.item)
        switch screen {
        case .menu: return menu.map(SpotifyRow.screen)
        case .podcasts: return [.screen(.episodes)] + items
        case .playlists: return [.newPlaylist] + items
        case .queue: return [.addSongToQueue] + items
        case .devices: return (devices ?? []).map(SpotifyRow.device)
        case .addToPlaylist:
            return [.newPlaylist] + items.filter { if case .item(let entry) = $0 { library.canEdit(entry.item) } else { false } }
        case .contents(let item) where item.kind == .playlist && items.isEmpty && list?.failure != nil: return [.playAll(item)]
        case .confirmRemoval: return [.cancel, .confirm]
        case .nowPlaying, .lyrics, .editPlaylist: return []
        default: return items
        }
    }

    public var selection: Int { min(level.selection, max(0, rows.count - 1)) }

    public func open(_ screen: SpotifyScreen) {
        guard screen != self.screen else { return }
        finishMoving()
        wentForward = true
        levels.append(Level(id: nextLevelID, screen: screen))
        nextLevelID += 1
        if case .editPlaylist(let playlist, _) = screen { draft = playlist.map(SpotifyPlaylistDetails.init) ?? .init() }
        screenChanged()
    }

    /// False if the menu is on screen already.
    @discardableResult
    public func back() -> Bool {
        if moving != nil {
            cancelMoving()
            return true
        }
        guard levels.count > 1 else { return false }
        wentForward = false
        levels.removeLast()
        screenChanged()
        return true
    }

    private func screenChanged() {
        lyricsLine = nil
        followLyrics()
        loadScreen()
    }

    private func loadScreen() {
        guard !needsSetup else { return }
        switch screen {
        case .nowPlaying:
            checkCurrentSong()
            if player.source != .app { Task { await player.check() } }
        case .queue: loadQueue()
        case .devices: loadDevices()
        case .search: searchFocusRequests += 1
        default: if let list, list.entries.isEmpty, list.failure == nil { loadMore() }
        }
    }

    public func loadMore() {
        guard let list, list.hasMore else { return }
        Task {
            await list.loadMore()
            if let failure = list.failure { session.handle(failure) }
        }
    }

    /// Asks Spotify again for what is on screen.
    public func reload() {
        guard !needsSetup else { return }
        switch screen {
        case .queue: loadQueue()
        case .devices: loadDevices()
        case .search: search.tryAgain()
        case .nowPlaying: Task { await player.check() }
        default: if let list { Task { await list.reload() } }
        }
    }

    private func loadQueue() {
        queue = SpotifyList { [session] _, _ in
            guard let service = session.service else { throw SpotifyError.signedOut }
            return SpotifyPage(items: try await service.queue())
        }
        loadMore()
    }

    private func loadDevices() {
        Task {
            await run { devices = try await $0.devices() }
            if devices == nil { devices = [] }
        }
    }

    // MARK: The wheel and the keys

    /// Positive turns go down a list, louder, or on in the lyrics.
    public func turn(_ steps: Int) {
        switch screen {
        case .nowPlaying: player.changeVolume(by: steps * 2)
        case .lyrics: turnLyrics(steps)
        case .editPlaylist: break
        default:
            let count = rows.count
            guard count > 0 else { return }
            select(min(max(0, selection + steps), count - 1))
            if selection >= count - 5 { loadMore() }
        }
    }

    /// How far the wheel is turned, from 0 to 1: the volume, or the place in a list. Nil if it does nothing.
    public var wheelFraction: Double? {
        let (index, count) = switch screen {
        case .nowPlaying: (player.playback?.volume ?? 0, player.playback?.volume == nil ? 0 : 101)
        case .lyrics: (lyricsLine ?? timedLyrics?.index(at: player.position) ?? 0, lyricsLineCount)
        default: (selection, rows.count)
        }
        return count > 1 ? Double(index) / Double(count - 1) : nil
    }

    /// What VoiceOver says about the wheel.
    public var wheelValue: String {
        switch screen {
        case .nowPlaying: return player.playback?.volume.map { "Volume \($0) percent" } ?? ""
        case .lyrics:
            let line = lyricsLine ?? timedLyrics?.index(at: player.position) ?? 0
            switch lyrics.state {
            case .timed(let timed) where timed.lines.indices.contains(line): return timed.lines[line].text
            case .plain(let lines) where lines.indices.contains(line): return lines[line]
            default: return ""
            }
        default:
            let rows = rows
            return rows.indices.contains(selection) ? "\(rows[selection].title), \(selection + 1) of \(rows.count)" : ""
        }
    }

    public func press(_ part: WheelPart) {
        switch part {
        case .menu: back()
        case .center: select()
        case .previous: player.previous()
        case .next: player.next()
        case .playPause: player.togglePlay()
        }
    }

    /// False lets the key do what it does without a panel.
    public func handle(_ key: SpotifyKey) -> Bool {
        switch key {
        case .up: turn(screen == .nowPlaying ? 1 : -1)
        case .down: turn(screen == .nowPlaying ? -1 : 1)
        case .select: select()
        case .back: return back()
        case .space: player.togglePlay()
        case .letter(let letter):
            if case .editPlaylist = screen { return false }
            if screen == .search {
                search.text += letter
                searchFocusRequests += 1
            } else {
                search.text = letter
                open(.search)
            }
        }
        return true
    }

    /// Selects a row without opening it.
    public func select(_ index: Int) {
        let rows = rows
        guard rows.indices.contains(index) else { return }
        if moving != nil, case .contents(let playlist) = screen {
            library.list(.contents(playlist)).move(from: selection, to: index)
        }
        levels[levels.count - 1].selection = index
        checkSavedSoon(around: index, in: rows)
    }

    /// Whether the items around the selected one are saved, once it has been selected for a moment.
    private func checkSavedSoon(around index: Int, in rows: [SpotifyRow]) {
        savedCheck?.cancel()
        savedCheck = Task {
            do { try await Task.sleep(for: .milliseconds(800)) } catch { return }
            let items = rows[max(0, index - 5)..<min(rows.count, index + 35)].compactMap { row -> SpotifyItem? in
                if case .item(let entry) = row { entry.item } else { nil }
            }
            await library.checkSaved(items)
        }
    }

    /// The center button: opens or plays what is selected.
    public func select() {
        if needsSetup { return setUp() }
        if moving != nil { return finishMoving() }
        if screen == .lyrics { return chooseLyricsLine() }
        if screen == .nowPlaying {
            if session.showsLyrics { open(.lyrics) }
            return
        }
        if case .editPlaylist = screen { return saveDraft() }
        let rows = rows
        guard rows.indices.contains(selection) else { return }
        activate(rows[selection], at: selection)
    }

    /// A click on a row.
    public func click(_ index: Int) {
        select(index)
        select()
    }

    /// What is missing before the screen can show something.
    public func setUp() {
        if session.phase == .signedOut { Task { await session.signIn(); settingsChanged() } } else { outside.openSettings() }
    }

    private func activate(_ row: SpotifyRow, at index: Int) {
        switch row {
        case .screen(let screen): open(screen)
        case .item(let entry): activate(entry)
        case .device(let device): transfer(to: device)
        case .newPlaylist:
            if case .addToPlaylist(let item) = screen { open(.editPlaylist(nil, adding: item)) } else { open(.editPlaylist(nil, adding: nil)) }
        case .addSongToQueue:
            search.kind = .track
            open(.search)
        case .playAll(let item): play(SpotifyPlayRequest(uri: item.uri))
        case .cancel: back()
        case .confirm:
            guard case .confirmRemoval(let playlist) = screen else { return }
            // Back past the playlist's own screen, which is about something that is gone now.
            levels.removeAll { $0.screen == .confirmRemoval(playlist) || $0.screen == .contents(playlist) }
            wentForward = false
            screenChanged()
            setSaved(playlist, false)
        }
    }

    private func activate(_ entry: SpotifyList.Entry) {
        switch screen {
        case .addToPlaylist(let item): add(item, to: entry.item)
        case .queue:
            // The API can skip one song, and neither jump nor reorder.
            if entry == queue.entries.first { player.next() } else { feedback.say("Other apps can only skip to the next song.") }
        default:
            if entry.item.isPlayedAlone { play(entry) } else { open(.contents(entry.item)) }
        }
    }

    // MARK: Playing

    private func play(_ entry: SpotifyList.Entry) {
        guard entry.item.isPlayable else { return feedback.say("Not available on Spotify right now.") }
        var request = SpotifyPlayRequest(uri: entry.item.uri)
        switch screen {
        case .contents(let parent) where parent.kind == .album || parent.kind == .playlist:
            request.context = parent.uri
            request.index = entry.position
        case .likedSongs, .episodes:
            // These lists have no address that Spotify's API can play, so the next songs are named one by one.
            let entries = list?.entries ?? []
            let index = entries.firstIndex(of: entry) ?? 0
            request.following = entries.dropFirst(index + 1).lazy.map(\.item).filter { $0.isPlayable && $0.id != nil }.prefix(49).map(\.uri)
        default: break
        }
        play(request)
    }

    private func play(_ request: SpotifyPlayRequest) {
        player.play(request)
        open(.nowPlaying)
    }

    private func transfer(to device: SpotifyDevice) {
        guard let id = device.id, !device.isRestricted else { return feedback.say("\(device.name) can't be controlled by other apps.") }
        Task {
            guard await run({ try await $0.transfer(to: id) }) else { return }
            devices = devices?.map {
                var device = $0
                device.isActive = device.id == id
                return device
            }
            feedback.say("Playing on \(device.name)")
            try? await Task.sleep(for: .seconds(1)) // Spotify needs a moment
            await player.check()
        }
    }

    // MARK: Lyrics

    private var timedLyrics: TimedLyrics? { if case .timed(let timed) = lyrics.state { timed } else { nil } }

    private var lyricsLineCount: Int {
        switch lyrics.state {
        case .timed(let timed): timed.lines.count
        case .plain(let lines): lines.count
        default: 0
        }
    }

    private func turnLyrics(_ steps: Int) {
        guard lyricsLineCount > 0 else { return }
        let line = lyricsLine ?? timedLyrics?.index(at: player.position) ?? 0
        lyricsLine = min(max(0, line + steps), lyricsLineCount - 1)
        lyricsTurns += 1
    }

    /// Scrolling by hand. The lyrics stay where they are until `followSong`.
    public func stopFollowing() {
        if lyricsLine == nil, let timedLyrics { lyricsLine = timedLyrics.index(at: player.position) ?? 0 }
    }

    /// "Back to now".
    public func followSong() { lyricsLine = nil }

    private func chooseLyricsLine() {
        if case .failed = lyrics.state { return lyrics.tryAgain() }
        if let lyricsLine { seek(toLine: lyricsLine) }
    }

    /// Goes to the place in the song where a line is sung.
    public func seek(toLine line: Int) {
        guard let timedLyrics, timedLyrics.lines.indices.contains(line) else { return }
        player.seek(to: timedLyrics.lines[line].start)
        lyricsLine = nil
    }

    // MARK: Items

    /// What the item's menu offers, in groups.
    public func actions(for item: SpotifyItem) -> [[SpotifyItemAction]] {
        var play: [SpotifyItemAction] = [], change: [SpotifyItemAction] = []
        let isFile = item.id == nil // Spotify's API takes none
        if item.kind != .show, !isFile { play.append(.play) }
        if item.isPlayedAlone, !isFile {
            play.append(.addToQueue)
            change.append(.addToPlaylist)
        }
        if !isFile { change.append(library.isSaved(item) == true ? .unsave : .save) }
        if library.canEdit(item) { change.append(.editDetails) }
        var here: [SpotifyItemAction] = []
        if case .contents(let playlist) = screen, library.canEdit(playlist), item.isPlayedAlone {
            here = isFile ? [.move] : [.move, .removeFromPlaylist]
        }
        return [play, change, here, isFile ? [] : [.openInSpotify]].filter { !$0.isEmpty }
    }

    public func perform(_ action: SpotifyItemAction, on item: SpotifyItem, at index: Int? = nil) {
        // The list may have changed while the menu was open.
        var place: (index: Int, entry: SpotifyList.Entry)?
        if let index, rows.indices.contains(index), case .item(let entry) = rows[index], entry.item.uri == item.uri { place = (index, entry) }
        if let place { select(place.index) }
        switch action {
        case .play: if let place, item.isPlayedAlone { play(place.entry) } else { play(SpotifyPlayRequest(uri: item.uri)) }
        case .addToQueue:
            Task { if await run({ try await $0.addToQueue(item.uri) }) { feedback.say("Added to the queue") } }
        case .addToPlaylist: open(.addToPlaylist(item))
        case .save: setSaved(item, true)
        case .unsave: if item.kind == .playlist { open(.confirmRemoval(item)) } else { setSaved(item, false) }
        case .editDetails: open(.editPlaylist(item, adding: nil))
        case .move: if let place { moving = (place.entry.id, place.index) }
        case .removeFromPlaylist:
            guard case .contents(let playlist) = screen else { return }
            Task {
                await run { [library] _ in
                    let count = try await library.remove(item, from: playlist)
                    self.feedback.say(count > 1 ? "Removed all \(count) copies" : "Removed from \(playlist.name)")
                }
            }
        case .openInSpotify: outside.openInSpotify(item.uri)
        }
    }

    public func openInSpotify() { outside.openInSpotify(screen.address(searching: search.text)) }
    public func openSettings() { outside.openSettings() }
    /// Where the user lets Underlay control Spotify.
    public func openPermissions() { outside.openPage(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Automation")!) }
    public func openDownloadPage() { outside.openPage(URL(string: "https://www.spotify.com/download")!) }

    /// The + button of the player.
    public func toggleSaved(_ item: SpotifyItem) {
        guard session.service != nil else { return feedback.say("Sign in to Spotify to add songs.") }
        setSaved(item, library.isSaved(item) != true)
    }

    private func setSaved(_ item: SpotifyItem, _ isSaved: Bool) {
        Task {
            // The words for songs and episodes are Spotify's, from its design guidelines.
            let place = switch item.kind {
            case .track: "Liked Songs"
            case .episode: "New Episodes"
            default: "Your Library"
            }
            await run { [library] _ in
                try await library.setSaved(item, isSaved)
                self.feedback.say(isSaved ? "Added to \(place)" : "Removed from \(place)")
            }
        }
    }

    // MARK: Playlists

    private func add(_ item: SpotifyItem, to playlist: SpotifyItem) {
        back()
        Task {
            await run { [library] _ in
                try await library.add(item, to: playlist)
                self.feedback.say("Added to \(playlist.name)")
            }
        }
    }

    /// Saves the form of a new or changed playlist.
    public func saveDraft() {
        guard case .editPlaylist(let playlist, let adding) = screen, !isSaving else { return }
        draft.name = draft.name.trimmingCharacters(in: .whitespacesAndNewlines)
        // The API's descriptions are one line.
        draft.about = draft.about.split(whereSeparator: \.isNewline).joined(separator: " ")
        guard !draft.name.isEmpty else { return feedback.say("Give the playlist a name.") }
        isSaving = true
        Task {
            await run { [library, draft] _ in
                if let playlist {
                    let changed = try await library.updatePlaylist(playlist, to: draft)
                    for index in self.levels.indices where self.levels[index].screen == .contents(playlist) { self.levels[index].screen = .contents(changed) }
                    self.feedback.say("Saved")
                } else {
                    let made = try await library.createPlaylist(draft)
                    if let adding { try await library.add(adding, to: made) }
                    self.feedback.say(adding == nil ? "Created \(made.name)" : "Added to \(made.name)")
                }
                // The form, and the list of playlists the song was to be added to.
                if case .editPlaylist = self.screen { self.back() }
                if adding != nil, case .addToPlaylist = self.screen { self.back() }
            }
            isSaving = false
        }
    }

    private func finishMoving() {
        guard let moving, case .contents(let playlist) = screen else { return }
        self.moving = nil
        let list = library.list(.contents(playlist))
        guard let to = list.entries.firstIndex(where: { $0.id == moving.id }), to != moving.from else { return }
        list.move(from: to, to: moving.from) // back, so that the library knows both places
        Task { await run { [library] _ in try await library.move(from: moving.from, to: to, in: playlist) } }
    }

    private func cancelMoving() {
        guard let moving else { return }
        select(moving.from)
        self.moving = nil
    }

    /// True if it worked; otherwise the user is told why not.
    @discardableResult
    private func run(_ work: @MainActor (any SpotifyService) async throws -> Void) async -> Bool {
        do {
            guard let service = session.service else { throw SpotifyError.signedOut }
            try await work(service)
            return true
        } catch {
            session.handle(error)
            feedback.fail(error)
            return false
        }
    }
}
