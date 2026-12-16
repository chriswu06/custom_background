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

    @Test func everyTabHasAnIconOnAsManyRowsAsItTakes() {
        // 504 points: 16 for the edges and 4 tools of 26 leave 384, room for 13 icons of 26 with 2 between.
        #expect(SlideOut.columns(width: 504) == 13)
        #expect(SlideOut.rows(tabs: 27, width: 504) == 3)
        #expect(SlideOut.rows(tabs: 13, width: 504) == 1)
        #expect(SlideOut.rows(tabs: 14, width: 504) == 2)
        #expect(SlideOut.barHeight(tabs: 27, width: 504) == 3 * SlideOut.rowHeight + 4)
        #expect(SlideOut.columns(width: 50) == 1)
        #expect(SlideOut.rows(tabs: 0, width: 504) == 1)
    }
}
