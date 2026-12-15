import Foundation
import Testing
@testable import UnderlayCore

@Suite struct WebAddressTests {
    @Test(arguments: [
        ("example.com", "https://example.com"), (" example.com/a?b=c#d ", "https://example.com/a?b=c#d"), ("sub.example.co.uk", "https://sub.example.co.uk"),
        ("http://example.com/a", "https://example.com/a"), ("http://example.com:80/", "https://example.com/"), ("HTTPS://Example.com", "HTTPS://Example.com"),
        ("example.com:8443", "https://example.com:8443"), ("192.168.1.1", "https://192.168.1.1"),
        ("localhost:3000/x", "http://localhost:3000/x"), ("127.0.0.1:8080", "http://127.0.0.1:8080"), ("https://localhost", "https://localhost"),
        ("https://intranet", "https://intranet"),
    ])
    func addresses(typed: String, expected: String) { #expect(WebAddress.url(typed: typed, search: .google)?.absoluteString == expected) }

    /// Also what looks like a command, so that nothing pasted here can run.
    @Test(arguments: ["weather", "weather boston", "3.14", "what is example.com", "javascript:alert(1)", "file:///etc/hosts", "data:text/html,hi", "me@example.com", "a..b", "1+1", "C&A"])
    func everythingElseIsSearched(typed: String) throws {
        let url = try #require(WebAddress.url(typed: typed, search: .duckDuckGo))
        #expect(url.host() == "duckduckgo.com")
        #expect(URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems == [URLQueryItem(name: "q", value: typed)])
    }

    @Test func nothingTyped() {
        #expect(WebAddress.url(typed: " \n", search: .google) == nil)
        #expect(WebSearch.allCases.allSatisfy { $0.url(for: "a b")?.query()?.hasSuffix("q=a%20b") == true })
        #expect(WebSearch.standard == .brave)
        #expect(WebSearch.brave.url(for: "mole")?.absoluteString == "https://search.brave.com/search?q=mole")
        #expect(WebSearch(rawValue: "bing") == nil)
    }

    @Test func whereAPageMayGo() {
        func decide(_ text: String, main: Bool = true, link: Bool = false) -> WebAddress.Decision { WebAddress.decide(URL(string: text)!, isMainFrame: main, isLink: link) }
        #expect(decide("https://example.com") == .load && decide("about:blank") == .load && decide("http://localhost:3000") == .load)
        #expect(decide("http://example.com/a") == .instead(URL(string: "https://example.com/a")!))
        #expect(decide("mailto:a@example.com", link: true) == .openOutside(URL(string: "mailto:a@example.com")!))
        #expect(decide("mailto:a@example.com") == .refuse(nil))
        #expect(decide("file:///etc/hosts", link: true) == .refuse("file"))
        #expect(decide("zoommtg://join", link: true) == .refuse("zoommtg"))
        #expect(decide("data:text/html,hi") == .refuse("data"))
        #expect(decide("data:text/html,hi", main: false) == .load && decide("zoommtg://join", main: false) == .refuse(nil))
    }
}
