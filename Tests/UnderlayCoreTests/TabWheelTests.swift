import Foundation
import Testing
@testable import UnderlayCore

@Suite struct TabWheelTests {
    private let row = PanelID.allCases
    private var firstEight: [PanelID] { Array(row.prefix(8)) }

    private func started(_ ranking: [PanelID]? = nil) -> TabWheel {
        var wheel = TabWheel()
        wheel.update(ranking: ranking ?? row, today: "2026-12-13")
        return wheel
    }

    @Test func itStartsWithTheFirstEightOfTheRow() {
        #expect(started().tabs == firstEight)
        #expect(started().pinned.isEmpty)
    }

    @Test func theChoiceChangesAtMostOnceADay() {
        var wheel = started()
        let ranking = [PanelID.spotify] + row.filter { $0 != .spotify }
        wheel.update(ranking: ranking, today: "2026-12-13")
        #expect(wheel.tabs == firstEight)
        wheel.update(ranking: ranking, today: "2026-12-14")
        #expect(wheel.tabs.contains(.spotify))
    }

    @Test func aTabThatStaysKeepsItsSliceAndANewOneTakesTheSliceOfTheOneThatLeft() {
        var wheel = started()
        // The order of the others is turned around too, which must not move them.
        let ranking = [PanelID.spotify] + [.calls, .messages, .terminal, .calculator, .notes, .journal, .calendar, .apps]
        wheel.update(ranking: ranking + row.filter { !ranking.contains($0) }, today: "2026-12-14")
        #expect(wheel.tabs == [.calendar, .journal, .spotify, .notes, .calculator, .terminal, .messages, .calls])
    }

    @Test func aPinnedTabStaysHoweverLittleItIsUsed() {
        var wheel = started()
        wheel.pin(.apps, ranking: row)
        wheel.update(ranking: row.reversed(), today: "2026-12-14")
        #expect(wheel.tabs[2] == .apps)
        #expect(wheel.pinned == [.apps])
        #expect(Set(wheel.tabs) == Set(row.reversed().prefix(7) + [.apps]))
    }

    @Test func pinningATabThatIsNotThereReplacesTheLeastUsedOneWithoutAPin() {
        var wheel = started()
        wheel.pin(.calls, ranking: row)
        wheel.pin(.spotify, ranking: row)
        #expect(wheel.tabs == [.calendar, .journal, .apps, .notes, .calculator, .terminal, .spotify, .calls])
        wheel.update(ranking: row, today: "2026-12-13")
        #expect(wheel.tabs[6] == .spotify)
    }

    @Test func aTabThatWasLetGoStaysUntilTheNextChoice() {
        var wheel = started()
        wheel.pin(.spotify, ranking: row)
        wheel.unpin(.spotify)
        wheel.update(ranking: row, today: "2026-12-13")
        #expect(wheel.tabs.contains(.spotify))
        wheel.update(ranking: row, today: "2026-12-14")
        #expect(!wheel.tabs.contains(.spotify))
    }

    @Test func aRemovedTabMakesRoomAtOnceAndDoesNotComeBackByItself() {
        var wheel = started()
        wheel.remove(.calendar)
        wheel.update(ranking: row, today: "2026-12-13")
        #expect(wheel.tabs == [.gmail, .journal, .apps, .notes, .calculator, .terminal, .messages, .calls])
        wheel.update(ranking: row, today: "2026-12-20")
        #expect(!wheel.tabs.contains(.calendar))
        wheel.pin(.calendar, ranking: row)
        wheel.update(ranking: row.reversed(), today: "2026-12-21")
        #expect(wheel.tabs.contains(.calendar))
    }

    @Test func withEightPinsANewOneTakesTheSliceOfTheOneItReplaces() {
        var wheel = started()
        firstEight.forEach { wheel.pin($0, ranking: row) }
        #expect(wheel.isFull)
        wheel.pin(.spotify, ranking: row)
        #expect(wheel.tabs == firstEight) // Which one to replace was not said.
        wheel.pin(.spotify, inPlaceOf: .notes, ranking: row)
        wheel.update(ranking: row, today: "2026-12-14")
        #expect(wheel.tabs == [.calendar, .journal, .apps, .spotify, .calculator, .terminal, .messages, .calls])
        #expect(wheel.isFull)
    }

