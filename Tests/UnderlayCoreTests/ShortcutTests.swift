import Foundation
import Testing
@testable import UnderlayCore

@Suite struct ShortcutTests {
    let standard = PanelShortcuts.standard
    let left: UInt16 = 123, right: UInt16 = 124, returnKey: UInt16 = 36

    func action(_ key: UInt16, _ modifiers: Shortcut.Modifiers = [], typing: Bool = false) -> PanelKeyAction {
        panelKeyAction(keyCode: key, modifiers: modifiers, isTyping: typing, shortcuts: standard)
    }

    @Test func titlesReadLikeMacMenus() {
        #expect(standard[.cycle].title == "⌥⌘K")
        #expect(standard[.previous].title == "←")
        #expect(standard[.nextAlways].title == "⌃⌥→")
        #expect(Shortcut(keyCode: 0, modifiers: [.command, .shift, .option, .control], keyLabel: "A").title == "⌃⌥⇧⌘A")
    }

    @Test func plainArrowsSwitchOnlyWhileNothingIsTypedIn() {
        #expect(action(left) == .switchBy(-1))
        #expect(action(right) == .switchBy(1))
        #expect(action(left, typing: true) == .none)
        #expect(action(right, typing: true) == .none)
        #expect(action(right, .shift) == .none)
    }

    @Test func theOtherPairAlwaysSwitches() {
        for typing in [false, true] {
            #expect(action(left, [.control, .option], typing: typing) == .switchBy(-1))
            #expect(action(right, [.control, .option], typing: typing) == .switchBy(1))
        }
    }

    @Test func returnStartsTyping() {
        #expect(action(returnKey) == .focus)
        #expect(action(returnKey, typing: true) == .none)
        #expect(action(returnKey, .command) == .none)
    }

