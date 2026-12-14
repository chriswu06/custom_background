import Foundation
import Testing
@testable import UnderlayCore

private let sam = "+15550100001", lena = "lena@example.com"

/// A made-up call history with the columns of the real one.
private final class FakeCalls: @unchecked Sendable {
    let file = TestDatabase("""
        create table ZCALLRECORD (Z_PK integer primary key, ZDATE timestamp, ZDURATION float, ZORIGINATED integer, ZANSWERED integer, ZCALLTYPE integer,
          ZADDRESS varchar, ZUNIQUE_ID varchar, ZNAME varchar, ZREAD integer, ZFILTERED_OUT_REASON integer);
        create table ZHANDLE (Z_PK integer primary key, ZVALUE varchar);
        create table Z_2REMOTEPARTICIPANTHANDLES (Z_2REMOTEPARTICIPANTCALLS integer, Z_4REMOTEPARTICIPANTHANDLES integer);
        """)
    private(set) var count = 0
    static let start = 800_000_000.0

    func add(_ address: String?, out: Bool = false, answered: Bool = false, _ duration: Double = 0, type: Int = 1, name: String? = nil, read: Bool = false,
             filtered: Int = 0, date: Double? = nil, people: [String] = []) {
        count += 1
        file.run("insert into ZCALLRECORD values (?,?,?,?,?,?,?,?,?,?,?)", [count, date ?? Self.start + Double(count), duration, out ? 1 : 0, answered ? 1 : 0, type, address,
                                                                               "C\(count)", name, read ? 1 : 0, filtered])
        for (index, person) in people.enumerated() {
            file.run("insert into ZHANDLE values (?,?)", [count * 10 + index, person])
            file.run("insert into Z_2REMOTEPARTICIPANTHANDLES values (?,?)", [count, count * 10 + index])
        }
    }

    var source: CallsFile { CallsFile(path: file.path) }
}

@MainActor @Suite struct CallsTests {
    private let lab = FakeCalls()

    private func model(_ dial: @escaping (URL, String, Call.Kind) -> Bool = { _, _, _ in Issue.record("dialed"); return false }) async -> CallsModel {
        let model = CallsModel(source: lab.source, dial: dial)
        await model.look()
        return model
    }

    // MARK: Reading

    @Test func kindsAndOutcomes() async throws {
        lab.add(sam, 0)
        lab.add(sam, answered: true, 0, type: 8)
        lab.add(sam, answered: true, 20, type: 16)
        lab.add(sam, out: true, 20)
        lab.add(sam, out: true, 0)
        let calls = try await lab.source.calls(limit: 10)
        #expect(calls.map(\.outcome) == [.cancelled, .outgoing, .incoming, .answeredElsewhere, .missed])
        #expect(calls.map(\.kind) == [.phone, .phone, .faceTimeAudio, .faceTimeVideo, .phone])
        #expect(calls[4].date == Date(timeIntervalSinceReferenceDate: FakeCalls.start + 1) && calls[1].duration == 20)
    }

    @Test func whoItWas() async throws {
        let names = ContactNames([.init(name: "Sam Reed", addresses: [sam])])
        lab.add(nil)
        lab.add(sam, people: [sam])
        lab.add("+15550100009", name: "Harbor Office")
        lab.add(sam, type: 8, people: [sam, lena])
        #expect(try await lab.source.calls(limit: 10).map { $0.title(names) } == ["Sam and lena@example.com", "Harbor Office", "Sam Reed", "No Caller ID"])
    }

    @Test func whatIsWrong() async {
        let file = TestDatabase("create table ZCALLRECORD (a);")
        await #expect(throws: AppleDatabaseError.unknownFormat) { try await CallsFile(path: file.path).newest() }
        chmod(lab.file.path, 0)
        let model = await model()
        #expect(model.status == .unavailable(.notPermitted))
        chmod(lab.file.path, 0o600)
        await model.look()
        #expect(model.status == .ready)
    }

    // MARK: The list

    @Test func callsInARowAreOneLine() async {
        lab.add(sam, 20)
        lab.add(sam); lab.add(sam)
        lab.add(lena, type: 8); lab.add(lena, type: 16)
        lab.add(sam)
        let model = await model()
        #expect(model.groups.map(\.calls.count) == [1, 1, 1, 2, 1])
        let id = model.groups[0].id
        lab.add(sam)
        await model.look()
        #expect(model.groups[0].id == id && model.groups[0].calls.count == 2)
        model.onlyMissed = true
        #expect(model.groups.map(\.calls.count) == [2, 1, 1, 2])
    }

