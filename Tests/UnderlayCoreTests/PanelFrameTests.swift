import CoreGraphics
import Testing
@testable import UnderlayCore

/// Screens are visible frames in AppKit coordinates (origin at the bottom left), primary first.
struct PanelFrameTests {
    let primary = CGRect(x: 0, y: 70, width: 1512, height: 880)
    let right = CGRect(x: 1512, y: 0, width: 1920, height: 1055)

    @Test func nothingUsableSavedGivesThePrimaryScreenInset40() {
        let fallback = CGRect(x: 40, y: 110, width: 1432, height: 800)
        #expect(panelFrame(saved: nil, screens: [primary, right]) == fallback)
        #expect(panelFrame(saved: CGRect(x: 100, y: 100, width: 299, height: 400), screens: [primary]) == fallback)
        #expect(panelFrame(saved: CGRect(x: 100, y: 100, width: 600, height: 199), screens: [primary]) == fallback)
    }

    @Test func aFrameThatFitsIsKept() {
        let saved = CGRect(x: 100, y: 120, width: 800, height: 480)
        #expect(panelFrame(saved: saved, screens: [primary]) == saved)
        let second = CGRect(x: 2000, y: 10, width: 800, height: 480)
        #expect(panelFrame(saved: second, screens: [primary, right]) == second)
    }

    @Test func aFramePastAnEdgeMovesTheShortestWayBack() {
        #expect(panelFrame(saved: CGRect(x: 50, y: -201, width: 1000, height: 600), screens: [primary])
                == CGRect(x: 50, y: 70, width: 1000, height: 600))
        #expect(panelFrame(saved: CGRect(x: 900, y: 700, width: 1000, height: 600), screens: [primary])
                == CGRect(x: 512, y: 350, width: 1000, height: 600))
    }

    @Test func aFrameLargerThanTheScreenShrinksToIt() {
        #expect(panelFrame(saved: CGRect(x: 50, y: -271, width: 1432, height: 953), screens: [primary])
                == CGRect(x: 50, y: 70, width: 1432, height: 880))
    }

    @Test func betweenTwoScreensItGoesToTheOneItOverlapsMost() {
        #expect(panelFrame(saved: CGRect(x: 1400, y: 100, width: 800, height: 500), screens: [primary, right])
                == CGRect(x: 1512, y: 100, width: 800, height: 500))
    }

    @Test func whenItsScreenIsGoneItGoesToTheNearestOne() {
        #expect(panelFrame(saved: CGRect(x: 2000, y: 100, width: 800, height: 500), screens: [primary])
                == CGRect(x: 712, y: 100, width: 800, height: 500))
    }

    @Test func noScreensKeepsWhatWasSaved() {
        let saved = CGRect(x: 100, y: 120, width: 800, height: 480)
        #expect(panelFrame(saved: saved, screens: []) == saved)
    }
}
