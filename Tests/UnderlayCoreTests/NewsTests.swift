import Foundation
import Testing
@testable import UnderlayCore

private let rss = """
    <?xml version="1.0" encoding="UTF-8"?><rss version="2.0" xmlns:media="http://search.yahoo.com/mrss/" xmlns:dc="http://purl.org/dc/elements/1.1/"><channel>
    <title>Harbor Post</title><link>https://example.com/</link>
    <image><title>Not this one</title><link>https://example.com/i</link></image>
    <item><title><![CDATA[Ferries &amp; <b>tides</b>]]></title><link> https://example.com/1 </link><guid>1</guid><media:title>Photo</media:title><pubDate>Mon, 14 Dec 2026 05:10:00 GMT</pubDate><dc:date>2026-12-14T05:10:00Z</dc:date></item>
    <item><title>It&#8217;s raining</title><link>https://example.com/2</link><pubDate>Sun, 13 Dec 2026 17:28:54 -0500</pubDate></item>
    <item><title>No link</title></item>
    <item><title>  </title><link>https://example.com/3</link></item>
    <item><title>Wrong link</title><link>javascript:alert(1)</link></item>
    <item><title>Same link</title><link>https://example.com/1</link></item>
    </channel></rss>
    """

private let atom = """
    <feed xmlns="http://www.w3.org/2005/Atom"><title type="text">Loom</title><entry><title type="html">A &lt;em&gt;new&lt;/em&gt; yarn</title>
    <link rel="replies" href="https://example.com/r"/><link rel="alternate" href="https://example.com/a"/><updated>2026-12-13T14:43:13-05:00</updated>
    <author><name>Ann</name></author><source><title>Elsewhere</title></source></entry>
    <entry><title>Second</title><link href="https://example.com/b"/><published>2026-12-13T14:43:13.250Z</published></entry></feed>
    """

private let rdf = """
    <rdf:RDF xmlns:rdf="http://www.w3.org/1999/02/22-rdf-syntax-ns#" xmlns="http://purl.org/rss/1.0/" xmlns:dc="http://purl.org/dc/elements/1.1/">
    <channel><title>Deep</title></channel><item><title>One</title><link>https://example.com/1</link><dc:date>2026-12-14T02:54:00Z</dc:date></item>
    <item><title>Two</title><link>https://example.com/2</link><dc:date>2026-12-12</dc:date></item></rdf:RDF>
    """

private func at(_ text: String) -> Date { ISO8601DateFormatter().date(from: text)! }

@Suite struct NewsFeedTests {
    @Test func readsRSS() throws {
        let feed = try #require(NewsFeed(Data(rss.utf8)))
        #expect(feed.title == "Harbor Post")
        #expect(feed.headlines.map(\.title) == ["Ferries & tides", "It’s raining"])
        #expect(feed.headlines.map(\.url.absoluteString) == ["https://example.com/1", "https://example.com/2"])
        #expect(feed.headlines.map(\.date) == [at("2026-12-14T05:10:00Z"), at("2026-12-13T22:28:54Z")])
    }

    @Test func readsAtom() throws {
        let feed = try #require(NewsFeed(Data(atom.utf8)))
        #expect(feed.title == "Loom")
        #expect(feed.headlines.map(\.title) == ["A new yarn", "Second"])
        #expect(feed.headlines.map(\.url.lastPathComponent) == ["a", "b"])
        #expect(feed.headlines[0].date == at("2026-12-13T19:43:13Z"))
        #expect(feed.headlines[1].date.map { abs($0.timeIntervalSince(at("2026-12-13T14:43:13Z"))) < 1 } == true)
    }

    @Test func readsRDF() throws {
        let feed = try #require(NewsFeed(Data(rdf.utf8)))
        #expect(feed.title == "Deep")
        #expect(feed.headlines.map(\.title) == ["One", "Two"])
        #expect(feed.headlines[0].date == at("2026-12-14T02:54:00Z"))
        #expect(feed.headlines[1].date != nil)
    }

