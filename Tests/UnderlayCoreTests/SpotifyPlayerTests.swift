import Foundation
import Testing
@testable import UnderlayCore

@MainActor @Suite struct SpotifyPlayerTests {
    private nonisolated let clock = TestClock()
    private let service = FakeSpotifyService()

    private nonisolated func playing(_ id: String = "a", _ isPlaying: Bool = true, position: Double = 10, device: String? = nil) -> SpotifyPlayback {
        SpotifyPlayback(item: .song(id), isPlaying: isPlaying, position: position, readAt: clock.now, volume: 50, device: device)
    }

    private func player(_ app: FakeSpotifyControl, signedIn: Bool = true) async -> SpotifyPlayer {
        let clock = clock
        let session = await SpotifySession.fake(signedIn ? service : nil)
        return SpotifyPlayer(app: app, session: session, feedback: SpotifyFeedback(), now: { clock.now },
                             sleep: { _ in try await Task.sleep(for: .milliseconds(1)) })
    }

    /// The Web API's calls about the player.
    private var asked: Int { service.calls.filter { $0 == "playback" }.count }

    // MARK: Which source

    @Test func musicOnThisMacNeedsNoWebAPI() async {
        let player = await player(FakeSpotifyControl(clock: clock, playback: playing()), signedIn: false)
        await player.refresh()
        #expect(player.source == .app && player.playback?.item?.id == "a")
    }

    @Test func musicElsewhereIsShownWhenThisMacIsSilent() async {
        service.edit { [self] in $0.playback = playing("phone", device: "Phone") }
        let player = await player(FakeSpotifyControl(clock: clock, playback: playing("mac", false)))
        await player.refresh()
        #expect(player.source == .web && player.playback?.device == "Phone")
    }

    @Test func aPausedMacWinsOverAPausedPhone() async {
        service.edit { [self] in $0.playback = playing("phone", false) }
        let player = await player(FakeSpotifyControl(clock: clock, playback: playing("mac", false)))
        await player.refresh()
        #expect(player.source == .app && player.playback?.item?.id == "mac")
    }

    @Test func asksTheWebOnlyWhileMusicPlaysElsewhereAndNotTooOften() async {
        service.edit { [self] in $0.playback = playing("phone") }
        let player = await player(FakeSpotifyControl(clock: clock, status: .closed))
        await player.refresh()
        clock.advance(4)
        await player.refresh()
        #expect(asked == 1)
        clock.advance(7)
        await player.refresh()
        #expect(asked == 2)
        service.edit { $0.playback = nil }
        clock.advance(11)
        await player.refresh()
        #expect(asked == 3 && player.playback == nil)
        clock.advance(100)
        await player.refresh()
        #expect(asked == 3)
        await player.check()
        #expect(asked == 4)
    }

    @Test func looksSoonAfterTheSongShouldEnd() async {
        service.edit { [self] in $0.playback = playing("phone", position: 174) } // 6 s left
        let player = await player(FakeSpotifyControl(clock: clock, status: .closed))
        await player.refresh()
        clock.advance(7.5)
        await player.refresh()
        #expect(asked == 2)
    }

    @Test func looksElsewhereOnceWhenThisMacStops() async {
        let app = FakeSpotifyControl(clock: clock, playback: playing())
        let player = await player(app)
        await player.refresh()
        let before = asked
        app.edit { $0.playback?.isPlaying = false }
        await player.refresh()
        await player.refresh()
        #expect(asked == before + 1)
    }

    @Test func withoutAnythingThereIsNothing() async {
        let app = FakeSpotifyControl(clock: clock, status: .notInstalled)
        let player = await player(app, signedIn: false)
        await player.refresh()
        #expect(player.playback == nil && player.source == nil && player.appStatus == .notInstalled)
        #expect(app.current.reads == 0)
    }

    @Test func aRefusedPermissionIsRememberedAndMayBeGivenLater() async {
        let app = FakeSpotifyControl(clock: clock, playback: playing())
        app.edit { $0.failure = .notPermitted }
        let player = await player(app, signedIn: false)
        await player.refresh()
        #expect(!player.isPermitted && player.playback == nil)
        app.edit { $0.failure = nil }
        await player.refresh()
        #expect(player.isPermitted && player.playback != nil)
    }

    // MARK: Commands

    @Test func commandsGoWhereTheMusicIs() async {
        let app = FakeSpotifyControl(clock: clock, playback: playing())
        let player = await player(app)
        await player.refresh()
        player.togglePlay()
        #expect(player.playback?.isPlaying == false) // shown at once
        player.next()
        await eventually { app.current.commands == [.pause, .next] }

        app.edit { $0.status = .closed; $0.commands = [] }
        service.edit { [self] in $0.playback = playing("phone") }
        await player.check()
        await eventually { player.source == .web } // a reading waits until the last command is through
        player.toggleShuffle()
        player.cycleRepeat()
        await eventually { service.calls.contains("shuffle(true)") && service.calls.contains("repeats(UnderlayCore.SpotifyRepeat.context)") }
        #expect(app.current.commands.isEmpty)
    }

