import Foundation
import Testing
@testable import UnderlayCore

@Suite struct CommandWatchTests {
    let start = SuspendingClock().now

    @Test func longCommandsAreReportedWhenThePromptIsBack() throws {
        var watch = CommandWatch()
        #expect(watch.update(running: nil, at: start) == nil)
        #expect(watch.update(running: "make", at: start) == nil)
        #expect(watch.update(running: "make", at: start + .seconds(20)) == nil)
        let doneFound = watch.update(running: nil, at: start + .seconds(30))
        let done = try #require(doneFound)
        #expect(done.program == "make" && done.duration == .seconds(30))
        #expect(watch.update(running: nil, at: start + .seconds(31)) == nil)
    }

    @Test func shortOnesAreNot() {
        var watch = CommandWatch()
        _ = watch.update(running: "ls", at: start)
        #expect(watch.update(running: nil, at: start + .seconds(29)) == nil)
        _ = watch.update(running: "ls", at: start + .seconds(60))
        #expect(watch.update(running: nil, at: start + .seconds(70)) == nil)
    }

    @Test func oneLineWithSeveralProgramsIsOneCommand() throws {
        var watch = CommandWatch()
        _ = watch.update(running: "npm", at: start)
        _ = watch.update(running: "node", at: start + .seconds(20))
        let doneFound = watch.update(running: nil, at: start + .seconds(40))
        let done = try #require(doneFound)
        #expect(done.program == "npm" && done.duration == .seconds(40))
    }

    @Test func durations() {
        for (seconds, text) in [(30, "30 s"), (60, "1 min"), (134, "2 min 14 s"), (3600, "1 h"), (3900, "1 h 5 min"), (90061, "25 h 1 min")] {
            #expect(durationText(.seconds(seconds)) == text)
        }
        #expect(durationText(.milliseconds(30900)) == "30 s")
    }
}

@Suite struct SessionWatchTests {
    let start = Date(timeIntervalSince1970: 1000)

    /// `states` as "name:status" for running sessions, or "name:state!" for background ones.
    func sessions(_ states: String...) throws -> [ClaudeSession] {
        let entries = states.map { text in
            let parts = text.split(separator: ":").map(String.init)
            return parts[1].hasSuffix("!")
                ? #"{"id":"d\#(parts[0])","sessionId":"\#(parts[0])","name":"\#(parts[0])","cwd":"/w/site","kind":"background","state":"\#(parts[1].dropLast())"}"#
                : #"{"pid":7,"sessionId":"\#(parts[0])","name":"\#(parts[0])","cwd":"/w/site","kind":"interactive","status":"\#(parts[1])"}"#
        }
        return try ClaudeSession.list(from: Data("[\(entries.joined(separator: ","))]".utf8))
    }

    @Test func whatWasAlreadySoIsNotNews() throws {
        var watch = SessionWatch()
        #expect(watch.update(try sessions("a:waiting", "b:idle", "c:done!"), at: start).isEmpty)
        #expect(watch.update(try sessions("a:waiting", "b:idle", "c:done!"), at: start + 60).isEmpty)
    }

    @Test func aSessionThatNeedsTheUser() throws {
        var watch = SessionWatch()
        _ = watch.update(try sessions("a:busy"), at: start)
        let notices = watch.update(try sessions("a:waiting", "new:blocked!"), at: start + 5)
        #expect(Set(notices.map(\.title)) == ["“a” needs you", "“new” needs you"])
        let notice = try #require(notices.first { $0.id == "claude/a" })
        #expect(notice.kind == .claude && notice.body == "site" && notice.target == .panel(.claude, item: "a"))
        // Answered, and asking again.
        _ = watch.update(try sessions("a:busy"), at: start + 10)
        #expect(watch.update(try sessions("a:waiting"), at: start + 15).count == 1)
    }

    @Test func aSessionThatIsDone() throws {
        var watch = SessionWatch()
        _ = watch.update(try sessions("a:busy", "b:busy", "d:working!"), at: start)
        // A short answer to someone who is sitting in front of it is no news.
        #expect(watch.update(try sessions("a:idle", "b:busy", "d:working!"), at: start + 29).isEmpty)
        let notices = watch.update(try sessions("a:idle", "b:idle", "d:done!"), at: start + 30)
        #expect(Set(notices.map(\.title)) == ["“b” is done", "“d” is done"])
    }

    @Test func waitingForTheUserIsNotWorking() throws {
        var watch = SessionWatch()
        _ = watch.update(try sessions("a:busy"), at: start)
        _ = watch.update(try sessions("a:waiting"), at: start + 10)
        _ = watch.update(try sessions("a:busy"), at: start + 600)
        #expect(watch.update(try sessions("a:idle"), at: start + 610).isEmpty)
    }

    @Test func failingAndDisappearing() throws {
        var watch = SessionWatch()
        _ = watch.update(try sessions("a:working!", "b:busy"), at: start)
        let notices = watch.update(try sessions("a:failed!"), at: start + 2)
        #expect(notices.map(\.title) == ["“a” failed"])
    }
}

@Suite struct AncestorTests {
    @Test func aProcessBelongsToWhatStartedIt() {
        let own = RunningProcess(id: getpid())
        #expect(own.parent?.id == getppid())
        #expect(own.belongs(to: getpid()) && own.belongs(to: getppid()))
        #expect(!RunningProcess(id: getppid()).belongs(to: getpid()))
        #expect(RunningProcess(id: 1).parent == nil)
        #expect(!RunningProcess(id: -5).belongs(to: getpid()))
    }
}

@Suite struct SongWatchTests {
    let now = Date(timeIntervalSince1970: 1000)

    func info(_ id: String, state: String = "Playing", position: Double = 0, name: String = "Salt", artist: String = "Tram",
              album: String = "Window") -> [AnyHashable: Any] {
        ["Player State": state, "Track ID": "spotify:track:\(id)", "Name": name, "Artist": artist, "Album": album,
         "Playback Position": position]
    }

    @Test func anotherSong() throws {
        var watch = SongWatch()
        _ = watch.update(info("1", position: 60), now: now)
        let noticeFound = watch.update(info("2", name: "Glow"), now: now)
        let notice = try #require(noticeFound)
        #expect(notice.title == "Glow" && notice.body == "Tram · Window" && notice.kind == .spotify)
        #expect(notice.target == .panel(.spotify, item: nil))
    }

    @Test func pausingIsNoNewSong() {
        var watch = SongWatch()
        _ = watch.update(info("1", position: 60), now: now)
        #expect(watch.update(info("1", state: "Paused", position: 70), now: now) == nil)
        #expect(watch.update(info("1", position: 70), now: now) == nil)
        // Chosen while paused: it counts when it plays.
        #expect(watch.update(info("2", state: "Paused"), now: now) == nil)
        #expect(watch.update(info("2"), now: now) != nil)
    }

    @Test func theFirstOneOnlyFromItsStart() {
        var middle = SongWatch()
        #expect(middle.update(info("1", position: 60), now: now) == nil)
        var beginning = SongWatch()
        #expect(beginning.update(info("1", position: 0.4), now: now) != nil)
    }

    @Test func unnamedOnesAreLeftOut() {
        var watch = SongWatch()
        #expect(watch.update(["Player State": "Stopped"], now: now) == nil)
        #expect(watch.update(info("1", name: ""), now: now) == nil)
        #expect(watch.update(info("2", artist: "", album: "Window"), now: now)?.body == "Window")
    }
}