    @Test func aWebPageIsNoFeedButMayNameOne() {
        let page = Data(#"<!doctype html><html><head><link rel="stylesheet" href="/x.css"><link type='application/rss+xml' rel='alternate' href='/feed?a=1&amp;b=2'><title>x</title></head>"#.utf8)
        #expect(NewsFeed(page) == nil)
        #expect(NewsFeed.address(in: page, of: URL(string: "https://example.com/news/")!)?.absoluteString == "https://example.com/feed?a=1&b=2")
        #expect(NewsFeed.address(in: Data("<html></html>".utf8), of: URL(string: "https://example.com/")!) == nil)
        #expect(NewsFeed(Data()) == nil)
    }

    /// A damaged feed still has what came before the damage.
    @Test func whatCouldBeReadCounts() {
        let cut = String(rss.prefix(rss.distance(from: rss.startIndex, to: rss.range(of: "<item><title>No link")!.lowerBound)))
        #expect(NewsFeed(Data(cut.utf8))?.headlines.count == 2)
    }

    /// Files on this Mac can't be pulled in through a feed.
    @Test func entitiesFromElsewhereAreNotRead() {
        let bad = #"<!DOCTYPE rss [<!ENTITY x SYSTEM "file:///etc/hosts">]><rss><channel><title>T</title><item><title>a&x;b</title><link>https://example.com/1</link></item></channel></rss>"#
        #expect(NewsFeed(Data(bad.utf8))?.headlines.contains { $0.title.contains("localhost") } != true)
    }
}

private final class Server: HTTPTransport, @unchecked Sendable {
    private let lock = NSLock()
    private var pages: [String: (Int, String)] = [:]
    private var asked: [String] = []

    func set(_ url: String, _ body: String, status: Int = 200) { lock.withLock { pages[url] = (status, body) } }
    var log: [String] { lock.withLock { asked } }

    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let url = request.url!
        let page = lock.withLock {
            asked.append(url.absoluteString)
            return pages[url.absoluteString]
        }
        guard let page else { throw URLError(.cannotFindHost) }
        return (Data(page.1.utf8), HTTPURLResponse(url: url, statusCode: page.0, httpVersion: nil, headerFields: nil)!)
    }
}

@MainActor @Suite struct NewsModelTests {
    @MainActor final class Box { var now = at("2026-12-14T06:00:00Z") }

    let box = Box()
    private let server = Server()
    private let defaults = freshSuite()

    private func makeModel() -> NewsModel { NewsModel(transport: server, defaults: defaults, now: { [box] in box.now }) }

    private func feed(_ name: String, _ count: Int) -> String {
        let items = (0..<count).map { "<item><title>\(name) \($0)</title><link>https://example.com/\(name)/\($0)</link></item>" }
        return "<rss><channel><title>\(name)</title>\(items.joined())</channel></rss>"
    }

    private func source(_ name: String) -> NewsSource { NewsSource(name: name, feed: URL(string: "https://example.com/\(name).xml")!) }

    @Test func nothingIsLoadedUntilASourceIsChosen() async {
        let model = makeModel()
        await model.refresh(always: true)
        #expect(model.sources.isEmpty && server.log.isEmpty)
        #expect(Set(NewsSource.known.map(\.feed)).count == NewsSource.known.count)
        #expect(NewsSource.known.allSatisfy { $0.feed.scheme == "https" })
    }

    @Test func theListStaysShort() async {
        let model = makeModel()
        for name in ["a", "b", "c", "d"] {
            server.set("https://example.com/\(name).xml", feed(name, 40))
            await model.toggle(source(name))
            #expect(model.groups.map(\.stories.count).reduce(0, +) <= 18)
        }
        #expect(model.groups.map(\.stories.count) == [4, 4, 4, 4])
        #expect(model.groups[1].stories.prefix(3).map(\.headline.title) == ["b 0", "b 1", "b 2"])
    }

    @Test func twelveAreEnough() async {
        let model = makeModel()
        for name in "abcdefghijklm".map(String.init) { await model.toggle(source(name)) }
        #expect(model.sources.count == 12)
        #expect(model.isFull)
        await model.toggle(source("a"))
        #expect(model.sources.map(\.name) == "bcdefghijkl".map(String.init))
        #expect(makeModel().sources == model.sources)
    }

    // MARK: Topics

    /// Titles with minutes before now.
    private func dated(_ name: String, _ items: [(String, Int)]) -> String {
        let items = items.map { "<item><title>\($0)</title><link>https://example.com/\(name)/\($1)</link><pubDate>\(box.now.addingTimeInterval(Double(-$1) * 60).formatted(.iso8601))</pubDate></item>" }
        return "<rss><channel><title>\(name)</title>\(items.joined())</channel></rss>"
    }

    @Test func aTopicMixesItsSources() async {
        let topic = NewsTopic.all[0]
        #expect(topic.sources.count >= 2)
        server.set(topic.sources[0].feed.absoluteString, dated("a", (1...9).map { ("a\($0)", $0) }))
        server.set(topic.sources[1].feed.absoluteString, dated("b", [("b30", 30), ("A1", 31), ("b40", 40)]))
        let model = makeModel()
        await model.toggle(topic)
        let group = model.groups[0]
        #expect(group.title == topic.name && group.isMixed)
        // The second source is there although the first has newer ones, and the same story only once.
        let titles = group.stories.map(\.headline.title)
        #expect(titles.contains("a1") && titles.contains("b30") && !titles.contains("A1"))
        #expect(group.stories.map { $0.headline.date! } == group.stories.map { $0.headline.date! }.sorted(by: >))
        #expect(group.stories.first?.source == topic.sources[0].name)
        // All of it, the newest first.
        #expect(model.stories(in: group.id).map(\.headline.title) == (1...9).map { "a\($0)" } + ["b30", "b40"])
    }

