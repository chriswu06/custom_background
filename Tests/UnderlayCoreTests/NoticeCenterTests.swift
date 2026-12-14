import Foundation
import Testing
@testable import UnderlayCore

@MainActor @Suite struct NoticeCenterTests {
    func notice(_ id: String, _ kind: NoticeKind = .terminal, title: String = "T") -> Notice {
        Notice(id: id, kind: kind, title: title, body: "B", date: Date(timeIntervalSince1970: 0), target: .panel(.terminal, item: nil))
    }

    final class Alerts { var sent: [String] = [] }

    func makeCenter(_ preferences: NoticePreferences? = NoticePreferences()) -> (NoticeCenter, Alerts) {
        let center = NoticeCenter { _ in preferences }
        let alerts = Alerts()
        center.alert = { alerts.sent.append($0.id) }
        return (center, alerts)
    }

    @Test func eachSwitchDoesItsOwnPart() {
        for (preferences, feed, alert) in [
            (NoticePreferences(isOn: true, inFeed: true, asAlert: true), ["a"], ["a"]),
            (NoticePreferences(isOn: true, inFeed: false, asAlert: true), [], ["a"]),
            (NoticePreferences(isOn: true, inFeed: true, asAlert: false), ["a"], []),
            (NoticePreferences(isOn: false, inFeed: true, asAlert: true), [], []),
        ] {
            let (center, alerts) = makeCenter(preferences)
            center.post(notice("a"))
            #expect(center.entries.map(\.id) == feed)
            #expect(alerts.sent == alert)
        }
    }

    @Test func whileQuietNothingIsShownButEverythingIsListed() {
        let (center, alerts) = makeCenter()
        center.post(notice("before"))
        #expect(center.setQuiet(true) == 0)
        center.post(notice("a"))
        center.post(notice("b"))
        center.post(notice("b")) // the same one again
        #expect(alerts.sent == ["before"] && center.entries.count == 3)
        #expect(center.newCount == 0 && center.isNew("a"))
        #expect(center.setQuiet(false) == 2)
        #expect(center.newCount == 3)
        center.post(notice("c"))
        #expect(alerts.sent == ["before", "c"])
        #expect(center.setQuiet(false) == 0)
    }

    @Test func anAlertHeldBackIsListedEvenIfItsKindUsuallyIsNot() {
        let (center, _) = makeCenter(NoticePreferences(isOn: true, inFeed: false, asAlert: true))
        _ = center.setQuiet(true)
        center.post(notice("a"))
        #expect(center.entries.map(\.id) == ["a"])
    }

    @Test func aKindThatIsNotOfferedSaysNothing() {
        let (center, alerts) = makeCenter(nil)
        center.post(notice("a"))
        #expect(center.entries.isEmpty && alerts.sent.isEmpty)
    }

    @Test func theNewestComesFirstAndReplacesItsOlderSelf() {
        let (center, _) = makeCenter()
        center.post(notice("a", title: "old"))
        center.post(notice("b"))
        center.post(notice("a", title: "new"))
        #expect(center.entries.map(\.id) == ["a", "b"])
        #expect(center.entries[0].title == "new")
        #expect(center.newCount == 2)
    }

    @Test func countsWhatHasNotBeenSeen() {
        let (center, _) = makeCenter()
        center.post(notice("a"))
        center.post(notice("b"))
        #expect(center.newCount == 2 && center.isNew("a"))
        center.markSeen()
        #expect(center.newCount == 0 && !center.isNew("a"))
        center.post(notice("c"))
        center.post(notice("a"))
        #expect(center.newCount == 2)
        center.remove("c")
        #expect(center.newCount == 1 && center.entries.map(\.id) == ["a", "b"])
        center.clear()
        #expect(center.newCount == 0 && center.entries.isEmpty)
    }

    @Test func theFeedHasAnEnd() {
        let (center, _) = makeCenter()
        for number in 0..<130 { center.post(notice("\(number)")) }
        #expect(center.entries.count == 100)
        #expect(center.entries.first?.id == "129" && center.newCount == 100)
    }

    /// A Mac alert can be clicked after Underlay was quit, so what it opens travels with it.
    @Test func whatAnAlertOpensSurvivesInIt() {
        for target in [Notice.Target.day(Date(timeIntervalSince1970: 1_797_000_000)), .panel(.claude, item: "a-1"), .panel(.spotify, item: nil)] {
            #expect(Notice.Target(userInfo: target.userInfo) == target)
        }
        #expect(Notice.Target(userInfo: [:]) == nil)
        #expect(Notice.Target(userInfo: ["target": "nonsense"]) == nil)
        #expect(Notice.Target(userInfo: ["target": Data("{}".utf8)]) == nil)
    }
}
