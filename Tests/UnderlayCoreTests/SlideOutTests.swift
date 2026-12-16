import CoreGraphics
import Testing
@testable import UnderlayCore

struct SlideOutTests {
    @Test func aboutAThirdOfTheScreenAtItsRightEdge() {
        let screen = CGRect(x: 0, y: 0, width: 1512, height: 949)
        #expect(slideOutFrame(in: screen) == CGRect(x: 1008, y: 0, width: 504, height: 949))
        let other = CGRect(x: 1512, y: -300, width: 2560, height: 1415)
        #expect(slideOutFrame(in: other) == CGRect(x: 3219, y: -300, width: 853, height: 1415))
    }

    @Test func neverTooNarrowForAPanelNorWiderThanTheScreen() {
        #expect(slideOutFrame(in: CGRect(x: 0, y: 0, width: 1024, height: 700)).width == SlideOut.narrowest)
        #expect(slideOutFrame(in: CGRect(x: 0, y: 0, width: 300, height: 700)) == CGRect(x: 0, y: 0, width: 300, height: 700))
    }

    @Test func outOfSightItIsJustPastTheRightEdge() {
        let screen = CGRect(x: 0, y: 0, width: 1512, height: 949)
        #expect(slideOutFrame(in: screen, isOut: false) == CGRect(x: 1512, y: 0, width: 504, height: 949))
    }

    @Test func remembersItsTabAndStartsWithClaude() {
        let suite = freshSuite()
        #expect(AppSettings(defaults: suite).slidePanel == .claude)
        AppSettings(defaults: suite).slidePanel = .browser
        #expect(AppSettings(defaults: suite).slidePanel == .browser)
    }

    @Test func isUnpinnedUntilPinnedAndRemembersIt() {
        let suite = freshSuite()
        #expect(AppSettings(defaults: suite).slidePinned == false)
        AppSettings(defaults: suite).slidePinned = true
        #expect(AppSettings(defaults: suite).slidePinned)
    }
}