    @Test func printedCharactersStartTyping() {
        for text in ["a", "Z", "é", "7", "?", "漢"] { #expect(startsTyping(text, modifiers: [])) }
        #expect(startsTyping("A", modifiers: .shift))
        #expect(startsTyping("@", modifiers: .option)) // how many keyboards type it
    }

    @Test func commandsAndKeysWithoutACharacterDoNot() {
        for text in ["", " ", "\t", "\r", "\u{1B}", "\u{7F}", "\u{F702}"] { #expect(!startsTyping(text, modifiers: [])) }
        #expect(!startsTyping("a", modifiers: .command))
        #expect(!startsTyping("a", modifiers: .control))
        #expect(!startsTyping("a", modifiers: [.command, .shift]))
    }

    @Test func otherKeysPassThrough() {
        #expect(action(0) == .none)
    }

    @Test func refusesWhatWouldGetInTheWay() {
        func problem(_ role: PanelShortcuts.Role, _ key: UInt16, _ modifiers: Shortcut.Modifiers, _ label: String) -> String? {
            standard.problem(setting: role, to: Shortcut(keyCode: key, modifiers: modifiers, keyLabel: label))
        }
        #expect(problem(.cycle, 49, [], "Space") == "Add ⌘, ⌥ or ⌃. Without one, typing would trigger it.")
        #expect(problem(.nextAlways, 49, .shift, "Space") == "Add ⌘, ⌥ or ⌃. Without one, typing would trigger it.")
        #expect(problem(.next, 49, [], "Space") == nil)
        #expect(problem(.next, 36, [], "↩") == "Return and Esc already have a use in Underlay.")
        #expect(problem(.previous, 53, [], "⎋") == "Return and Esc already have a use in Underlay.")
        #expect(problem(.next, 123, [], "←") == "Already used for “Previous panel”.")
        #expect(problem(.previousAlways, 40, [.option, .command], "K") == "Already used for “Change mode”.")
        #expect(problem(.cycle, 8, .command, "C") == "⌘C is a standard shortcut for editing.")
        #expect(problem(.cycle, 40, [.option, .command], "K") == nil) // unchanged
        #expect(problem(.cycle, 49, [.control, .command], "Space") == nil)
    }

    @Test func savedShortcutsSurviveAndDamagedOnesGiveTheStandard() {
        let suite = freshSuite()
        let settings = AppSettings(defaults: suite)
        #expect(settings.shortcuts == .standard)
        var changed = PanelShortcuts.standard
        changed[.cycle] = Shortcut(keyCode: 49, modifiers: [.control, .command], keyLabel: "Space")
        settings.shortcuts = changed
        #expect(AppSettings(defaults: suite).shortcuts == changed)
        #expect(AppSettings(defaults: suite).shortcuts[.cycle].title == "⌃⌘Space")
        suite.set(Data("nonsense".utf8), forKey: "shortcuts")
        #expect(AppSettings(defaults: suite).shortcuts == .standard)
    }

    /// What versions before the tab switcher saved.
    private func saved(cycle: String) -> Data {
        func key(_ code: Int, _ modifiers: Int, _ label: String) -> String {
            #"{"keyCode":\#(code),"modifiers":\#(modifiers),"keyLabel":"\#(label)"}"#
        }
        return Data("""
        {"cycle":\(cycle),"previous":\(key(0, 8, "A")),"next":\(key(124, 0, "→")),
         "previousAlways":\(key(123, 3, "←")),"nextAlways":\(key(124, 3, "→"))}
        """.utf8)
    }

    @Test func shortcutsSavedBeforeTheTabSwitcherStayAsTheUserChangedThem() {
        let suite = freshSuite()
        suite.set(saved(cycle: #"{"keyCode":49,"modifiers":9,"keyLabel":"Space"}"#), forKey: "shortcuts")
        let read = AppSettings(defaults: suite).shortcuts
        #expect(read[.cycle].title == "⌃⌘Space")
        #expect(read[.previous].title == "⌘A")
        #expect(read[.wheel].title == "⌥⇥")
        #expect(read[.palette].title == "⌥⇧⇥")
        #expect(read[.capture].title == "⌃⌥N")
        #expect(read[.slide].title == "⌥⌘U")
        #expect(read[.half].title == "⌥⌘\\")
    }

    @Test func theSlideOutPanelIsGlobalAndMakesWayForKeysTheUserChose() {
        #expect(PanelShortcuts.Role.global.contains(.slide))
        #expect(PanelShortcuts.standard[.slide] == Shortcut(keyCode: 32, modifiers: [.option, .command], keyLabel: "U"))
        let suite = freshSuite()
        suite.set(saved(cycle: #"{"keyCode":32,"modifiers":10,"keyLabel":"U"}"#), forKey: "shortcuts")
        let read = AppSettings(defaults: suite).shortcuts
        #expect(read[.cycle].title == "⌥⌘U")
        #expect(read[.slide].title == "⌃⌥⌘U")
    }

    @Test func frontsWholeOrHalfIsGlobalAndMakesWayForKeysTheUserChose() {
        #expect(PanelShortcuts.Role.global.contains(.half))
        // Neither macOS's, VS Code's (1.150 and its extensions, checked 2026-12-15) nor another of Underlay's.
        #expect(PanelShortcuts.standard[.half] == Shortcut(keyCode: 42, modifiers: [.option, .command], keyLabel: "\\"))
        #expect(PanelShortcuts.standard[.half].title == "⌥⌘\\")
        let others = PanelShortcuts.Role.allCases.filter { $0 != .half }
        #expect(!others.contains { PanelShortcuts.standard[$0] == PanelShortcuts.standard[.half] })
        let suite = freshSuite()
        suite.set(saved(cycle: #"{"keyCode":42,"modifiers":10,"keyLabel":"\\"}"#), forKey: "shortcuts")
        let read = AppSettings(defaults: suite).shortcuts
        #expect(read[.cycle].title == "⌥⌘\\")
        #expect(read[.half].title == "⌃⌥⌘\\")
    }

    @Test func aNewShortcutMakesWayForOneTheUserChose() {
        let suite = freshSuite()
        suite.set(saved(cycle: #"{"keyCode":48,"modifiers":2,"keyLabel":"⇥"}"#), forKey: "shortcuts")
        let read = AppSettings(defaults: suite).shortcuts
        #expect(read[.cycle].title == "⌥⇥")
        #expect(read[.wheel].title == "⌃⌥⇥")
        #expect(read[.palette].title == "⌥⇧⇥")
        #expect(read[.capture].title == "⌃⌥N")
    }

    @Test func keysWithoutAPrintedCharacterGetTheirSymbol() {
        #expect(Shortcut.label(keyCode: 40, characters: "k") == "K")
        #expect(Shortcut.label(keyCode: 124, characters: "\u{F703}") == "→")
        #expect(Shortcut.label(keyCode: 49, characters: " ") == "Space")
        #expect(Shortcut.label(keyCode: 111, characters: "\u{F70F}") == "F12")
        #expect(Shortcut.label(keyCode: 10, characters: "") == "Key 10")
    }
}
