import Foundation
import Testing
@testable import UnderlayCore

@Suite struct ClayTests {
    private let noon = Date(timeIntervalSince1970: 1_800_000_000) // 2027-01-15 08:00 UTC
    private var utc: Calendar { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "UTC")!; return c }

    @Test func theUsersFileComesBeforeTheAppsOwn() {
        let drop = URL(filePath: "/drop/", directoryHint: .isDirectory), bundled = URL(filePath: "/app/clay.riv")
        #expect(ClayRive.file(in: drop, bundled: bundled, exists: { _ in true })?.path() == "/drop/clay.riv")
        #expect(ClayRive.file(in: drop, bundled: bundled, exists: { $0 == bundled }) == bundled)
        #expect(ClayRive.file(in: drop, bundled: bundled, exists: { _ in false }) == nil)
        #expect(ClayRive.file(in: drop, bundled: nil, exists: { $0 != bundled }) != nil)
        // With Clay's folder off, only the app's own.
        #expect(ClayRive.file(in: nil, bundled: bundled, exists: { _ in true }) == bundled)
        #expect(ClayRive.file(in: nil, bundled: nil, exists: { _ in true }) == nil)
    }

    @Test func clayFolderIsOnUntilTurnedOff() {
        let suite = freshSuite()
        let settings = AppSettings(defaults: suite)
        #expect(settings.clayFolder)
        settings.clayFolder = false
        #expect(AppSettings(defaults: suite).clayFolder == false)
    }

    @Test func refusesLinksAndHugeFiles() {
        #expect(ClayRive.refusal(isLink: false, size: 3_000_000) == nil)
        #expect(ClayRive.refusal(isLink: true, size: 10) != nil)
        #expect(ClayRive.refusal(isLink: false, size: ClayRive.largestFile + 1) != nil)
    }

    @Test func seasonsHaveFixedNumbers() {
        #expect([Season.spring, .summer, .fall, .winter].map(ClayRive.number(for:)) == [0, 1, 2, 3])
        #expect([Season.spring, .summer, .fall, .winter].map(ClayRive.name(for:)) == ["spring", "summer", "fall", "winter"])
        #expect(ClayRive.Property.triggers == ["blink", "glasses", "peek", "stretch", "yawn"])
    }

    @Test func glassOnTheDesktopOnlyByDefault() {
        #expect(ClayStyle.shown.isGlass(inFront: false) == true)
        #expect(ClayStyle.shown.isGlass(inFront: true) == false)
        // The styles of earlier builds count as shown.
        #expect(ClayStyle(rawValue: "solid") == nil)
        #expect(ClayStyle(rawValue: "mixed") == .shown)
        #expect(ClayStyle.off.isGlass(inFront: true) == nil)
    }

    @Test func noIdleTwiceInARow() {
        var director = ClayDirector(seed: 7)
        var previous: ClayIdle?
        for minute in 0..<500 {
            let idle = director.pickIdle(at: noon + Double(minute) * 60, calendar: utc)
            #expect(idle != previous)
            previous = idle
        }
    }

    @Test func bigIdlesWaitTheirTurn() {
        var director = ClayDirector(seed: 3)
        var stretches: [Date] = [], yawns: [Date] = []
        for step in 0..<2000 {
            let at = noon + Double(step) * 40
            switch director.pickIdle(at: at, calendar: utc) {
            case .stretch: stretches.append(at)
            case .yawn: yawns.append(at)
            default: break
            }
        }
        #expect(!stretches.isEmpty && !yawns.isEmpty)
        #expect(zip(stretches, stretches.dropFirst()).allSatisfy { $1.timeIntervalSince($0) >= 600 })
        #expect(zip(yawns, yawns.dropFirst()).allSatisfy { $1.timeIntervalSince($0) >= 300 })
    }

    @Test func yawnsMostlyInTheEvening() {
        func yawns(atHour hour: Int) -> Int {
            var director = ClayDirector(seed: 11)
            let start = utc.date(bySettingHour: hour, minute: 0, second: 0, of: noon)!
            // Two days apart: the same hour each time, and past every cooldown, so that only the weights count.
            return (0..<400).filter { director.pickIdle(at: start + Double($0) * 2 * 86_400, calendar: utc) == .yawn }.count
        }
        #expect(yawns(atHour: 22) > 2 * yawns(atHour: 11))
    }

    @Test func blinksAndIdlesStayInTheirRanges() {
        var director = ClayDirector(seed: 5)
        var doubles = 0
        for _ in 0..<1000 {
            let blink = director.nextBlink()
            #expect(ClayDirector.blinkGap.contains(blink.after))
            if blink.isDouble { doubles += 1 }
            #expect(ClayDirector.idleGap.contains(director.nextIdleGap()))
        }
        #expect((80...220).contains(doubles))
    }

    @Test func sameSeedSameClay() {
        var a = ClayDirector(seed: 42), b = ClayDirector(seed: 42)
        #expect((0..<50).map { _ in a.nextIdleGap() } == (0..<50).map { _ in b.nextIdleGap() })
    }

    @Test func dozingAndComingBack() {
        #expect(!ClayDirector.isDozing(secondsSinceInput: 299))
        #expect(ClayDirector.isDozing(secondsSinceInput: 300))
        #expect(ClayDirector.greeting(afterAway: 5) == nil)
        #expect(ClayDirector.greeting(afterAway: 120) == .peek)
    }
}
