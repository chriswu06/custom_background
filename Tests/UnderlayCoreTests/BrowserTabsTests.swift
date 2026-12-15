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

    // MARK: Side by side

    private func order(_ ids: [Int], chosen: Int) -> TabOrder<Int> {
        var tabs = TabOrder<Int>()
        ids.forEach { tabs.add($0) }
        tabs.select(chosen)
        return tabs
    }

    @Test func pairingMovesTheTabBesideTheOtherAndKeepsTheChoice() {
        var tabs = order([1, 2, 3], chosen: 1)
        do { let ok = tabs.pair(3, beside: 1); #expect(ok) }
        #expect(tabs.ids == [1, 3, 2])
        #expect(tabs.selected == 1)
        #expect(tabs.pair(of: 3)?.first == 1)
        #expect(tabs.pair(of: 1)?.second == 3)
        #expect(tabs.pair(of: 1)?.active == 1)
        #expect(tabs.pair(of: 2) == nil)
    }

    @Test func aPairCannotBePairedAgain() {
        var tabs = order([1, 2, 3], chosen: 1)
        do { let ok = tabs.pair(3, beside: 1); #expect(ok) }
        do { let ok = tabs.pair(2, beside: 3); #expect(!ok) }
        do { let ok = tabs.pair(1, beside: 2); #expect(!ok) }
        do { let ok = tabs.pair(2, beside: 2); #expect(!ok) }
        do { let ok = tabs.pair(2, beside: 99); #expect(!ok) }
        #expect(tabs.ids == [1, 3, 2])
        #expect(tabs.pairs.count == 1)
    }

    @Test func newBesideIsChosenAndActive() {
        var tabs = order([1, 2], chosen: 1)
        do { let ok = tabs.addBeside(9); #expect(ok) }
        #expect(tabs.ids == [1, 9, 2])
        #expect(tabs.selected == 9)
        #expect(tabs.pair(of: 1)?.active == 9)
        do { let ok = tabs.addBeside(10); #expect(!ok) }
    }

    @Test func nothingChosenMeansNothingBeside() {
        var tabs = TabOrder<Int>()
        do { let ok = tabs.addBeside(1); #expect(!ok) }
        #expect(tabs.ids.isEmpty)
    }

    @Test func newTabGoesAfterThePair() {
        var tabs = order([1, 2], chosen: 1)
        _ = tabs.addBeside(9)
        tabs.select(1)
        tabs.add(5)
        #expect(tabs.ids == [1, 9, 5, 2])
        #expect(tabs.selected == 5)
        #expect(tabs.pair(of: 5) == nil)
    }

    @Test func closingAPairedChosenTabChoosesItsPartner() {
        var tabs = order([1, 2], chosen: 1)
        _ = tabs.addBeside(9)
        tabs.remove(9)
        #expect(tabs.selected == 1)
        #expect(tabs.pairs.isEmpty)
        #expect(tabs.ids == [1, 2])
    }

    @Test func closingTheOtherSideKeepsTheChoice() {
        var tabs = order([1, 2], chosen: 1)
        _ = tabs.addBeside(9)
        tabs.select(1)
        tabs.remove(9)
        #expect(tabs.selected == 1)
        #expect(tabs.pairs.isEmpty)
    }

    @Test func separatingKeepsBothTabsAndTheChoice() {
        var tabs = order([1, 2], chosen: 1)
        _ = tabs.addBeside(9)
        tabs.separate(1)
        #expect(tabs.pairs.isEmpty)
        #expect(tabs.ids == [1, 9, 2])
        #expect(tabs.selected == 9)
    }

    @Test func numbersAndNeighborsCountAPairAsOnePlace() {
        var tabs = order([1, 2], chosen: 1)
        _ = tabs.addBeside(9)
        #expect(tabs.places == [.pair(.init(first: 1, second: 9, active: 9, divider: 0.5)), .single(2)])
        #expect(tabs.id(forNumber: 1) == 9)
        #expect(tabs.id(forNumber: 2) == 2)
        #expect(tabs.id(forNumber: 3) == nil)
        #expect(tabs.id(forNumber: 9) == 2)
        tabs.select(2)
        #expect(tabs.neighbor(after: true) == 9)
        #expect(tabs.neighbor(after: false) == 9)
        tabs.select(1)
        #expect(tabs.neighbor(after: true) == 2)
        #expect(tabs.id(forNumber: 1) == 1)
    }

    @Test func aLonePairHasNoNeighbor() {
        var tabs = order([1], chosen: 1)
        _ = tabs.addBeside(2)
        #expect(tabs.neighbor(after: true) == nil)
    }

    @Test func dividerIsClamped() {
        var tabs = order([1], chosen: 1)
        _ = tabs.addBeside(2)
        tabs.setDivider(0.05, for: 1)
        #expect(tabs.pair(of: 2)?.divider == 0.2)
        tabs.setDivider(0.95, for: 2)
        #expect(tabs.pair(of: 1)?.divider == 0.8)
        tabs.setDivider(0.4, for: 2)
        #expect(tabs.pair(of: 1)?.divider == 0.4)
    }

    private func web(_ n: Int) -> SavedTabs.Tab { .init(address: URL(string: "https://\(n).example/")!, title: "\(n)") }

    @Test func savedPairsRoundTripAndBadOnesAreDropped() {
        let saved = SavedTabs(tabs: [web(0), web(1), web(2)], selected: 1, pairs: [.init(first: 0, divider: 0.3)])
        #expect(SavedTabs(saved.data) == saved)
        #expect(SavedTabs(saved.data).pairs == [.init(first: 0, divider: 0.3)])
        let bad = SavedTabs(tabs: [web(0), web(1), web(2)], selected: 0,
                            pairs: [.init(first: 0, divider: 9), .init(first: 1, divider: 0.5), .init(first: 2, divider: 0.5), .init(first: -1, divider: 0.5)])
        #expect(bad.pairs == [.init(first: 0, divider: 0.8)])
    }

    @Test func aPairWithATabThatIsNotKeptIsDropped() {
        let file = SavedTabs.Tab(address: URL(string: "file:///etc/hosts")!, title: "F")
        let saved = SavedTabs(tabs: [web(0), file, web(2), web(3)], selected: 0,
                              pairs: [.init(first: 0, divider: 0.5), .init(first: 2, divider: 0.6)])
        #expect(saved.tabs.count == 3)
        #expect(saved.pairs == [.init(first: 1, divider: 0.6)])
    }

    @Test func savedTabsFromBeforePairsHaveNone() {
        let old = #"{"tabs":[{"address":"https://a.example/","title":"A"}],"selected":0}"#
        #expect(SavedTabs(Data(old.utf8)).tabs.count == 1)
        #expect(SavedTabs(Data(old.utf8)).pairs.isEmpty)
    }
}
