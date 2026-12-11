import CoreGraphics
import Testing
@testable import UnderlayCore

struct AppSettingsTests {
    private let screen = CGRect(x: 0, y: 0, width: 1000, height: 1000)

    @Test func defaults() {
        let s = AppSettings(defaults: freshSuite())
        #expect(s.opacity == 0.85)
        #expect(s.visibility == .desktop)
        #expect(s.panelFrame == nil)
        #expect(s.hiddenCalendarIDs.isEmpty)
    }

    @Test func persistsAcrossInstances() {
        let suite = freshSuite()
        let a = AppSettings(defaults: suite)
        a.opacity = 0.6
        a.visibility = .front
        a.panelFrame = CGRect(x: 10, y: 20, width: 640, height: 480)
        a.hiddenCalendarIDs = ["a@x.com", "b@x.com"]

        let b = AppSettings(defaults: suite)
        #expect(b.opacity == 0.6)
        #expect(b.visibility == .front)
        #expect(b.panelFrame == CGRect(x: 10, y: 20, width: 640, height: 480))
        #expect(b.hiddenCalendarIDs == ["a@x.com", "b@x.com"])

        a.panelFrame = nil
        #expect(AppSettings(defaults: suite).panelFrame == nil)
    }

    @Test func opacityClampsAtBothEnds() {
        let s = AppSettings(defaults: freshSuite())
        s.opacity = 0.1
        #expect(s.opacity == 0.3)
        s.opacity = 5
        #expect(s.opacity == 1.0)
    }

    @Test func defaultFrameIsInset40() {
        #expect(resolvePanelFrame(saved: nil, visibleFrame: CGRect(x: 0, y: 0, width: 1512, height: 944)) == CGRect(x: 40, y: 40, width: 1432, height: 864))
    }

    @Test func offscreenSavedFrameFallsBack() {
        let saved = CGRect(x: 3000, y: 100, width: 600, height: 400)
        #expect(resolvePanelFrame(saved: saved, visibleFrame: screen) == screen.insetBy(dx: 40, dy: 40))
    }

    @Test func tinySavedFrameFallsBack() {
        let fallback = screen.insetBy(dx: 40, dy: 40)
        #expect(resolvePanelFrame(saved: CGRect(x: 100, y: 100, width: 299, height: 400), visibleFrame: screen) == fallback)
        #expect(resolvePanelFrame(saved: CGRect(x: 100, y: 100, width: 600, height: 199), visibleFrame: screen) == fallback)
        #expect(resolvePanelFrame(saved: CGRect(x: 100, y: 100, width: 100, height: 100), visibleFrame: screen) == fallback)
    }

    @Test func validSavedFrameIsKept() {
        let saved = CGRect(x: 100, y: 120, width: 640, height: 480)
        #expect(resolvePanelFrame(saved: saved, visibleFrame: screen) == saved)
        let minimum = CGRect(x: 0, y: 0, width: 300, height: 200)
        #expect(resolvePanelFrame(saved: minimum, visibleFrame: screen) == minimum)
    }

    @Test func eightyPercentIntersectionBoundary() {
        // 1000x500 frame hanging 200pt off the left edge: exactly 80% visible.
        let exact = CGRect(x: -200, y: 100, width: 1000, height: 500)
        #expect(resolvePanelFrame(saved: exact, visibleFrame: screen) == exact)
        let under = CGRect(x: -201, y: 100, width: 1000, height: 500)
        #expect(resolvePanelFrame(saved: under, visibleFrame: screen) == screen.insetBy(dx: 40, dy: 40))
    }
}