    @Test func aPinnedTabThatIsTurnedOffGetsItsSliceBack() {
        var wheel = started()
        wheel.pin(.journal, ranking: row)
        let without = row.filter { $0 != .journal }
        wheel.update(ranking: without, today: "2026-12-13")
        #expect(wheel.tabs[1] == .gmail && wheel.tabs.count == 8)
        #expect(wheel.pinned == [.journal])
        // The one in its place can get a pin, but in another slice.
        wheel.pin(.gmail, ranking: without)
        wheel.update(ranking: without, today: "2026-12-14")
        #expect(wheel.tabs.count == 8 && Set(wheel.tabs).count == 8)
        wheel.update(ranking: row, today: "2026-12-14")
        #expect(wheel.tabs[1] == .journal)
        #expect(wheel.tabs.contains(.gmail) && Set(wheel.tabs).count == 8)
    }

    @Test func withFewerThanEightTabsThereAreFewerSlices() {
        var wheel = started([.calendar, .notes, .apps])
        #expect(wheel.tabs == [.calendar, .notes, .apps])
        wheel.remove(.notes)
        wheel.update(ranking: [.calendar, .notes, .apps], today: "2026-12-13")
        #expect(wheel.tabs == [.calendar, .apps])
        wheel.update(ranking: row, today: "2026-12-13") // the others were turned on
        #expect(wheel.tabs.count == 8 && !wheel.tabs.contains(.notes))
    }

    @Test func swappingMovesThePinsToo() {
        var wheel = started()
        wheel.pin(.calendar, ranking: row)
        wheel.swap(.calendar, .notes)
        wheel.update(ranking: row, today: "2026-12-14")
        #expect(wheel.tabs == [.notes, .journal, .apps, .calendar, .calculator, .terminal, .messages, .calls])
        #expect(wheel.pinned == [.calendar])
        wheel.swap(.calendar, .spotify) // not on the wheel
        #expect(wheel.tabs[3] == .calendar)
    }