    // MARK: Repeat

    @Test func theAppAloneKnowsOnlyRepeatOnAndOff() async {
        let app = FakeSpotifyControl(clock: clock, playback: playing())
        let player = await player(app, signedIn: false)
        await player.refresh()
        player.cycleRepeat()
        #expect(player.playback?.repeats == .context)
        player.cycleRepeat()
        #expect(player.playback?.repeats == .off)
        await eventually { app.current.commands == [.repeats(.context), .repeats(.off)] }
    }

    @Test func theWebKnowsThatThisMacRepeatsTheSong() async {
        let app = FakeSpotifyControl(clock: clock, playback: playing())
        app.edit { $0.playback?.repeats = .context }
        service.edit { [self] in $0.playback = playing(); $0.playback?.repeats = .track }
        let player = await player(app)
        await player.refresh()
        #expect(player.source == .app && player.playback?.repeats == .track)
        // Not asked again at once, and not forgotten either.
        clock.advance(4)
        await player.refresh()
        #expect(asked == 1 && player.playback?.repeats == .track)
        // Changed on the phone.
        service.edit { $0.playback?.repeats = .context }
        clock.advance(11)
        await player.refresh()
        #expect(asked == 2 && player.playback?.repeats == .context)
        // The app tells at once that it is off, and the web is asked whether that is all.
        app.edit { $0.playback?.repeats = .off }
        service.edit { $0.playback?.repeats = .off }
        clock.advance(1)
        await player.refresh()
        #expect(asked == 3 && player.playback?.repeats == .off)
    }

    @Test func whatTheWebSaysOfOtherMusicDoesNotCount() async {
        service.edit { [self] in $0.playback = playing("phone", false); $0.playback?.repeats = .track }
        let player = await player(FakeSpotifyControl(clock: clock, playback: playing()))
        await player.refresh()
        #expect(player.playback?.repeats == .off && player.source == .app)
    }

    @Test func repeatHasThreeStepsOnThisMacToo() async {
        let app = FakeSpotifyControl(clock: clock, playback: playing())
        service.edit { [self] in $0.playback = playing() }
        let player = await player(app)
        await player.refresh()
        for expected in [SpotifyRepeat.context, .track, .off] {
            player.cycleRepeat()
            #expect(player.playback?.repeats == expected)
        }
        await eventually { service.calls.filter { $0.hasPrefix("repeats") }.count == 3 }
        #expect(app.current.commands.isEmpty)
    }

    @Test func repeatStillWorksWhenTheWebRefuses() async {
        let app = FakeSpotifyControl(clock: clock, playback: playing())
        service.edit { $0.commandFailure = .premiumNeeded }
        let player = await player(app)
        await player.refresh()
        player.cycleRepeat()
        await eventually { app.current.commands == [.repeats(.context)] }
        app.edit { $0.playback?.repeats = .context }
        for _ in 0..<3 { // until readings from before that are through
            try? await Task.sleep(for: .milliseconds(20))
            await player.check()
        }
        player.cycleRepeat() // the song, which the app can't do
        await eventually { player.feedback.problem != nil && player.playback?.repeats == .context }
        player.cycleRepeat() // so the next step is off
        await eventually { app.current.commands.last == .repeats(.off) }
        #expect(!app.current.commands.contains(.repeats(.track)))
    }

    // MARK: More commands

    @Test func seekingStaysInsideTheSongAndShowsAtOnce() async {
        let app = FakeSpotifyControl(clock: clock, playback: playing())
        let player = await player(app)
        await player.refresh()
        clock.advance(5)
        player.skip(by: 15)
        #expect(player.position == 30)
        player.skip(by: -60)
        #expect(player.position == 0)
        player.seek(to: 999)
        #expect(player.position == 180)
        await eventually { app.current.commands == [.seek(30), .seek(0), .seek(180)] }
    }

    @Test func turningTheVolumeSendsOnlyTheLastValue() async {
        let app = FakeSpotifyControl(clock: clock, playback: playing())
        let player = await player(app)
        await player.refresh()
        for _ in 0..<30 { player.changeVolume(by: 2) }
        #expect(player.playback?.volume == 100)
        await eventually { !app.current.commands.isEmpty }
        #expect(app.current.commands == [.volume(100)])
    }

    @Test func whatSpotifyDoesNotAllowIsNotSent() async {
        let app = FakeSpotifyControl(clock: clock, playback: playing())
        app.edit { $0.playback?.limits = [.seek, .next] }
        let player = await player(app)
        await player.refresh()
        player.next()
        player.seek(to: 50)
        player.previous()
        await eventually { app.current.commands == [.previous] }
    }

    @Test func aReadingFromBeforeACommandIsDropped() async {
        let app = FakeSpotifyControl(clock: clock, playback: playing())
        let player = await player(app)
        await player.refresh()
        async let stale: Void = player.refresh()
        await Task.yield()
        player.togglePlay()
        await stale
        #expect(player.playback?.isPlaying == false)
    }

