import Foundation
import Testing
@testable import UnderlayCore

@Suite struct FocusTimerTests {
    private let t = Date(timeIntervalSince1970: 1_800_000_000)
    private let plan = FocusPlan()
    private func minutes(_ count: Double) -> TimeInterval { count * 60 }

    @Test func itWaitsWithAFullRound() {
        let timer = FocusTimer()
        #expect(timer.phase == .work && timer.run == .waiting)
        #expect(timer.left(at: t, plan) == minutes(25))
        #expect(!timer.isFocusing(at: t))
    }

    @Test func aRoundRunsAndIsFocusUntilItEnds() {
        var timer = FocusTimer()
        timer.start(at: t, plan)
        #expect(timer.left(at: t + 60, plan) == minutes(24))
        #expect(timer.isFocusing(at: t + 60))
        #expect(timer.update(at: t + minutes(25) - 1, plan) == nil)
        #expect(!timer.isFocusing(at: t + minutes(25)))
        #expect(timer.left(at: t + minutes(26), plan) == 0)
    }

    @Test func theBreakStartsByItselfAndTheNextRoundWaits() {
        var timer = FocusTimer()
        timer.start(at: t, plan)
        let end = t + minutes(25) + 1
        #expect(timer.update(at: end, plan) == .work)
        #expect(timer.phase == .shortBreak && timer.run == .running(until: end + minutes(5)))
        #expect(!timer.isFocusing(at: end))
        #expect(timer.update(at: end + minutes(5), plan) == .shortBreak)
        #expect(timer.phase == .work && timer.run == .waiting && timer.rounds == 1)
    }

    @Test func thePlanSaysWhatStartsByItself() {
        var other = plan
        other.startsBreaks = false
        other.startsWork = true
        var timer = FocusTimer()
        timer.start(at: t, other)
        _ = timer.update(at: t + minutes(25), other)
        #expect(timer.phase == .shortBreak && timer.run == .waiting)
        timer.start(at: t + minutes(30), other)
        _ = timer.update(at: t + minutes(35), other)
        #expect(timer.isFocusing(at: t + minutes(36)))
    }

    @Test func theFourthBreakIsLongAndThenItStartsOver() {
        var timer = FocusTimer(), now = t, phases: [FocusTimer.Phase] = []
        for _ in 0..<5 {
            timer.start(at: now, plan)
            now += timer.left(at: now, plan)
            _ = timer.update(at: now, plan)
            phases.append(timer.phase)
            now += timer.left(at: now, plan)
            _ = timer.update(at: now, plan)
        }
        #expect(phases == [.shortBreak, .shortBreak, .shortBreak, .longBreak, .shortBreak])
        #expect(timer.rounds == 1)
    }

    @Test func pausingKeepsWhatIsLeftAndEndsFocus() {
        var timer = FocusTimer()
        timer.start(at: t, plan)
        timer.pause(at: t + minutes(10))
        #expect(!timer.isFocusing(at: t + minutes(10)))
        #expect(timer.update(at: t + minutes(90), plan) == nil)
        #expect(timer.left(at: t + minutes(90), plan) == minutes(15))
        timer.start(at: t + minutes(90), plan)
        #expect(timer.run == .running(until: t + minutes(105)))
        timer.pause(at: t + minutes(106)) // over, but not noticed yet
        #expect(timer.run == .running(until: t + minutes(105)))
    }

    @Test func skippingGoesOnAtOnceAndMovesToTheNextRound() {
        var timer = FocusTimer()
        timer.start(at: t, plan)
        timer.skip(at: t + 60, plan)
        #expect(timer.phase == .shortBreak && timer.run == .running(until: t + 60 + minutes(5)) && timer.rounds == 1)
        timer.skip(at: t + 120, plan)
        #expect(timer.phase == .work && timer.isFocusing(at: t + 121) && timer.rounds == 1)
    }

    @Test func skippingGoesThroughAllRoundsAndStartsOver() {
        var timer = FocusTimer(), phases: [FocusTimer.Phase] = []
        timer.start(at: t, plan)
        for _ in 0..<8 {
            timer.skip(at: t, plan)
            phases.append(timer.phase)
        }
        #expect(phases == [.shortBreak, .work, .shortBreak, .work, .shortBreak, .work, .longBreak, .work])
        #expect(timer.rounds == 0)
    }

    @Test func endingGoesBackToTheStart() {
        var timer = FocusTimer()
        timer.start(at: t, plan)
        _ = timer.update(at: t + minutes(25), plan)
        timer.end()
        #expect(timer == FocusTimer())
    }

