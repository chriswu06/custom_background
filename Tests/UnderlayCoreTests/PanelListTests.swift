import Foundation
import Testing
@testable import UnderlayCore

@Suite struct PanelListTests {
    let all = Set(PanelID.allCases)

    @Test func inANarrowWindowTheLastTabsGoIntoAMenu() {
        let list = PanelList(order: [.calendar, .notes, .apps, .terminal, .spotify], disabled: Set(PanelID.allCases).subtracting([.calendar, .notes, .apps, .terminal, .spotify]), built: Set(PanelID.allCases))
        #expect(list.row(slots: 5, current: .spotify) == TabRow(shown: list.ids, more: []))
        // One slot is for the menu.
        #expect(list.row(slots: 4, current: .notes) == TabRow(shown: [.calendar, .notes, .apps], more: [.terminal, .spotify]))
        // The tab on screen is always in the row.
        #expect(list.row(slots: 4, current: .spotify) == TabRow(shown: [.calendar, .notes, .spotify], more: [.apps, .terminal]))
        #expect(list.row(slots: -3, current: .apps) == TabRow(shown: [.apps], more: [.calendar, .notes, .terminal, .spotify]))
    }

    @Test func theDefaultOrderStartsWithTheCalendar() {
        let list = PanelList(order: [], disabled: [], built: all)
        #expect(list.ids == [.calendar, .messages, .terminal, .vscode, .spotify, .gmail, .claude, .browser, .drive, .github, .slack, .files, .apps, .notes, .clock, .calls, .maps, .weather, .photos, .clipboard, .calculator, .journal, .focus, .habits, .news, .screenTime, .controls, .mold])
    }

    @Test func panelsMissingFromASavedOrderComeLast() {
        // A panel added by an update is not in the order the user saved before it.
        let list = PanelList(order: [.terminal, .calendar, .terminal], disabled: [], built: [.calendar, .apps, .terminal, .notes])
        #expect(list.ids == [.terminal, .calendar, .apps, .notes])
    }

    @Test func offAndUnbuiltPanelsAreLeftOutButNeverTheCalendar() {
        let list = PanelList(order: [], disabled: [.calendar, .apps], built: [.calendar, .apps, .terminal])
        #expect(list.ids == [.calendar, .terminal])
    }

    @Test func switchingWrapsAroundBothWays() {
        let list = PanelList(order: [], disabled: [], built: [.calendar, .apps, .terminal])
        #expect(list.id(1, from: .calendar) == .terminal)
        #expect(list.id(1, from: .apps) == .calendar)
        #expect(list.id(-1, from: .calendar) == .apps)
    }

    @Test func moldIsOutsideTheRowOfTabs() {
        let list = PanelList(order: [.calendar, .mold, .notes, .apps], disabled: Set(PanelID.allCases).subtracting([.calendar, .mold, .notes, .apps]), built: all)
        #expect(list.ids.contains(.mold))
        #expect(list.tabs == [.calendar, .notes, .apps])
        #expect(list.row(slots: 8, current: .mold) == TabRow(shown: [.calendar, .notes, .apps], more: []))
        // Mold on screen takes no place from the tabs.
        #expect(list.row(slots: 2, current: .mold) == TabRow(shown: [.calendar], more: [.notes, .apps]))
        // ← and → pass it by, and from Mold they go to the ends of the row.
        #expect(list.id(1, from: .calendar) == .notes)
        #expect(list.id(1, from: .mold) == .calendar)
        #expect(list.id(-1, from: .mold) == .apps)
    }

    @Test func aPanelThatIsGoneFallsBackToTheCalendar() {
        let list = PanelList(order: [], disabled: [.apps], built: [.calendar, .apps, .terminal])
        #expect(list.resolve(.terminal) == .terminal)
        #expect(list.resolve(.apps) == .calendar)
        #expect(list.resolve(.claude) == .calendar)
        #expect(list.resolve(nil) == .calendar)
        #expect(list.id(1, from: .apps) == .terminal) // counted from the calendar
    }

    @Test func settingsKeepTheListAndIgnoreUnknownNames() {
        let suite = freshSuite()
        let a = AppSettings(defaults: suite)
        #expect(a.panelOrder.isEmpty && a.disabledPanels.isEmpty && a.lastPanel == nil)
        a.panelOrder = [.claude, .calendar]
        a.disabledPanels = [.spotify]
        a.lastPanel = .claude
        let b = AppSettings(defaults: suite)
        #expect(b.panelOrder == [.claude, .calendar])
        #expect(b.disabledPanels == [.spotify])
        #expect(b.lastPanel == .claude)
        suite.set(["claude", "fax", "calendar"], forKey: "panelOrder")
        suite.set("fax", forKey: "lastPanel")
        #expect(b.panelOrder == [.claude, .calendar])
        #expect(b.lastPanel == nil)
    }

    // MARK: What the background shows

    private let everyPanel = PanelList(order: [], disabled: [], built: Set(PanelID.allCases))

    @Test func theBackgroundIsTheCalendarUnlessTheUserWantsTheLastTab() {
        #expect(everyPanel.background(after: .notes, shows: .calendar) == .calendar)
        #expect(everyPanel.background(after: .notes, shows: .lastTab) == .notes)
        #expect(everyPanel.background(after: .spotify, shows: .lastTab) == .spotify)
        #expect(everyPanel.background(after: nil, shows: .lastTab) == .calendar)
    }

    @Test(arguments: [PanelID.habits, .screenTime, .browser, .maps, .github])
    func theseTabsStayInTranslucentToo(_ id: PanelID) {
        #expect(everyPanel.background(after: id, shows: .lastTab) == id)
    }

    @Test(arguments: [PanelID.gmail, .slack, .drive, .news, .terminal, .messages, .calls, .files, .clipboard, .vscode, .claude, .photos, .journal, .apps, .calculator])
    func busyAndPrivateTabsFallBackToTheCalendar(_ id: PanelID) {
        #expect(everyPanel.background(after: id, shows: .lastTab) == .calendar)
    }

    @Test func aCalmTabThatIsTurnedOffFallsBackToo() {
        let list = PanelList(order: [], disabled: [.notes], built: Set(PanelID.allCases))
        #expect(list.background(after: .notes, shows: .lastTab) == .calendar)
    }
}