    @Test func aFeedThatIsInTwoPlacesIsAskedOnce() async {
        let topic = NewsTopic.all[0], model = makeModel()
        for source in topic.sources { server.set(source.feed.absoluteString, feed("x", 2)) }
        await model.toggle(topic)
        let count = server.log.count
        #expect(count == topic.sources.count)
        await model.toggle(topic.sources[0])
        #expect(server.log.count == count && model.groups.count == 2)
        await model.toggle(topic)
        #expect(model.groups.map(\.title) == [topic.sources[0].name] && !model.groups[0].stories.isEmpty)
    }

    @Test func topicsAreSavedAndOneSourceThatFailsIsNoProblem() async {
        let topic = NewsTopic.all[0], model = makeModel()
        server.set(topic.sources[0].feed.absoluteString, feed("a", 2))
        await model.toggle(topic)
        #expect(model.groups[0].problem == nil && model.groups[0].stories.count == 2)
        #expect(makeModel().isChosen(topic))
        #expect(!makeModel().isEmpty)
    }

    @Test func everyTopicHasSeveralSources() {
        #expect(NewsTopic.all.allSatisfy { $0.sources.count >= 2 && Set($0.sources.map(\.name)).count == $0.sources.count })
        #expect(NewsTopic.all.flatMap(\.sources).allSatisfy { $0.feed.scheme == "https" })
        #expect(Set(NewsTopic.all.map(\.id)).count == NewsTopic.all.count)
    }

    @Test func asksAFewTimesADay() async {
        server.set("https://example.com/a.xml", feed("a", 2))
        let model = makeModel()
        await model.toggle(source("a"))
        #expect(server.log.count == 1)
        box.now += 4 * 3600 - 1
        await model.refresh()
        #expect(server.log.count == 1)
        box.now += 2
        await model.refresh()
        #expect(server.log.count == 2)
    }

    @Test func aSourceThatFailsKeepsItsHeadlinesAndIsAskedAgainSooner() async {
        server.set("https://example.com/a.xml", feed("a", 2))
        server.set("https://example.com/b.xml", feed("b", 2))
        let model = makeModel()
        await model.toggle(source("a"))
        await model.toggle(source("b"))
        server.set("https://example.com/a.xml", "", status: 503)
        box.now += 5 * 3600
        await model.refresh()
        #expect(model.groups[0].stories.count == 2)
        #expect(model.groups[0].problem != nil)
        #expect(model.groups[1].problem == nil)
        let count = server.log.count
        box.now += 60
        await model.refresh()
        #expect(server.log.count == count)
        box.now += 10 * 60
        await model.refresh()
        #expect(server.log.count == count + 1) // only the one that failed
    }

    @Test func aSourceIsAddedByItsAddress() async {
        server.set("https://example.com/own.xml", feed("Own", 3))
        let model = makeModel()
        #expect(await model.add("example.com/own.xml"))
        #expect(model.sources.map(\.name) == ["Own"])
        #expect(model.groups[0].stories.count == 3)
        #expect(await model.add("https://example.com/own.xml")) // it is there already
        #expect(model.sources.count == 1)
    }

    @Test func orByThePageThatNamesIt() async {
        server.set("https://example.com/news", #"<html><link rel="alternate" type="application/atom+xml" href="/own.xml">"#)
        server.set("https://example.com/own.xml", feed("Own", 3))
        let model = makeModel()
        #expect(await model.add("example.com/news"))
        #expect(model.sources.map(\.feed.absoluteString) == ["https://example.com/own.xml"])
    }

    @Test func whatIsNoFeedSaysSo() async {
        server.set("https://example.com/", "<html></html>")
        let model = makeModel()
        #expect(await !model.add("example.com"))
        #expect(model.addProblem == "There is no news feed at this address.")
        #expect(await !model.add("two words"))
        #expect(model.addProblem == "This is not a web address.")
        #expect(await !model.add("nowhere.example"))
        #expect(model.addProblem != nil)
        #expect(model.sources.isEmpty)
    }
}

@Suite struct HiddenTabsTests {
    @Test func aHiddenTabHasNoIconAndArrowsSkipIt() {
        let list = PanelList(order: [.calendar, .news, .notes], disabled: Set(PanelID.allCases).subtracting([.calendar, .news, .notes]), built: Set(PanelID.allCases))
        let calm = list.hiding([.news], except: .calendar)
        #expect(calm.ids == [.calendar, .notes])
        #expect(calm.id(1, from: .calendar) == .notes)
        #expect(list.hiding([.news], except: .news).ids == list.ids)
    }
}