    // MARK: Starting something

    @Test func startsAListOnThisMacWithoutTheWebAPI() async {
        let app = FakeSpotifyControl(clock: clock)
        let player = await player(app)
        await player.refresh()
        let request = SpotifyPlayRequest(uri: "spotify:track:x", context: "spotify:album:y", index: 1)
        player.play(request)
        await eventually { app.current.commands == [.play(request)] }
        #expect(!service.calls.contains { $0.hasPrefix("play(") })
    }

    @Test func aListWithoutAnAddressIsStartedByTheWebAPIOrElseSongBySong() async {
        let app = FakeSpotifyControl(clock: clock)
        let player = await player(app)
        await player.refresh()
        let request = SpotifyPlayRequest(uri: "spotify:track:x", following: ["spotify:track:y"])
        player.play(request)
        await eventually { service.calls.contains { $0.hasPrefix("play(") } }
        #expect(app.current.commands.isEmpty)
        service.edit { $0.commandFailure = .noDevice }
        player.play(request)
        await eventually { app.current.commands == [.play(request)] }
        #expect(player.feedback.problem == nil)
    }

    @Test func sayWhyNothingPlays() async {
        let app = FakeSpotifyControl(clock: clock, status: .notInstalled)
        service.edit { $0.failure = .noDevice }
        let player = await player(app)
        player.play(.init(uri: "spotify:track:x"))
        await eventually { player.feedback.problem == SpotifyError.noDevice.message() }
        #expect(app.current.launches == 0)
    }

    // MARK: Starting the app

    @Test func withNothingPlayingAnywherePlayStartsTheAppOnThisMac() async {
        let app = FakeSpotifyControl(clock: clock, status: .closed)
        let player = await player(app, signedIn: false)
        await player.refresh()
        #expect(app.current.launches == 0) // looking never starts it
        player.togglePlay()
        await eventually { player.playback?.isPlaying == true }
        #expect(app.current.launches == 1 && app.current.commands == [.resume])
        #expect(player.source == .app && player.feedback.problem == nil)
    }

    @Test func anotherDeviceThatIsInUseGetsTheSongAndTheAppStaysClosed() async {
        let app = FakeSpotifyControl(clock: clock, status: .closed)
        let player = await player(app)
        await player.refresh()
        service.edit { [self] in $0.playback = playing("phone", device: "Phone") } // started after the last look
        player.play(.init(uri: "spotify:track:x"))
        await eventually { player.source == .web }
        player.togglePlay()
        await eventually { service.calls.contains("pause") }
        #expect(app.current.launches == 0)
    }

    @Test func theAppStartsWhenTheOtherDeviceIsGone() async {
        service.edit { [self] in $0.playback = playing("phone", false, device: "Phone") }
        let app = FakeSpotifyControl(clock: clock, status: .closed)
        let player = await player(app)
        await player.refresh()
        service.edit { $0.playback = nil; $0.commandFailure = .noDevice }
        let request = SpotifyPlayRequest(uri: "spotify:track:x")
        player.play(request)
        await eventually { player.source == .app && player.playback?.isPlaying == true }
        #expect(app.current.launches == 1 && app.current.commands == [.play(request)])
        #expect(player.feedback.problem == nil)
    }

    @Test func aFreshAppIsToldAgainUntilItPlays() async {
        let app = FakeSpotifyControl(clock: clock, status: .closed)
        app.edit { $0.deafFor = 2 }
        let player = await player(app, signedIn: false)
        player.togglePlay()
        await eventually { player.playback?.isPlaying == true }
        #expect(app.current.launches == 1 && app.current.commands.count == 3)
    }

    @Test func saysSoWhenTheAppHasNothingToGoOnWith() async {
        let app = FakeSpotifyControl(clock: clock, status: .closed)
        app.edit { $0.deafFor = nil }
        let player = await player(app, signedIn: false)
        player.togglePlay()
        await eventually { player.feedback.problem?.contains("Choose a song") == true }
        #expect(app.current.launches == 1)
    }

    @Test func aFailedCommandIsTakenBack() async {
        let app = FakeSpotifyControl(clock: clock, playback: playing())
        let player = await player(app)
        await player.refresh()
        app.edit { $0.failure = .notAnswering }
        player.togglePlay()
        #expect(player.playback?.isPlaying == false)
        // Until the command is over nothing is read. Then the player reads by itself, which fails too.
        await eventually { player.feedback.problem != nil && app.current.reads == 2 }
        app.edit { $0.failure = nil }
        await player.refresh()
        await eventually { player.playback?.isPlaying == true }
    }

    @Test func runsWhileShown() async {
        let app = FakeSpotifyControl(clock: clock, playback: playing())
        let player = await player(app)
        player.start()
        await eventually { app.current.reads > 3 }
        player.stop()
        try? await Task.sleep(for: .milliseconds(30))
        let reads = app.current.reads
        try? await Task.sleep(for: .milliseconds(50))
        #expect(app.current.reads == reads)
    }
}