    @Test func afterSleepNothingStartsByItself() {
        var timer = FocusTimer()
        timer.start(at: t, plan)
        #expect(timer.update(at: t + minutes(90), plan) == .work)
        #expect(timer.phase == .shortBreak && timer.run == .waiting && timer.rounds == 1)
    }

    @Test func aPlanWithNonsenseIsBroughtIntoRange() throws {
        let data = Data(#"{"work":0,"shortBreak":-3,"longBreak":100000,"cycle":0,"startsBreaks":true,"startsWork":false}"#.utf8)
        let read = try JSONDecoder().decode(FocusPlan.self, from: data).inRange
        #expect(read.work == 1 && read.shortBreak == 1 && read.longBreak == 180 && read.cycle == 1)
    }
}

@MainActor @Suite struct FocusModelTests {
    private final class World {
        var now = Date(timeIntervalSince1970: 1_800_000_000)
        var quiet: [Bool] = [], notices: [Notice] = []
        var held = 0
    }
    private let world = World(), suite = freshSuite()

    private static var utc: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        return calendar
    }

    private func make() -> FocusModel {
        FocusModel(defaults: suite, calendar: { Self.utc }, now: { [world] in world.now },
                   setQuiet: { [world] in world.quiet.append($0); return $0 ? 0 : world.held }, notify: { [world] in world.notices.append($0) })
    }

    @Test func aRoundIsQuietAndItsEndIsAnnouncedAfterwards() {
        let model = make()
        model.toggle()
        #expect(world.quiet == [true])
        world.now += 25 * 60
        world.held = 2
        model.check()
        #expect(world.quiet == [true, false])
        #expect(world.notices.count == 1 && world.notices[0].kind == .focus)
        #expect(world.notices[0].body.contains("5 minutes") && world.notices[0].body.contains("2 alerts"))
        #expect(model.today.rounds == 1 && model.today.minutes == 25)
    }

    @Test func aSkippedRoundIsNotCountedForToday() {
        let model = make()
        model.toggle()
        model.skip()
        #expect(model.timer.rounds == 1 && model.today.rounds == 0)
    }

    @Test func pausingAndEndingLiftTheQuiet() {
        let model = make()
        model.toggle()
        model.toggle()
        #expect(world.quiet == [true, false])
        model.toggle()
        model.end()
        #expect(world.quiet == [true, false, true, false])
        #expect(world.notices.isEmpty)
    }

    @Test func aRoundThatStartsByItselfIsAnnouncedBeforeItIsQuiet() {
        let model = make()
        model.plan.startsWork = true
        model.skip() // to a break
        world.now += 5 * 60
        var quietWhenAnnounced: [Bool] = []
        let check = FocusModel(defaults: suite, calendar: { Self.utc }, now: { [world] in world.now },
                               setQuiet: { [world] in world.quiet.append($0); return 0 },
                               notify: { [world] _ in quietWhenAnnounced.append(world.quiet.last ?? false) })
        check.check()
        #expect(quietWhenAnnounced.isEmpty) // it ended before this one was made
        world.now += 25 * 60
        check.check()
        world.now += 5 * 60
        check.check()
        #expect(quietWhenAnnounced == [false, false] && world.quiet.last == true)
    }

    @Test func itGoesOnAfterARestart() {
        make().toggle()
        world.now += 10 * 60
        let model = make()
        model.check()
        #expect(model.timer.isFocusing(at: world.now) && world.quiet == [true, true])
        world.now += 15 * 60
        model.check()
        #expect(world.notices.count == 1)
    }

    @Test func whatEndedWhileUnderlayWasClosedIsNotAnnounced() {
        make().toggle()
        world.now += 3 * 3600
        let model = make()
        model.check()
        #expect(world.notices.isEmpty)
        #expect(model.timer.phase == .shortBreak && model.timer.run == .waiting && model.today.rounds == 1)
    }

    @Test func todayStartsOverEachDay() {
        let model = make()
        model.toggle()
        world.now += 25 * 60
        model.check()
        #expect(model.today.rounds == 1)
        world.now += 86_400
        #expect(model.today.rounds == 0)
        #expect(make().today.rounds == 0)
    }

    @Test func turningThePanelOffLiftsTheQuiet() {
        let model = make()
        model.toggle()
        model.shutDown()
        #expect(world.quiet == [true, false])
    }

    @Test func aChangedPlanIsSavedAndUsedForTheNextRound() {
        let model = make()
        model.plan.work = 50
        #expect(model.timer.left(at: world.now, model.plan) == 3000)
        #expect(make().plan.work == 50)
    }
}
