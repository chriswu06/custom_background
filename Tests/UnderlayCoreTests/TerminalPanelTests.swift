import Testing
@testable import UnderlayCore

@Suite struct TabListTests {
    func list(_ ids: Int..., selected: Int? = nil) -> TabList<Int> {
        var list = TabList<Int>()
        ids.forEach { list.add($0) }
        if let selected { list.select(selected) }
        return list
    }

    @Test func aNewTabIsLastAndSelected() {
        let tabs = list(1, 2, 3)
        #expect(tabs.ids == [1, 2, 3])
        #expect(tabs.selected == 3)
    }

    @Test func closingTheSelectedTabGoesToTheOneThatTakesItsPlace() {
        var tabs = list(1, 2, 3, selected: 2)
        tabs.close(2)
        #expect(tabs.selected == 3)
        tabs.close(3)
        #expect(tabs.selected == 1)
        tabs.close(1)
        #expect(tabs.selected == nil)
        #expect(tabs.ids.isEmpty)
    }

    @Test func closingAnotherTabKeepsTheSelection() {
        var tabs = list(1, 2, 3, selected: 3)
        tabs.close(1)
        tabs.close(99)
        #expect(tabs.selected == 3)
        #expect(tabs.ids == [2, 3])
    }

    @Test func steppingWrapsAround() {
        var tabs = list(1, 2, 3)
        tabs.step(1)
        #expect(tabs.selected == 1)
        tabs.step(-1)
        #expect(tabs.selected == 3)
        var none = TabList<Int>()
        none.step(1)
        #expect(none.selected == nil)
    }

    @Test func numbersThatDontExistDoNothing() {
        var tabs = list(1, 2, 3)
        tabs.select(number: 1)
        #expect(tabs.selected == 1)
        tabs.select(number: 4)
        tabs.select(number: 0)
        tabs.select(99)
        #expect(tabs.selected == 1)
    }
}

@Suite struct TerminalKeyTests {
    @Test(arguments: [("t", TerminalKey.newTab), ("w", .closeTab), ("1", .tab(1)), ("9", .tab(9)), ("k", .clear),
                      ("+", .biggerText), ("=", .biggerText), ("-", .smallerText), ("0", .standardText)])
    func withCommand(character: String, key: TerminalKey) {
        #expect(TerminalKey(characters: character, modifiers: .command) == key)
    }

    @Test func shiftMovesBetweenTabs() {
        // Shift is already in the character on most keyboards.
        #expect(TerminalKey(characters: "{", modifiers: [.command, .shift]) == .previousTab)
        #expect(TerminalKey(characters: "]", modifiers: [.command, .shift]) == .nextTab)
        #expect(TerminalKey(characters: "+", modifiers: [.command, .shift]) == .biggerText)
        // Digits need Shift on a French keyboard.
        #expect(TerminalKey(characters: "2", modifiers: [.command, .shift]) == .tab(2))
    }

    @Test func everythingElseBelongsToTheProgram() {
        #expect(TerminalKey(characters: "t", modifiers: []) == nil)
        #expect(TerminalKey(characters: "t", modifiers: [.command, .option]) == nil)
        #expect(TerminalKey(characters: "T", modifiers: [.command, .shift]) == nil)
        #expect(TerminalKey(characters: "w", modifiers: .control) == nil)
        #expect(TerminalKey(characters: "[", modifiers: .command) == nil)
        #expect(TerminalKey(characters: "c", modifiers: .command) == nil)
        #expect(TerminalKey(characters: "", modifiers: .command) == nil)
    }
}

@Suite struct TerminalWorkTests {
    @Test func theSentenceCountsTheTabs() {
        #expect(terminalWork(running: []) == nil)
        #expect(terminalWork(running: ["make"]) == "“make” is still running in a terminal tab.")
        #expect(terminalWork(running: ["make", "vim"]) == "2 terminal tabs are still running.")
    }
}
