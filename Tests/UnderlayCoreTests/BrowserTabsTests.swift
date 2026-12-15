import Foundation
import Testing
@testable import UnderlayCore

struct BrowserTabsTests {
    @Test func aNewTabGoesRightAfterTheChosenOne() {
        var tabs = TabOrder<Int>()
        tabs.add(1)
        tabs.add(2)
        tabs.select(1)
        tabs.add(3)
        #expect(tabs.ids == [1, 3, 2])
        #expect(tabs.selected == 3)
    }

    @Test func closingTheChosenTabChoosesItsRightNeighborOrElseItsLeft() {
        var tabs = TabOrder<Int>()
        [1, 2, 3].forEach { tabs.add($0) }
        tabs.select(2)
        tabs.remove(2)
        #expect(tabs.selected == 3)
        tabs.remove(3)
        #expect(tabs.selected == 1)
        tabs.remove(1)
        #expect(tabs.selected == nil)
        #expect(tabs.ids.isEmpty)
    }

    @Test func closingAnotherTabKeepsTheChoice() {
        var tabs = TabOrder<Int>()
        [1, 2, 3].forEach { tabs.add($0) }
        tabs.remove(1)
        #expect(tabs.selected == 3)
    }

    @Test func numbersChooseByPlaceAndNineIsTheLast() {
        var tabs = TabOrder<Int>()
        [10, 20, 30].forEach { tabs.add($0) }
        #expect(tabs.id(forNumber: 1) == 10)
        #expect(tabs.id(forNumber: 3) == 30)
        #expect(tabs.id(forNumber: 4) == nil)
        #expect(tabs.id(forNumber: 9) == 30)
        #expect(tabs.id(forNumber: 0) == nil)
    }

    @Test func neighborsWrapAround() {
        var tabs = TabOrder<Int>()
        [1, 2, 3].forEach { tabs.add($0) }
        #expect(tabs.neighbor(after: true) == 1)
        #expect(tabs.neighbor(after: false) == 2)
        tabs.remove(1)
        tabs.remove(2)
        #expect(tabs.neighbor(after: true) == nil)
    }

    @Test func closedTabsComeBackNewestFirstAndAreFew() {
        var closed = ClosedTabs()
        for n in 0..<25 { closed.push(URL(string: "https://example.com/\(n)")!) }
        #expect(closed.addresses.count == ClosedTabs.limit)
        #expect(closed.pop()?.lastPathComponent == "24")
        #expect(closed.addresses.first?.lastPathComponent == "5")
    }

    @Test func savedTabsComeBackAsTheyWere() {
        let saved = SavedTabs(tabs: [.init(address: URL(string: "https://a.example/x")!, title: "A"),
                                     .init(address: URL(string: "https://b.example/")!, title: "B")], selected: 1)
        #expect(SavedTabs(saved.data) == saved)
        #expect(SavedTabs(saved.data).selected == 1)
    }

    @Test func onlyWebAddressesAreSavedAndTheChoiceStaysInside() {
        let saved = SavedTabs(tabs: [.init(address: URL(string: "file:///etc/hosts")!, title: "F"),
                                     .init(address: URL(string: "https://a.example/")!, title: String(repeating: "t", count: 500))], selected: 7)
        #expect(saved.tabs.map(\.address.host) == ["a.example"])
        #expect(saved.tabs.first?.title.count == 200)
        #expect(saved.selected == 0)
    }

    @Test func aBrokenListIsNoTabs() {
        #expect(SavedTabs(Data("nonsense".utf8)).tabs.isEmpty)
        #expect(SavedTabs(nil).selected == nil)
        #expect(SavedTabs(Data(#"{"tabs":[{"address":"javascript:alert(1)","title":"x"}],"selected":0}"#.utf8)).tabs.isEmpty)
    }
}
