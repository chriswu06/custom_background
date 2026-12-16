import CoreGraphics
import Testing
@testable import UnderlayCore

@Suite struct CallChromeTests {
    private let window = CGSize(width: 640, height: 400)

    @Test func controlsCloseTogetherAreOnePatch() {
        // The name and the button beside it at the top, and a button alone at the foot.
        let patches = CallChrome.patches([CGRect(x: 200, y: 10, width: 200, height: 20), CGRect(x: 405, y: 12, width: 16, height: 16),
                                          CGRect(x: 300, y: 340, width: 40, height: 40)], in: window)
        #expect(patches == [CGRect(x: 194, y: 4, width: 233, height: 32), CGRect(x: 294, y: 334, width: 52, height: 52)])
    }

    @Test func aPatchStaysInsideTheWindow() {
        let patches = CallChrome.patches([CGRect(x: 2, y: 2, width: 12, height: 12), CGRect(x: 0, y: 0, width: 0, height: 10)], in: window)
        #expect(patches == [CGRect(x: 0, y: 0, width: 20, height: 20)])
        #expect(CallChrome.patches([], in: window).isEmpty)
    }

    @Test func chainsOfControlsMerge() {
        // a touches b, b touches c, a doesn't touch c: still one patch.
        let patches = CallChrome.patches([CGRect(x: 10, y: 100, width: 20, height: 20), CGRect(x: 40, y: 100, width: 20, height: 20),
                                          CGRect(x: 70, y: 100, width: 20, height: 20)], in: window)
        #expect(patches.count == 1 && patches[0].minX == 4 && patches[0].maxX == 96)
    }

    @Test func theWindowGrowsToFillTheTabWithItsShape() {
        #expect(CallChrome.fit(window, into: CGSize(width: 1200, height: 700)) == CGSize(width: 1120, height: 700))
        #expect(CallChrome.fit(window, into: CGSize(width: 960, height: 2000)) == CGSize(width: 960, height: 600))
        #expect(CallChrome.fit(.zero, into: CGSize(width: 960, height: 600)) == .zero)
        #expect(CallChrome.needsResizing(window, to: CGSize(width: 1120, height: 700)))
        #expect(!CallChrome.needsResizing(CGSize(width: 1116, height: 698), to: CGSize(width: 1120, height: 700)))
    }
}
