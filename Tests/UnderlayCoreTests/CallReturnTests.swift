import Foundation
import Testing
@testable import UnderlayCore

@Suite struct CallReturnTests {
    private let start = Date(timeIntervalSince1970: 1000)

    /// On 2026-12-13 macOS put Chrome, and the next time Finder, to the front when FaceTime was hidden, and Underlay went back there.
    @Test func whatMacOSPicksIsNotWhereTheUserWas() {
        var back = CallReturn()
        back.putAway(now: start)
        back.see(.app(1), now: start + 0.4)
        back.see(.app(1), now: start + 1.4)
        #expect(back.place == .underlay)
    }

    @Test func whereTheUserWent() {
        var back = CallReturn()
        back.putAway(now: start)
        back.see(.underlay, now: start + 2)
        back.see(.app(7), now: start + 9)
        back.putAway(now: start + 10)
        back.see(.app(1), now: start + 10.4)
        #expect(back.place == .app(7))
        back.see(.underlay, now: start + 20)
        #expect(back.place == .underlay)
    }
}