    @Test func itIsSavedAndIgnoresNamesItDoesNotKnow() {
        let suite = freshSuite()
        var wheel = started()
        wheel.pin(.notes, ranking: row)
        wheel.remove(.calls)
        wheel.update(ranking: row, today: "2026-12-13")
        AppSettings(defaults: suite).tabWheel = wheel
        #expect(AppSettings(defaults: suite).tabWheel == wheel)
        suite.set(Data(#"{"slots":["fax","notes",null],"pins":["fax","notes"],"removed":["fax","calls"]}"#.utf8), forKey: "tabWheel")
        var read = AppSettings(defaults: suite).tabWheel
        #expect(read.tabs == [.notes] && read.pinned == [.notes])
        read.update(ranking: row, today: "2026-12-13")
        #expect(read.tabs.count == 8 && read.tabs[1] == .notes && !read.tabs.contains(.calls))
        suite.set(Data("nonsense".utf8), forKey: "tabWheel")
        #expect(AppSettings(defaults: suite).tabWheel == TabWheel())
    }
}

@Suite struct TabUsageTests {
    private let start = Date(timeIntervalSince1970: 1_800_000_000)
    private let day = 86_400.0

    @Test func withoutVisitsTheRowDecides() {
        #expect(TabUsage().mostUsed(of: [.notes, .calendar, .apps]) == [.notes, .calendar, .apps])
        #expect(TabUsage().lastUsed(of: [.notes, .calendar, .apps]) == [.notes, .calendar, .apps])
    }

    @Test func moreVisitsComeFirst() {
        var usage = TabUsage()
        for id in [PanelID.apps, .apps, .notes] { usage.visit(id, at: start) }
        #expect(usage.mostUsed(of: [.calendar, .notes, .apps]) == [.apps, .notes, .calendar])
        #expect(usage.lastUsed(of: [.calendar, .notes, .apps]) == [.notes, .apps, .calendar])
    }

    @Test func recentWeeksCountMore() {
        var usage = TabUsage()
        for _ in 0..<5 { usage.visit(.apps, at: start) }
        for _ in 0..<2 { usage.visit(.notes, at: start + 6 * 7 * day) }
        #expect(usage.mostUsed(of: [.apps, .notes]) == [.notes, .apps])
    }

    @Test func aClockSetBackDoesNotCountForMore() {
        var usage = TabUsage()
        usage.visit(.apps, at: start)
        usage.visit(.apps, at: start)
        usage.visit(.notes, at: start - 365 * day)
        #expect(usage.mostUsed(of: [.notes, .apps]) == [.apps, .notes])
    }

    @Test func itIsSaved() {
        let suite = freshSuite()
        var usage = TabUsage()
        usage.visit(.spotify, at: start)
        AppSettings(defaults: suite).tabUsage = usage
        #expect(AppSettings(defaults: suite).tabUsage == usage)
        suite.set(Data("nonsense".utf8), forKey: "tabUsage")
        #expect(AppSettings(defaults: suite).tabUsage == TabUsage())
    }
}

@MainActor @Suite struct TabFavoritesTests {
    private let suite = freshSuite()
    private final class Clock { var now = Date(timeIntervalSince1970: 1_800_000_000) }
    private let clock = Clock()

    private func make(_ row: [PanelID] = PanelID.allCases) -> TabFavorites {
        TabFavorites(settings: AppSettings(defaults: suite), row: row, now: { [clock] in clock.now })
    }

    @Test func visitsShowOnTheWheelTheNextDayAndInThePaletteAtOnce() {
        let favorites = make()
        favorites.visit(.spotify)
        favorites.refresh()
        #expect(!favorites.wheel.tabs.contains(.spotify))
        #expect(favorites.paletteTabs.first == .spotify)
        clock.now += 86_400
        favorites.refresh()
        #expect(favorites.wheel.tabs.contains(.spotify))
        #expect(make().wheel == favorites.wheel)
    }

    @Test func tabsThatAreTurnedOffAreInNeither() {
        let favorites = make()
        favorites.use(row: [.calendar, .notes])
        #expect(favorites.wheel.tabs == [.calendar, .notes])
        #expect(favorites.paletteTabs == [.calendar, .notes])
    }

    @Test func changesByTheUserTakeEffectAtOnceAndLast() {
        let favorites = make()
        favorites.add(.spotify)
        favorites.remove(.journal)
        favorites.swap(.calendar, .notes)
        favorites.togglePin(.terminal)
        #expect(favorites.isPinned(.spotify) && favorites.isPinned(.terminal))
        #expect(favorites.wheel.tabs.first == .notes && !favorites.wheel.tabs.contains(.journal) && favorites.wheel.tabs.count == 8)
        favorites.togglePin(.terminal)
        #expect(!favorites.isPinned(.terminal) && favorites.wheel.tabs.contains(.terminal))
        #expect(make().wheel == favorites.wheel)
    }
}

@Suite struct TabPaletteTests {
    private let tabs: [PanelID] = [.notes, .terminal, .calendar, .vscode, .clipboard, .claude]

    @Test func itStartsWithTheTabUsedLast() {
        let palette = TabPalette(tabs: tabs, current: nil)
        #expect(palette.results == tabs)
        #expect(palette.choice == .notes)
    }

    @Test func inFrontItStartsWithTheTabBeforeTheOneOnScreen() {
        let palette = TabPalette(tabs: tabs, current: .terminal)
        #expect(palette.results == [.terminal, .notes, .calendar, .vscode, .clipboard, .claude])
        #expect(palette.choice == .notes)
        #expect(TabPalette(tabs: [.calendar], current: .calendar).choice == .calendar)
    }

    @Test func aMatchAtTheStartOfAWordComesFirst() {
        var palette = TabPalette(tabs: [.calls, .clipboard, .vscode, .claude], current: nil)
        palette.query = "c"
        #expect(palette.results == [.calls, .clipboard, .claude, .vscode])
        palette.query = "code"
        #expect(palette.choice == .vscode)
        palette.query = "zzz"
        #expect(palette.results.isEmpty && palette.choice == nil)
        palette.query = ""
        #expect(palette.choice == .calls)
    }

    @Test func theArrowsGoAround() {
        var palette = TabPalette(tabs: tabs, current: nil)
        palette.move(by: -1)
        #expect(palette.choice == .claude)
        palette.move(by: 1)
        #expect(palette.choice == .notes)
        palette.query = "zzz"
        palette.move(by: 1)
        #expect(palette.choice == nil)
    }

    @Test func typingGoesBackToTheBestMatch() {
        var palette = TabPalette(tabs: tabs, current: nil)
        palette.move(by: 3)
        palette.query = "cl"
        #expect(palette.choice == .clipboard)
    }
}

@Suite struct TabWheelLayoutTests {
    private let layout = TabWheelLayout(count: 8)

    private func point(_ degrees: Double, _ distance: CGFloat) -> CGPoint {
        CGPoint(x: distance * sin(degrees * .pi / 180), y: -distance * cos(degrees * .pi / 180))
    }

    @Test func theFirstSliceIsAtTheTopAndTheOthersFollowClockwise() {
        for index in 0..<8 { #expect(layout.slice(at: point(Double(index) * 45, 100)) == index) }
        #expect(layout.slice(at: point(-22, 100)) == 0)
        #expect(layout.slice(at: point(-23, 100)) == 7)
        #expect(layout.slice(at: point(23, 100)) == 1)
    }

    @Test func theMiddleBelongsToNone() {
        #expect(layout.slice(at: .zero) == nil)
        #expect(layout.slice(at: point(90, TabWheelLayout.middle / 2 - 1), reachesOut: true) == nil)
    }

    @Test func beyondTheRimCountsOnlyWhileTheKeysAreHeld() {
        let far = point(90, 900)
        #expect(layout.slice(at: far) == nil)
        #expect(layout.slice(at: far, reachesOut: true) == 2)
    }

    @Test func fewerSlicesAreWider() {
        #expect(TabWheelLayout(count: 0).slice(at: point(0, 100)) == nil)
        #expect(TabWheelLayout(count: 1).slice(at: point(180, 100)) == 0)
        #expect(TabWheelLayout(count: 3).slice(at: point(120, 100)) == 1)
    }

    @Test func theNamesAreInTheMiddleOfTheirSlices() {
        for count in 1...8 {
            let layout = TabWheelLayout(count: count)
            for index in 0..<count { #expect(layout.slice(at: layout.center(of: index)) == index) }
        }
    }

    @Test func aReleaseChoosesOnlyAfterMovingAndNotAfterAShortTap() {
        var hold = WheelHold(at: CGPoint(x: 100, y: 100), time: 10)
        #expect(!hold.chooses(at: 11)) // the pointer rested, maybe on a slice
        hold.move(to: CGPoint(x: 103, y: 100))
        #expect(!hold.chooses(at: 11))
        hold.move(to: CGPoint(x: 160, y: 100))
        #expect(!hold.chooses(at: 10.1))
        #expect(hold.chooses(at: 10.4))
        hold.move(to: CGPoint(x: 100, y: 100)) // and back
        #expect(hold.chooses(at: 10.4))
    }

    // The wheel is in the middle of the screen. Screen points have y going up.
    private let center = CGPoint(x: 1000, y: 500)

    private func held(from start: CGPoint, to end: CGPoint) -> Int? {
        var hold = WheelHold(at: start, time: 0)
        hold.move(to: end)
        return hold.slice(of: layout, around: center)
    }

    @Test func onTheWheelTheSliceUnderThePointerCounts() {
        #expect(held(from: CGPoint(x: 200, y: 500), to: CGPoint(x: 1000, y: 600)) == 0)
        #expect(held(from: CGPoint(x: 200, y: 500), to: CGPoint(x: 900, y: 500)) == 6) // moved right, onto the left slice
        #expect(held(from: CGPoint(x: 1000, y: 500), to: CGPoint(x: 1100, y: 500)) == 2)
        #expect(held(from: CGPoint(x: 200, y: 500), to: CGPoint(x: 1000, y: 510)) == nil) // the middle
    }

    @Test func besideTheWheelTheSliceThePointerIsTowardCounts() {
        // Where the pointer is, seen from the middle of the wheel, wherever it started (2026-12-14: the direction it moved didn't follow it).
        #expect(held(from: CGPoint(x: 200, y: 200), to: CGPoint(x: 300, y: 200)) == 5)
        #expect(held(from: CGPoint(x: 1900, y: 900), to: CGPoint(x: 1800, y: 1000)) == 1)
        #expect(held(from: CGPoint(x: 1000, y: 500), to: CGPoint(x: 1000, y: 900)) == 0)
        #expect(held(from: CGPoint(x: 900, y: 120), to: CGPoint(x: 1000, y: 100)) == 4)
        #expect(held(from: CGPoint(x: 1900, y: 520), to: CGPoint(x: 1900, y: 500)) == 2)
        #expect(held(from: CGPoint(x: 200, y: 520), to: CGPoint(x: 100, y: 500)) == 6)
    }

    @Test func aPointerThatRestsOnASliceChoosesNothing() {
        #expect(held(from: CGPoint(x: 1100, y: 500), to: CGPoint(x: 1104, y: 500)) == nil)
        #expect(held(from: CGPoint(x: 1100, y: 500), to: CGPoint(x: 1115, y: 500)) == 2)
    }

    @Test func theNumberKeysWorkOnEveryKeyboardLayout() {
        let row: [UInt16] = [18, 19, 20, 21, 23, 22, 26, 28], pad: [UInt16] = [83, 84, 85, 86, 87, 88, 89, 91]
        #expect(row.map(wheelNumber) == [1, 2, 3, 4, 5, 6, 7, 8])
        #expect(pad.map(wheelNumber) == [1, 2, 3, 4, 5, 6, 7, 8])
        #expect(wheelNumber(keyCode: 25) == nil) // 9
        #expect(wheelNumber(keyCode: 0) == nil)
    }
}