    @Test func search() async {
        lab.add(sam); lab.add(lena, type: 8)
        let model = await model()
        model.names = ContactNames([.init(name: "Sam Reed", addresses: [sam, "sam@example.com"]), .init(name: "Samira Cole", addresses: ["555 010 0002", "not a number"])])
        #expect(model.people.isEmpty)
        model.search = "sam"
        #expect(model.groups.count == 1)
        #expect(model.people.map(\.address) == [sam, "sam@example.com", "555 010 0002"])
        model.search = "(555) 010-0001"
        #expect(model.groups.count == 1 && model.people == [.init(name: "Sam Reed", address: "(555) 010-0001")])
    }

    // MARK: Calling

    @Test(arguments: [("+1 (555) 010-0001", "tel:+15550100001"), ("0151 234.56", "tel:015123456"), ("911", "tel:911"), ("*#21#", nil), ("12", nil), ("5+5500100", nil),
                      ("sam@example.com", nil), ("+1 555 010 0001;ext=5", nil), ("", nil), ("1234567890123456", nil)])
    func phoneLinks(address: String, link: String?) { #expect(CallLink.url(.phone, address)?.absoluteString == link) }

    @Test(arguments: [("sam@example.com", "facetime:sam@example.com"), ("sam+x@example.com", "facetime:sam%2Bx@example.com"), ("sam@example.com?x=1", nil), ("a b@example.com", nil),
                      ("555 010 0001", "facetime:5550100001")])
    func faceTimeLinks(address: String, link: String?) { #expect(CallLink.url(.faceTimeVideo, address)?.absoluteString == link) }

    @Test func calling() async {
        var dialed: [String] = [], told: [String] = []
        let model = await model { dialed.append($0.absoluteString); told.append("\($1) \($2)"); return dialed.count == 1 }
        model.names = ContactNames([.init(name: "Sam Reed", addresses: [sam])])
        model.call(sam, .phone)
        #expect(dialed == ["tel:\(sam)"] && model.problem == nil)
        model.call(lena, .phone) // can't be
        #expect(dialed.count == 1)
        model.call(lena, .faceTimeAudio)
        #expect(dialed.last == "facetime-audio:\(lena)" && model.problem != nil)
        #expect(told == ["Sam Reed phone", "\(lena) faceTimeAudio"])
        #expect(CallsModel.kinds(sam).count == 3 && CallsModel.kinds(lena) == [.faceTimeAudio, .faceTimeVideo] && CallsModel.kinds("sam").isEmpty)
    }
}

@MainActor @Suite struct CallsWatchTests {
    @MainActor private final class Clock {
        var now = Date(timeIntervalSinceReferenceDate: FakeCalls.start)
        var notices: [Notice] = []
    }

    private let lab = FakeCalls()
    private let clock = Clock()
    private let defaults = freshSuite()

    private func watch() -> CallsWatch {
        CallsWatch(source: lab.source, names: { ContactNames([.init(name: "Sam Reed", addresses: [sam])]) }, defaults: defaults, now: { [clock] in clock.now },
                   post: { [clock] in clock.notices.append($0) })
    }

    private func pass(_ watch: CallsWatch) async {
        await watch.check()
        clock.now += CallsWatch.patience
        await watch.check()
    }

    @Test func eachMissedCallOnce() async {
        lab.add(sam)
        let watch = watch()
        await pass(watch)
        #expect(clock.notices.isEmpty) // before it started
        lab.add(sam)
        await watch.check()
        #expect(clock.notices.isEmpty) // maybe taken elsewhere
        await pass(watch); await pass(watch)
        #expect(clock.notices.map(\.title) == ["Sam Reed"] && clock.notices[0].body == "Missed phone call" && clock.notices[0].target == .panel(.calls, item: nil))
    }

    @Test func takenElsewhereAfterAll() async {
        let watch = watch()
        await watch.check()
        lab.add(sam)
        await watch.check()
        lab.file.run("update ZCALLRECORD set ZANSWERED = 1")
        await pass(watch)
        #expect(clock.notices.isEmpty)
    }

    @Test func otherCallsAreNotAnnounced() async {
        let watch = watch()
        await watch.check()
        lab.add(sam, answered: true, 20)
        lab.add(sam, out: true)
        lab.add(sam, read: true)
        lab.add(sam, filtered: 6)
        lab.add(sam, date: 700_000_000)
        lab.add(nil, type: 8)
        await pass(watch)
        #expect(clock.notices.map(\.title) == ["No Caller ID"])
    }

    @Test func saysOnceThatItStopped() async {
        let first = watch()
        await first.check()
        chmod(lab.file.path, 0)
        let later = watch()
        await later.check(); await later.check()
        #expect(later.problem == .notPermitted && clock.notices.map(\.title) == ["Missed call alerts have stopped"])
        chmod(lab.file.path, 0o600)
    }
}
